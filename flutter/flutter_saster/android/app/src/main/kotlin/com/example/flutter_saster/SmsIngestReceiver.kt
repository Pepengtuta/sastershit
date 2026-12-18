package com.example.flutter_saster

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.workDataOf
import java.util.concurrent.TimeUnit

class SmsIngestReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return

        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val enabled = prefs.getBoolean("flutter.sms_receiver_enabled", false)
        if (!enabled) return

        val parts = Telephony.Sms.Intents.getMessagesFromIntent(intent)
        if (parts.isNullOrEmpty()) return

        val sender = parts[0].originatingAddress ?: ""
        val body = parts.joinToString(separator = "") { it.messageBody ?: "" }.trim()
        if (!isUgyonSms(body)) return

        val ingestUrl = prefs.getString("flutter.sms_ingest_url", null)?.trim().orEmpty()
            .ifEmpty { "https://ugyn.online/api/ingest_sms.php" }
        val ingestSecret = prefs.getString("flutter.sms_ingest_secret", null)?.trim().orEmpty()

        val data = workDataOf(
            SmsIngestWorker.KEY_SENDER to sender,
            SmsIngestWorker.KEY_MESSAGE to body,
            SmsIngestWorker.KEY_URL to ingestUrl,
            SmsIngestWorker.KEY_SECRET to ingestSecret,
        )

        val request = OneTimeWorkRequestBuilder<SmsIngestWorker>()
            .setInputData(data)
            .setConstraints(
                Constraints.Builder()
                    .setRequiredNetworkType(NetworkType.CONNECTED)
                    .build()
            )
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 15, TimeUnit.SECONDS)
            .build()

        WorkManager.getInstance(context.applicationContext).enqueue(request)
    }

    private fun isUgyonSms(body: String): Boolean {
        val lower = body.lowercase()
        return lower.startsWith("disaster type") ||
            lower.startsWith("ugyon|v1|") ||
            lower.startsWith("ugyon report")
    }
}

