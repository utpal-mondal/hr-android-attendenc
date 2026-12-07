package com.matainja.hr

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createAlertsChannel()
    }

    /**
     * High-importance channel for push notifications (leave requests,
     * approvals, holidays...), so they pop up on screen. The id must match
     * PushService::ANDROID_CHANNEL in the backend and the default channel
     * in AndroidManifest.xml.
     */
    private fun createAlertsChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(
            "officehub_alerts",
            "Alerts",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Leave, WFH and attendance requests, approvals, holidays, shifts, assets and announcements"
        }
        manager.createNotificationChannel(channel)
    }
}
