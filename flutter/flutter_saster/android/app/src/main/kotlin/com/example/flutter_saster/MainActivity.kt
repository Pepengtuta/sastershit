package com.example.flutter_saster

import android.app.NotificationChannel
import android.app.NotificationManager
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createAlarmChannels()
    }

    // Android 8+ takes notification sound from the channel, not the payload.
    // Creating the channels here gives the background/closed-app tray its sound;
    // the channel_id in the FCM payload selects one of these.
    private fun createAlarmChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        createChannel(manager, "alerts_alarm_v1", "Emergency Alerts", "alert")
        createChannel(manager, "reports_alarm_v1", "Incident Reports", "report")
        createChannel(manager, "report_status_v1", "Report Status", "report_status")
    }

    private fun createChannel(manager: NotificationManager, id: String, name: String, raw: String) {
        val channel = NotificationChannel(id, name, NotificationManager.IMPORTANCE_HIGH)
        channel.setSound(
            Uri.parse("android.resource://$packageName/raw/$raw"),
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
        )
        channel.enableVibration(true)
        manager.createNotificationChannel(channel)
    }
}
