package com.example.fleet1_driver

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Called by lib/core/phone/phone_settings.dart. */
class PhoneSettings(private val activity: Activity) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val what = call.arguments as String
        when (call.method) {
            "allowed" -> result.success(allowed(what))
            "turnOn" -> {
                turnOn(what)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun permissions(what: String): Array<String> = when (what) {
        NOTIFICATIONS -> arrayOf("android.permission.POST_NOTIFICATIONS")
        "camera" -> arrayOf(Manifest.permission.CAMERA)
        // The phone only offers the exact place when the rough one is asked for too.
        else -> arrayOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION
        )
    }

    private fun allowed(what: String): Boolean =
        if (what == NOTIFICATIONS) {
            activity.getSystemService(NotificationManager::class.java).areNotificationsEnabled()
        } else {
            activity.checkSelfPermission(permissions(what).first()) ==
                PackageManager.PERMISSION_GRANTED
        }

    /** The phone's own question where it may still be asked, else the page with the switch. */
    private fun turnOn(what: String) {
        val wanted = permissions(what)
        if (wanted.any(activity::shouldShowRequestPermissionRationale)) {
            activity.requestPermissions(wanted, 7301)
            return
        }
        val page = if (what == NOTIFICATIONS && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
        } else {
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", activity.packageName, null)
            )
        }
        activity.startActivity(page)
    }

    private companion object {
        const val NOTIFICATIONS = "notifications"
    }
}
