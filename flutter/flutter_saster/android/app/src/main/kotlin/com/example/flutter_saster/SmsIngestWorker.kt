package com.example.flutter_saster

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL

class SmsIngestWorker(
    context: Context,
    params: WorkerParameters,
) : CoroutineWorker(context, params) {

    companion object {
        const val KEY_SENDER = "sender"
        const val KEY_MESSAGE = "message"
        const val KEY_URL = "url"
        const val KEY_SECRET = "secret"
    }

    override suspend fun doWork(): Result {
        val urlStr = inputData.getString(KEY_URL)?.trim().orEmpty()
        val message = inputData.getString(KEY_MESSAGE).orEmpty()
        val sender = inputData.getString(KEY_SENDER).orEmpty()
        val secret = inputData.getString(KEY_SECRET).orEmpty()
        if (urlStr.isEmpty() || message.isEmpty()) return Result.failure()

        return try {
            val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                connectTimeout = 10000
                readTimeout = 10000
                doOutput = true
                setRequestProperty("Content-Type", "application/json; charset=UTF-8")
                if (secret.isNotEmpty()) {
                    setRequestProperty("X-Ingest-Key", secret)
                }
            }

            val payload = JSONObject().apply {
                put("sender", sender)
                put("message", message)
            }.toString()

            OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                writer.write(payload)
                writer.flush()
            }

            val code = conn.responseCode
            conn.disconnect()
            when {
                code in 200..299 -> Result.success()
                code in 400..499 -> Result.failure()
                else -> Result.retry()
            }
        } catch (_: Exception) {
            Result.retry()
        }
    }
}

