package com.example.flutter_saster

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.telephony.SmsManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val SMS_CHANNEL = "ugyon/sms"
        private const val SMS_PERMISSION_CODE = 4102
        private const val RECEIVE_SMS_PERMISSION_CODE = 4103
    }

    private var pendingSmsResult: MethodChannel.Result? = null
    private var pendingReceiver: String? = null
    private var pendingMessage: String? = null
    private var pendingReceivePermissionResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createAlarmChannels()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SMS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "sendSms" -> {
                        val receiver = call.argument<String>("receiver")?.trim().orEmpty()
                        val message = call.argument<String>("message")?.trim().orEmpty()
                        if (receiver.isEmpty() || message.isEmpty()) {
                            result.error("INVALID_ARGS", "Receiver and message are required.", null)
                            return@setMethodCallHandler
                        }
                        handleSendSms(receiver, message, result)
                    }
                    "requestReceiveSmsPermission" -> handleRequestReceiveSms(result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun handleSendSms(receiver: String, message: String, result: MethodChannel.Result) {
        val granted = ContextCompat.checkSelfPermission(this, Manifest.permission.SEND_SMS) ==
            PackageManager.PERMISSION_GRANTED
        if (!granted) {
            if (pendingSmsResult != null) {
                result.error("BUSY", "SMS permission request already in progress.", null)
                return
            }
            pendingSmsResult = result
            pendingReceiver = receiver
            pendingMessage = message
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.SEND_SMS),
                SMS_PERMISSION_CODE
            )
            return
        }
        dispatchSms(receiver, message, result)
    }

    private fun handleRequestReceiveSms(result: MethodChannel.Result) {
        val granted = ContextCompat.checkSelfPermission(this, Manifest.permission.RECEIVE_SMS) ==
            PackageManager.PERMISSION_GRANTED
        if (granted) {
            result.success(true)
            return
        }
        if (pendingReceivePermissionResult != null) {
            result.error("BUSY", "Permission request already in progress.", null)
            return
        }
        pendingReceivePermissionResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.RECEIVE_SMS),
            RECEIVE_SMS_PERMISSION_CODE
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == RECEIVE_SMS_PERMISSION_CODE) {
            val res = pendingReceivePermissionResult ?: return
            pendingReceivePermissionResult = null
            res.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
            return
        }
        if (requestCode != SMS_PERMISSION_CODE) return
        val result = pendingSmsResult ?: return
        val receiver = pendingReceiver.orEmpty()
        val message = pendingMessage.orEmpty()
        pendingSmsResult = null
        pendingReceiver = null
        pendingMessage = null

        if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
            dispatchSms(receiver, message, result)
        } else {
            result.error("PERMISSION_DENIED", "SMS permission denied.", null)
        }
    }

    @Suppress("DEPRECATION")
    private fun dispatchSms(receiver: String, message: String, result: MethodChannel.Result) {
        try {
            val smsManager = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                getSystemService(SmsManager::class.java)
            } else {
                SmsManager.getDefault()
            }
            if (smsManager == null) {
                result.error("NO_SMS_SERVICE", "Device SMS service is unavailable.", null)
                return
            }
            val parts = smsManager.divideMessage(message)
            smsManager.sendMultipartTextMessage(receiver, null, parts, null, null)
            result.success(true)
        } catch (e: Exception) {
            result.error("SMS_FAILED", e.message ?: "Failed to send SMS.", null)
        }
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
