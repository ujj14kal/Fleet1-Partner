package com.example.fleet1_driver

import android.app.NotificationChannel
import android.app.NotificationManager
import android.media.AudioAttributes
import android.os.Build
import android.os.Bundle
import android.os.VibrationEffect
import android.os.Vibrator
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Flutter continues the same mark, so skip the platform icon fade.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            splashScreen.setOnExitAnimationListener { it.remove() }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // The server names it in functions/outbox-worker/push.ts.
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel("news", "Bookings and trips", NotificationManager.IMPORTANCE_HIGH)
            )
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fleet1/phone_settings")
            .setMethodCallHandler(PhoneSettings(this))
        // Called by lib/features/driver/scan_feel.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fleet1/scan_feel")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "accepted" -> vibrate(longArrayOf(0, 60))
                    "refused" -> vibrate(longArrayOf(0, 180, 110, 180))
                    else -> return@setMethodCallHandler result.notImplemented()
                }
                result.success(null)
            }
    }

    /** Pauses and buzzes in turn, in milliseconds. */
    @Suppress("DEPRECATION")
    private fun vibrate(pattern: LongArray) {
        val motor = getSystemService(Vibrator::class.java) ?: return
        // Without a stated use, Android treats short buzzes as touch feedback, which
        // many phones have switched off. A driver needs to feel these.
        val use = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            motor.vibrate(VibrationEffect.createWaveform(pattern, -1), use)
        } else {
            motor.vibrate(pattern, -1, use)
        }
    }

    override fun onResume() {
        super.onResume()
        // The app is open now, so there is nothing left to remind of.
        getSystemService(NotificationManager::class.java).cancel(TripReminder.NOTIFICATION)
    }
}
