// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.github.elija7580.publit.R
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiProblem
import io.github.elija7580.publit.data.AppConfig
import io.github.elija7580.publit.data.SherlaneAuth
import io.github.elija7580.publit.data.SherlaneClient
import io.github.elija7580.publit.data.apiJson
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID

private const val TAG = "TicketImport"
private const val CHANNEL = "imports"

/** The largest photo or PDF the app uploads. The server has its own limit; this one fails early and says so. */
const val TICKET_UPLOAD_MAX_BYTES = 10 * 1024 * 1024

/** `SetTicketAiReadingRequest`: the rider's consent to have tickets read by the AI. */
@Serializable
data class SetTicketAiReading(val allowed: Boolean)

/**
 * The upload's answer: the blob key (single use, named by the ticket made from it), one entry per code found (its own key and
 * 1-based page), and `reading` "Waiting" while an AI reading runs.
 */
@Serializable
data class TicketUploadAnswer(
    val blobKey: String = "",
    val contentType: String = "",
    val codes: List<UploadCode> = emptyList(),
    val reading: String? = null,
) {
    @Serializable data class UploadCode(val blobKey: String = "", val page: Int? = null)

    val isWaiting: Boolean get() = reading == "Waiting"

    /** The key of the code on a page (0-based, as Publit counts), else the file's. */
    fun keyForPage(page: Int?): String = page?.let { p -> codes.firstOrNull { it.page == p + 1 }?.blobKey?.takeIf { it.isNotBlank() } } ?: blobKey
}

/** `TicketAiReadingResponse`: whether the AI may read this rider's files now, and the rider's answer (null when not asked). */
@Serializable
data class TicketAiReadingDto(val available: Boolean = false, val allowed: Boolean? = null)

/** The rider's ticket-reading consent. The account keeps it: the server's answer is the only copy (no phone copy). */
object TicketReadingConsent {
    /** `GET importedtickets/ai-reading`. Throws when the account cannot be reached; the caller shows nothing new then. */
    suspend fun status(): TicketAiReadingDto = SherlaneClient.get<TicketAiReadingDto>("importedtickets/ai-reading")

    /** `PUT importedtickets/ai-reading`. A failed write throws and the caller keeps the answer it had. */
    suspend fun set(allowed: Boolean) {
        SherlaneClient.put<SetTicketAiReading, Unit>("importedtickets/ai-reading", SetTicketAiReading(allowed))
    }
}

/** The photo or PDF upload (`POST importedtickets/upload`, multipart field `file`) and the poll of its reading. */
object TicketImport {
    /** A file refused before it is sent (empty, or too large); its message is the rider's sentence. */
    class FileRefused(message: String) : IllegalArgumentException(message)

    /** The multipart body of one file and its plain form fields (`reading=async`). Pure: the boundary and the bytes are given. */
    fun multipartBody(boundary: String, fileName: String, contentType: String, bytes: ByteArray, fields: Map<String, String> = emptyMap()): ByteArray {
        val out = ByteArrayOutputStream()
        val safeName = fileName.replace(Regex("[\"\\r\\n]"), "_").ifBlank { "ticket" }
        for ((name, value) in fields.toSortedMap()) {
            out.write("--$boundary\r\nContent-Disposition: form-data; name=\"$name\"\r\n\r\n$value\r\n".toByteArray(Charsets.UTF_8))
        }
        out.write("--$boundary\r\n".toByteArray(Charsets.UTF_8))
        out.write("Content-Disposition: form-data; name=\"file\"; filename=\"$safeName\"\r\n".toByteArray(Charsets.UTF_8))
        out.write("Content-Type: $contentType\r\n\r\n".toByteArray(Charsets.UTF_8))
        out.write(bytes)
        out.write("\r\n--$boundary--\r\n".toByteArray(Charsets.UTF_8))
        return out.toByteArray()
    }

    /**
     * Uploads one file, for the ticket sync or (with [asyncReading], only when the rider switched the AI reading on) for an AI
     * reading. Refused locally when it is empty or over [TICKET_UPLOAD_MAX_BYTES]. A 401 refreshes the session once.
     */
    suspend fun upload(fileName: String, contentType: String, bytes: ByteArray, asyncReading: Boolean = false): TicketUploadAnswer {
        if (bytes.isEmpty()) throw FileRefused(L10n.t("This file could not be read."))
        if (bytes.size > TICKET_UPLOAD_MAX_BYTES) throw FileRefused(L10n.t("This file is too large for a ticket."))
        val fields = if (asyncReading) mapOf("reading" to "async") else emptyMap()
        return try {
            send(fileName, contentType, bytes, fields, SherlaneAuth.accessTokenOrNull())
        } catch (e: ApiProblem) {
            if (e.status != 401) throw e
            val token = SherlaneAuth.accessTokenOrNull()
            if (!SherlaneAuth.refreshAfterRejection(token)) throw e
            send(fileName, contentType, bytes, fields, SherlaneAuth.accessTokenOrNull())
        }
    }

    private suspend fun send(fileName: String, contentType: String, bytes: ByteArray, fields: Map<String, String>, token: String?): TicketUploadAnswer {
        val boundary = "publit-" + UUID.randomUUID().toString()
        val body = multipartBody(boundary, fileName, contentType, bytes, fields)
        val reply = kotlinx.coroutines.withContext(Dispatchers.IO) {
            val conn = URL(AppConfig.apiBaseUrl.trimEnd('/') + "/importedtickets/upload").openConnection() as HttpURLConnection
            try {
                conn.requestMethod = "POST"
                conn.connectTimeout = 15_000
                conn.readTimeout = 60_000
                conn.instanceFollowRedirects = false
                conn.doOutput = true
                conn.setRequestProperty("Accept", "application/json")
                conn.setRequestProperty("Content-Type", "multipart/form-data; boundary=$boundary")
                if (token != null) conn.setRequestProperty("Authorization", "Bearer $token")
                conn.setFixedLengthStreamingMode(body.size)
                conn.outputStream.use { it.write(body) }
                val status = conn.responseCode
                val stream = if (status in 200..299) conn.inputStream else conn.errorStream
                val answer = stream?.use { it.readBytes() } ?: ByteArray(0)
                if (status !in 200..299) throw ApiProblem.from(status, answer.decodeToString())
                answer
            } finally {
                conn.disconnect()
            }
        }
        val parsed = apiJson.decodeFromString(TicketUploadAnswer.serializer(), reply.decodeToString())
        if (parsed.blobKey.isBlank()) throw IllegalStateException("The upload gave no reading key.")
        return parsed
    }

    /**
     * True when the reading of [blobKey] is ready: the server's reading carries an extraction. The server answers 409
     * (`TICKET_READING_WAITING`) while it still reads: not yet, not an error. Any other failure (404: the upload is gone) is thrown.
     */
    suspend fun readingReady(blobKey: String): Boolean {
        val reply: JsonObject = try {
            SherlaneClient.get<JsonObject>("importedtickets/uploads/$blobKey/reading")
        } catch (e: ApiProblem) {
            if (e.status == 409) return false
            throw e
        }
        val extraction: JsonElement? = reply["extraction"]
        return extraction != null && extraction.toString() != "null"
    }
}

/**
 * Watches a reading in the background (a process-wide scope: the rider may leave the screen). Polls every 5 seconds for up to
 * ten minutes, then notifies once: the reading is ready, or it could not be read. Nothing is notified for a reading that is
 * still pending when the polls run out.
 */
object TicketReadingWatch {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private const val POLLS = 120
    private const val EVERY_MS = 5_000L

    fun watch(context: Context, blobKey: String) {
        val app = context.applicationContext
        scope.launch {
            var ready = false
            var failed = false
            for (attempt in 0 until POLLS) {
                try {
                    if (TicketImport.readingReady(blobKey)) {
                        ready = true
                        break
                    }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    Log.w(TAG, "reading poll failed: ${e.javaClass.simpleName}")
                    failed = true
                    break
                }
                delay(EVERY_MS)
            }
            when {
                ready -> notify(app, L10n.t("Your ticket was read"), L10n.t("Open Publit to check the ticket before you use it."))
                failed -> notify(app, L10n.t("Your ticket could not be read"), L10n.t("Try the import again, or add the ticket by hand."))
                else -> Log.i(TAG, "reading still pending after the polls")
            }
        }
    }

    private fun notify(context: Context, title: String, text: String) {
        if (Build.VERSION.SDK_INT >= 26) {
            context.getSystemService(NotificationManager::class.java)
                ?.createNotificationChannel(NotificationChannel(CHANNEL, L10n.t("Imported tickets"), NotificationManager.IMPORTANCE_HIGH))
        }
        val manager = NotificationManagerCompat.from(context)
        val granted = Build.VERSION.SDK_INT < 33 ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        if (!granted || !manager.areNotificationsEnabled()) return
        val n = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_launcher_monochrome)
            .setContentTitle(title)
            .setContentText(text)
            .setAutoCancel(true)
            .build()
        try {
            manager.notify(title.hashCode(), n)
        } catch (e: SecurityException) {
            Log.w(TAG, "notification refused")
        }
    }
}
