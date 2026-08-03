package com.example.unlock_motivation

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    // A unique "channel name" — like a URL path for this bridge.
    // Must match EXACTLY on both the Kotlin and Dart sides.
    private val channelName = "com.example.unlock_motivation/launch"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestOverlayPermissionIfNeeded()
        startUnlockService()
    }

    // This is where we register what Dart is "allowed to ask us."
    // Comparable to defining a route handler: app.get('/launch-source', handler)
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "wasLaunchedByUnlock" -> {
                        val triggered = intent.getBooleanExtra("triggered_by_unlock", false)
                        result.success(triggered)
                        // Reset the flag so re-reading it later (e.g. hot reload,
                        // or backgrounding/resuming manually) doesn't replay it.
                        intent.putExtra("triggered_by_unlock", false)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // Because our Activity uses singleTop launch mode, if it's already running,
    // Android delivers new Intents here instead of recreating the Activity.
    // Without this override, a second unlock while the app is still open
    // wouldn't be noticed at all.
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    private fun requestOverlayPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            if (!Settings.canDrawOverlays(this)) {
                val intent = Intent(
                    Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                    Uri.parse("package:$packageName")
                )
                startActivity(intent)
            }
        }
    }

    private fun startUnlockService() {
        val serviceIntent = Intent(this, UnlockForegroundService::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(serviceIntent)
        } else {
            startService(serviceIntent)
        }
    }
}