package com.example.unlock_motivation

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.SharedPreferences
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.NotificationCompat
import java.util.Calendar

class UnlockForegroundService : Service() {

    private val tag = "UnlockMotivation"
    private val channelId = "unlock_motivation_service_channel"

    private val unlockReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == Intent.ACTION_USER_PRESENT) {
                if (shouldPlayNow(context)) {
                    Log.d(tag, "Trigger rules: PLAY")
                    launchMainActivity(context)
                } else {
                    Log.d(tag, "Trigger rules: SKIP (no UI shown)")
                }
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        startForeground(1, buildNotification())
        val filter = IntentFilter(Intent.ACTION_USER_PRESENT)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(unlockReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(unlockReceiver, filter)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int = START_STICKY

    override fun onDestroy() {
        super.onDestroy()
        unregisterReceiver(unlockReceiver)
    }

    override fun onBind(intent: Intent?): IBinder? = null

    // -------------------------------------------------------------------
    // THE GATE — runs BEFORE any UI is launched. A "skip" here is
    // completely invisible: nothing is ever drawn on screen.
    // -------------------------------------------------------------------
    private fun shouldPlayNow(context: Context): Boolean {
        // Settings Dart saves — read-only access to Flutter's own storage file.
        val flutterPrefs =
            context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val mode = getStringPref(flutterPrefs, "trigger_mode", "everyUnlock")
        val xUnlocks = getIntPref(flutterPrefs, "trigger_x_unlocks", 3)
        val startHour = getIntPref(flutterPrefs, "trigger_start_hour", 8)
        val endHour = getIntPref(flutterPrefs, "trigger_end_hour", 22)
        val xMinutes = getIntPref(flutterPrefs, "trigger_x_minutes", 30)

        // Bookkeeping counters — owned entirely by native, in our OWN
        // separate storage file, so we never depend on Flutter's format for writes.
        val statePrefs =
            context.getSharedPreferences("unlock_motivation_native_state", Context.MODE_PRIVATE)
        val newCount = statePrefs.getInt("unlock_count", 0) + 1
        val lastPlayedAt = statePrefs.getLong("last_played_at", -1L)
        val now = System.currentTimeMillis()
        statePrefs.edit().putInt("unlock_count", newCount).apply()

        val shouldPlay = when (mode) {
            "everyUnlock" -> true
            "everyXUnlocks" -> newCount % xUnlocks.coerceAtLeast(1) == 0
            "oncePerDay" -> lastPlayedAt < 0 || !isSameDay(lastPlayedAt, now)
            "betweenHours" -> {
                val hour = Calendar.getInstance().get(Calendar.HOUR_OF_DAY)
                if (startHour <= endHour) hour in startHour until endHour
                else hour >= startHour || hour < endHour
            }
            "everyXMinutes" ->
                lastPlayedAt < 0 || (now - lastPlayedAt) >= xMinutes.coerceAtLeast(1) * 60_000L
            else -> true
        }

        if (shouldPlay) {
            statePrefs.edit().putLong("last_played_at", now).apply()
        }
        return shouldPlay
    }

    private fun isSameDay(millis1: Long, millis2: Long): Boolean {
        val c1 = Calendar.getInstance().apply { timeInMillis = millis1 }
        val c2 = Calendar.getInstance().apply { timeInMillis = millis2 }
        return c1.get(Calendar.YEAR) == c2.get(Calendar.YEAR) &&
                c1.get(Calendar.DAY_OF_YEAR) == c2.get(Calendar.DAY_OF_YEAR)
    }

    private fun getStringPref(prefs: SharedPreferences, key: String, default: String): String =
        prefs.getString("flutter.$key", default) ?: default

    // Reads defensively: different shared_preferences plugin versions have
    // stored ints as either Int or Long historically, so we check both.
    private fun getIntPref(prefs: SharedPreferences, key: String, default: Int): Int {
        return when (val value = prefs.all["flutter.$key"]) {
            is Long -> value.toInt()
            is Int -> value
            else -> default
        }
    }

    private fun launchMainActivity(context: Context) {
        val activityIntent = Intent(context, MainActivity::class.java)
        activityIntent.addFlags(
            Intent.FLAG_ACTIVITY_NEW_TASK or
            Intent.FLAG_ACTIVITY_CLEAR_TOP or
            Intent.FLAG_ACTIVITY_SINGLE_TOP
        )
        activityIntent.putExtra("triggered_by_unlock", true)
        context.startActivity(activityIntent)
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId, "Unlock Motivation Service", NotificationManager.IMPORTANCE_MIN
            )
            channel.description = "Keeps Unlock Motivation listening for unlock events"
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    private fun buildNotification(): Notification {
        return NotificationCompat.Builder(this, channelId)
            .setContentTitle("Unlock Motivation is active")
            .setContentText("Listening for unlock events")
            .setSmallIcon(android.R.drawable.ic_lock_idle_lock)
            .setPriority(NotificationCompat.PRIORITY_MIN)
            .setOngoing(true)
            .build()
    }
}