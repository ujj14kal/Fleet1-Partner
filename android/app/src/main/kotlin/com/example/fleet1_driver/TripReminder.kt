package com.example.fleet1_driver

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

/**
 * After the phone restarts, or the app is updated, Android does not let an app read the
 * location until it is opened. If a trip was being shared, this asks the driver to open it;
 * sharing then goes on by itself.
 */
class TripReminder : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED &&
            intent.action != Intent.ACTION_MY_PACKAGE_REPLACED
        ) return
        // Saved by location_share.dart, only while a trip is shared.
        val saved = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        if (!saved.contains("flutter.location_share_v1")) return

        val manager = context.getSystemService(NotificationManager::class.java)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Trip reminders", NotificationManager.IMPORTANCE_HIGH)
            )
            Notification.Builder(context, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val open = PendingIntent.getActivity(
            context, 0,
            context.packageManager.getLaunchIntentForPackage(context.packageName),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        manager.notify(
            NOTIFICATION,
            builder.setSmallIcon(R.drawable.ic_sharing_location)
                .setContentTitle("Your location is not being shared")
                .setContentText("Open Fleet1 Partner once to continue the trip.")
                .setContentIntent(open)
                .setAutoCancel(true)
                .build()
        )
    }

    companion object {
        const val NOTIFICATION = 4102
        private const val CHANNEL = "trip_reminders"
    }
}
