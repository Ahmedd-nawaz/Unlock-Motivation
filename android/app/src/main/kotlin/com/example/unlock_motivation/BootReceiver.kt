package com.example.unlock_motivation

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

// This is the one "static" receiver we're allowed to use.
// It just restarts our service after the phone reboots.
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED) {
            val serviceIntent = Intent(context, UnlockForegroundService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(serviceIntent)
            } else {
                context.startService(serviceIntent)
            }
        }
    }
}