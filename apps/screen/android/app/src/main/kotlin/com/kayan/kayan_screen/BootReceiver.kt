package com.kayan.kayan_screen

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Brings the screen back by itself after a power cut: the reception panel has
 * no keyboard and nobody is there to open the app.
 */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED &&
            intent.action != "android.intent.action.QUICKBOOT_POWERON"
        ) {
            return
        }
        val launch = Intent(context, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(launch)
    }
}
