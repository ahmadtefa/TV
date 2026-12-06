package com.kayan.kayan_screen

import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Context
import android.media.AudioManager
import android.media.Ringtone
import android.media.RingtoneManager
import android.os.Build
import android.os.StatFs
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * The Android side of the reception screen: it lists the storage volumes the
 * app can write to (the flash drive stays plugged in), reports free space,
 * plays the bell, turns the panel on and off and holds kiosk mode.
 */
class MainActivity : FlutterActivity() {
    private var ringtone: Ringtone? = null
    private var lockedTask = false
    private var screenOff = false
    private var brightnessOverride = -1f

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kayan/tv")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "volumes" -> result.success(volumes())
                    "space" -> result.success(space(call.argument<String>("path") ?: ""))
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
    private fun volumes(): List<Map<String, Any>> {
        val out = mutableListOf<Map<String, Any>>()
        val primary = getExternalFilesDir(null)?.absolutePath ?: ""
        getExternalFilesDirs(null).filterNotNull().forEach { dir ->
            if (!dir.exists() && !dir.mkdirs()) return@forEach
            val path = dir.absolutePath
            val root = volumeRoot(path)
            val stats = space(root)
            val isPrimary = primary.isNotEmpty() && path.startsWith(primary)
            out.add(
                mapOf(
                    "path" to root,
                    "label" to volumeLabel(path),
                    "removable" to (!isPrimary && isRemovable(root)),
                    "freeBytes" to stats["freeBytes"]!!,
                    "totalBytes" to stats["totalBytes"]!!,
                )
            )
        }
        return out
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

    private fun isRemovable(root: String): Boolean {
        val storage = getSystemService(Context.STORAGE_SERVICE) as android.os.storage.StorageManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            for (volume in storage.storageVolumes) {
                val dir = volumeDirectory(volume)
                if (dir != null && dir.absolutePath == root) {
                    return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                        volume.isRemovable
                    } else {
                        true
                    }
                }
            }
        }
        // A UUID style name (`/storage/1A2B-3C4D`) is a flash drive.
        return Regex("^[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}$").matches(volumeLabel(root))
    }

    private fun volumeDirectory(volume: android.os.storage.StorageVolume): File? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            volume.directory
        } else {
            try {
                val method = volume.javaClass.getMethod("getPath")
                val path = method.invoke(volume) as? String
                if (path.isNullOrEmpty()) null else File(path)
            } catch (error: Exception) {
                null
            }
        }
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
        stopRingtone()
        super.onDestroy()
    }
}
