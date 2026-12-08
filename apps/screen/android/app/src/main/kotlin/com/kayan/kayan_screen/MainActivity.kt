package com.kayan.kayan_screen

import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Context
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.Ringtone
import android.media.RingtoneManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.os.storage.StorageManager
import android.os.storage.StorageVolume
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.NetworkInterface

/**
 * The Android side of the reception screen: it lists the storage volumes the
 * app can write to (the flash drive stays plugged in), reports free space,
 * plays the bell, turns the panel on and off and holds kiosk mode.
 */
class MainActivity : FlutterActivity() {
    private var ringtone: Ringtone? = null

    /** The bundled ring, looping, for a manager call. */
    private var ringPlayer: MediaPlayer? = null
    private val ringHandler = Handler(Looper.getMainLooper())
    private var ringStopTask: Runnable? = null
    private var multicastLock: android.net.wifi.WifiManager.MulticastLock? = null
    private var lockedTask = false
    private var screenOff = false
    private var brightnessOverride = -1f

    /**
     * Some boxes drop broadcast packets while the Wi-Fi radio is idle. Holding
     * a multicast lock keeps them flowing; it is released with the activity.
     */
    private fun holdMulticastLock() {
        if (multicastLock != null) return
        try {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE)
                as android.net.wifi.WifiManager
            multicastLock = wifi.createMulticastLock("kayan-discovery").apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (error: Exception) {
            // No Wi-Fi service (ethernet box): nothing to hold.
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        holdMulticastLock()
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kayan/tv")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "volumes" -> result.success(volumes())
                    "broadcasts" -> result.success(broadcasts())
                    "space" -> result.success(space(call.argument<String>("path") ?: ""))
                    "ringStart" -> {
                        ringStart(
                            call.argument<Int>("volume") ?: 80,
                            call.argument<Int>("seconds") ?: 45,
                        )
                        result.success(null)
                    }
                    "ringStop" -> {
                        ringStop()
                        result.success(null)
                    }
                    "playRingtone" -> {
                        playRingtone()
                        result.success(null)
                    }
                    "stopRingtone" -> {
                        stopRingtone()
                        result.success(null)
                    }
                    "setScreenOn" -> {
                        setScreenOn(call.argument<Boolean>("on") ?: true)
                        result.success(null)
                    }
                    "setBrightness" -> {
                        setBrightness(call.argument<Int>("percent") ?: 100)
                        result.success(null)
                    }
                    "enterKiosk" -> result.success(enterKiosk())
                    "exitKiosk" -> {
                        exitKiosk()
                        result.success(null)
                    }
                    "isDeviceOwner" -> result.success(isDeviceOwner())
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Every volume the app may write to, without asking for the all-files
     * permission: Android gives each app its own folder on each volume, and a
     * FAT32 or exFAT flash drive gets one too as soon as it is mounted.
     */
    /**
     * Every storage volume the screen can reach.
     *
     * Two sources are merged: Android's own storage service
     * (`StorageManager.storageVolumes`, which is what the system settings show)
     * and the app's external folders (`getExternalFilesDirs`). A flash drive
     * that the system mounts but never hands to `getExternalFilesDirs` is still
     * found through the first source, which is the case that made a mounted
     * FAT32 drive invisible to the screen.
     *
     * `path` is always a folder the app can write to: the volume root when the
     * root is writable, otherwise the app's own folder on that volume. `via`
     * says which one was used, and `writable` is false when neither works.
     */
    private fun volumes(): List<Map<String, Any>> {
        val storage = getSystemService(Context.STORAGE_SERVICE) as StorageManager
        val primaryRoot = volumeRoot(getExternalFilesDir(null)?.absolutePath ?: "")

        // The app folders Android already gave us, keyed by volume root.
        val appDirs = LinkedHashMap<String, String>()
        getExternalFilesDirs(null).filterNotNull().forEach { dir ->
            if (!dir.exists()) dir.mkdirs()
            appDirs[volumeRoot(dir.absolutePath)] = dir.absolutePath
        }

        val candidates = mutableListOf<Pair<List<String>, Map<String, Any>>>()
        val seen = mutableSetOf<String>()
        for (volume in storage.storageVolumes) {
            val roots = volumeRoots(volume)
            if (roots.isEmpty()) continue
            if (!seen.add(roots.first())) continue
            candidates.add(
                roots to mapOf(
                    "root" to roots.first(),
                    "uuid" to (volume.uuid ?: ""),
                    "state" to volume.state,
                    "description" to describe(volume),
                    "removable" to (volume.isRemovable && roots.first() != primaryRoot),
                )
            )
        }
        // Volumes the storage service did not list but the app has a folder on.
        for ((root, dir) in appDirs) {
            if (!seen.add(root)) continue
            candidates.add(
                listOf(root, dir) to mapOf(
                    "root" to root,
                    "uuid" to volumeLabel(root),
                    "state" to "mounted",
                    "description" to volumeLabel(root),
                    "removable" to (root != primaryRoot),
                )
            )
        }

        val out = mutableListOf<Map<String, Any>>()
        for ((roots, extras) in candidates) {
            val root = roots.first()
            val writableRoot = roots.firstOrNull { canWrite(it) }
            val appDir = appDirs[root] ?: "$root/Android/data/$packageName/files"
            val appDirOk = writableRoot == null && ensureWritable(appDir)
            val base = when {
                writableRoot != null -> writableRoot
                appDirOk -> appDir
                else -> ""
            }
            val stats = space(base.ifEmpty { root })
            val via = when {
                base.isEmpty() -> "blocked"
                writableRoot == root -> "root"
                appDirOk -> "app-dir"
                else -> "root-alt"
            }
            out.add(
                extras + mapOf(
                    "path" to base,
                    "label" to volumeLabel(root),
                    "via" to via,
                    "writable" to base.isNotEmpty(),
                    "appDir" to appDir,
                    "freeBytes" to stats["freeBytes"]!!,
                    "totalBytes" to stats["totalBytes"]!!,
                )
            )
        }
        return out
    }

    /**
     * Every subnet broadcast address the device reports, such as
     * `192.168.1.255`. The screen's discovery signal goes to these as well as
     * to `255.255.255.255`, because some Wi-Fi networks drop the second.
     */
    private fun broadcasts(): List<String> {
        val out = mutableListOf<String>()
        try {
            for (iface in NetworkInterface.getNetworkInterfaces()) {
                if (!iface.isUp || iface.isLoopback) continue
                for (address in iface.interfaceAddresses) {
                    val host = address.broadcast?.hostAddress ?: continue
                    if (!out.contains(host)) out.add(host)
                }
            }
        } catch (error: Exception) {
            // No network permission or no interfaces: the Dart side guesses.
        }
        return out
    }

    /** Every path this volume may live at, most reliable first. */
    private fun volumeRoots(volume: StorageVolume): List<String> {
        val roots = mutableListOf<String>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            volume.directory?.absolutePath?.let { roots.add(it) }
        } else {
            try {
                val method = volume.javaClass.getMethod("getPath")
                (method.invoke(volume) as? String)?.let { roots.add(it) }
            } catch (error: Exception) {
                // A vendor build without getPath; the UUID paths below cover it.
            }
        }
        val uuid = volume.uuid
        if (!uuid.isNullOrEmpty()) {
            roots.add("/storage/$uuid")
            roots.add("/mnt/media_rw/$uuid")
        }
        return roots.filter { it.isNotEmpty() && File(it).isDirectory }.distinct()
    }

    /** Writes and deletes a tiny marker, so a read-only mount reports false. */
    private fun canWrite(path: String): Boolean {
        val dir = File(path)
        if (!dir.isDirectory) return false
        val probe = File(dir, ".kayan-write-test")
        return try {
            val created = probe.createNewFile()
            if (created) probe.delete()
            created || probe.exists()
        } catch (error: Exception) {
            false
        }
    }

    private fun ensureWritable(path: String): Boolean {
        val dir = File(path)
        if (!dir.exists() && !dir.mkdirs()) return false
        return canWrite(path)
    }

    private fun describe(volume: StorageVolume): String {
        return try {
            volume.getDescription(this) ?: ""
        } catch (error: Exception) {
            ""
        }
    }

    /** `/storage/XXXX-XXXX/Android/data/<pkg>/files` -> `/storage/XXXX-XXXX`. */
    private fun volumeRoot(path: String): String {
        val marker = "/Android/data/"
        val index = path.indexOf(marker)
        return if (index > 0) path.substring(0, index) else path
    }

    private fun volumeLabel(path: String): String {
        val parts = path.split("/").filter { it.isNotEmpty() }
        return parts.lastOrNull() ?: path
    }

    private fun space(path: String): Map<String, Any> {
        return try {
            val stats = StatFs(if (path.isEmpty()) filesDir.absolutePath else path)
            mapOf(
                "freeBytes" to stats.availableBytes,
                "totalBytes" to stats.totalBytes,
            )
        } catch (error: Exception) {
            mapOf("freeBytes" to 0L, "totalBytes" to 0L)
        }
    }

    /**
     * Rings the bundled bell on a loop until [ringStop], or until [seconds]
     * runs out. [volume] is 0 to 100 and is applied as the player's own gain,
     * so the screen's level does not depend on the box's system volume.
     */
    private fun ringStart(volume: Int, seconds: Int) {
        ringStop()
        val level = volume.coerceIn(0, 100) / 100f
        if (level <= 0f) return
        val player = try {
            MediaPlayer.create(this, R.raw.ring)
        } catch (error: Exception) {
            null
        } ?: return
        player.isLooping = true
        player.setVolume(level, level)
        player.start()
        ringPlayer = player
        val task = Runnable { ringStop() }
        ringStopTask = task
        ringHandler.postDelayed(task, seconds.coerceIn(1, 120) * 1000L)
    }

    private fun ringStop() {
        ringStopTask?.let { ringHandler.removeCallbacks(it) }
        ringStopTask = null
        val player = ringPlayer
        ringPlayer = null
        if (player == null) return
        try {
            player.stop()
        } catch (error: Exception) {
            // Already stopped.
        }
        player.release()
    }

    private fun playRingtone() {
        stopRingtone()
        val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        ringtone = RingtoneManager.getRingtone(applicationContext, uri)
        ringtone?.audioAttributes = android.media.AudioAttributes.Builder()
            .setUsage(android.media.AudioAttributes.USAGE_ALARM)
            .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        ringtone?.play()
    }

    private fun stopRingtone() {
        try {
            ringtone?.stop()
        } catch (error: Exception) {
            // Already stopped.
        }
        ringtone = null
    }

    private fun setScreenOn(on: Boolean) {
        runOnUiThread {
            screenOff = !on
            if (on) {
                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                window.attributes = window.attributes.apply {
                    screenBrightness = if (brightnessOverride >= 0f) {
                        brightnessOverride
                    } else {
                        WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                    }
                }
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                window.attributes = window.attributes.apply { screenBrightness = 0f }
            }
        }
    }

    /**
     * The manager's brightness slider. The window override follows the chosen
     * percentage; while the power schedule has the panel off it stays at zero,
     * so setting the brightness never lights the screen by itself.
     */
    private fun setBrightness(percent: Int) {
        val clamped = percent.coerceIn(10, 100)
        brightnessOverride = clamped / 100f
        runOnUiThread {
            window.attributes = window.attributes.apply {
                screenBrightness = if (screenOff) 0f else brightnessOverride
            }
        }
    }

    private fun isDeviceOwner(): Boolean {
        val manager = getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
        return manager.isDeviceOwnerApp(packageName)
    }

    private fun admin(): ComponentName = ComponentName(this, KayanDeviceAdminReceiver::class.java)

    /** Holds the app on screen: device owner when possible, pinning otherwise. */
    private fun enterKiosk(): Boolean {
        return try {
            val owner = isDeviceOwner()
            if (owner) {
                // Device owner: the whole device is locked to this app, so the
                // panel cannot be left with back or overview. Only the manager
                // token on the network opens it again.
                val manager = getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
                manager.setLockTaskPackages(admin(), arrayOf(packageName))
            }
            if (!lockedTask) {
                startLockTask()
                lockedTask = true
            }
            owner
        } catch (error: Exception) {
            false
        }
    }

    private fun exitKiosk() {
        try {
            if (lockedTask) {
                stopLockTask()
                lockedTask = false
            }
            if (isDeviceOwner()) {
                val manager = getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
                manager.setLockTaskPackages(admin(), emptyArray())
            }
        } catch (error: Exception) {
            // Not in lock task mode.
        }
    }

    override fun onDestroy() {
        ringStop()
        stopRingtone()
        try {
            multicastLock?.release()
        } catch (error: Exception) {
            // Already released.
        }
        multicastLock = null
        super.onDestroy()
    }
}
