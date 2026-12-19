package com.example.flutter_saster

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import android.util.Log
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL

class SmsIngestReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return

        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val enabled = prefs.getBoolean("flutter.sms_receiver_enabled", false)
        Log.d("SmsIngest", "SMS_RECEIVED receiverEnabled=$enabled")
        if (!enabled) return

        val parts = Telephony.Sms.Intents.getMessagesFromIntent(intent)
        if (parts.isNullOrEmpty()) return

        val sender = parts[0].originatingAddress ?: ""
        val body = parts.joinToString(separator = "") { it.messageBody ?: "" }.trim()
        val matched = isUgyonSms(body)
        Log.d("SmsIngest", "sender=$sender matched=$matched len=${body.length}")
        if (!matched) return

        val ingestUrl = prefs.getString("flutter.sms_ingest_url", null)?.trim().orEmpty()
            .ifEmpty { "https://ugyn.online/api/ingest_sms.php" }
        val ingestSecret = prefs.getString("flutter.sms_ingest_secret", null)?.trim().orEmpty()

        val pendingResult = goAsync()
        Thread {
            try {
                val conn = (URL(ingestUrl).openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 10000
                    readTimeout = 10000
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json; charset=UTF-8")
                    if (ingestSecret.isNotEmpty()) {
                        setRequestProperty("X-Ingest-Key", ingestSecret)
                    }
                }
                val payload = JSONObject().apply {
                    put("sender", sender)
                    put("message", body)
                }.toString()
                OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                    writer.write(payload)
                    writer.flush()
                }
                val code = conn.responseCode
                Log.d("SmsIngest", "POST $ingestUrl -> HTTP $code")
                conn.disconnect()
            } catch (e: Exception) {
                Log.e("SmsIngest", "POST failed: ${e.message}", e)
            } finally {
                pendingResult.finish()
            }
        }.start()
    }

    private fun isUgyonSms(body: String): Boolean {
        val lower = body.lowercase()
        return lower.startsWith("disaster type") ||
            lower.startsWith("ugyon|v1|") ||
            lower.startsWith("ugyon report")
    }
}
