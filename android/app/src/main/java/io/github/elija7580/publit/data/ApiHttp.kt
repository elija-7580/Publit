// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.serializer
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

/**
 * An answer that is not a success, read as Ballast's ProblemReader reads it: `code`, `title` (else `message`, else
 * `error`), `detail` and `traceId`; a body that is a bare JSON string is the title. A code is never taken from a title.
 * [code] is the stable code (for example `NOT_FOUND`). What the rider sees comes from [ApiMessages], never
 * from these fields directly.
 */
class ApiProblem(
    val status: Int,
    val code: String?,
    val title: String?,
    val detail: String? = null,
    val traceId: String? = null,
) : Exception(title ?: code ?: "HTTP $status") {
    companion object {
        /** Reads a failed answer's body; a body that is not JSON gives a problem with no code or title. */
        fun from(status: Int, body: String): ApiProblem {
            val element = runCatching { apiJson.parseToJsonElement(body) }.getOrNull()
            // A bare string body ("Too many requests") is the title.
            (element as? JsonPrimitive)?.takeIf { it.isString }?.content?.takeIf { it.isNotBlank() }?.let {
                return ApiProblem(status, null, it)
            }
            val obj = element as? JsonObject
            // Only text counts: a number or a boolean in these fields is not a code or a title.
            fun text(name: String) = (obj?.get(name) as? JsonPrimitive)?.takeIf { it.isString }?.content?.takeIf { it.isNotBlank() }
            return ApiProblem(
                status,
                code = text("code"),
                title = text("title") ?: text("message") ?: text("error"),
                detail = text("detail"),
                traceId = text("traceId"),
            )
        }
    }
}

/** A success answer: its bytes and its response headers (names lower-cased; the first value of each). */
class ApiAnswer(val body: ByteArray, val headers: Map<String, String>)

/** The one JSON setup for both servers (the map and Sherlane): unknown fields ignored (the servers add fields), nulls left out of what we send. */
@PublishedApi internal val apiJson: Json = Json { ignoreUnknownKeys = true; explicitNulls = false; coerceInputValues = true }

/** Reads a success body as [T]. `Unit` ignores the body (a 200 `{ message }` or a 204). */
@PublishedApi internal inline fun <reified T> decodeJson(bytes: ByteArray): T =
    if (T::class == Unit::class) Unit as T
    else apiJson.decodeFromString(serializer<T>(), bytes.decodeToString())

/** The JSON text of a request body. */
@PublishedApi internal inline fun <reified B> encodeJson(body: B): String =
    apiJson.encodeToString(serializer<B>(), body)

private const val CONNECT_MS = 15_000
private const val READ_MS = 30_000
private const val OVERALL_MS = 30_000L

/**
 * One request over HttpURLConnection, with the overall limit of [HttpDeadline]. A 2xx answer gives its bytes; any other
 * status throws [ApiProblem]; a network failure throws the IOException. Nothing is retried here.
 */
@PublishedApi internal suspend fun apiCall(
    base: String,
    method: String,
    path: String,
    query: Map<String, String>,
    headers: Map<String, String>,
    body: String?,
): ByteArray = apiCallAnswer(base, method, path, query.entries.map { it.key to it.value }, headers, body).body

/**
 * [apiCall] that also returns the answer's headers, and takes a query whose key may repeat (`stationIds=1&stationIds=2`).
 */
@PublishedApi internal suspend fun apiCallAnswer(
    base: String,
    method: String,
    path: String,
    query: List<Pair<String, String>>,
    headers: Map<String, String>,
    body: String?,
): ApiAnswer = withContext(Dispatchers.IO) {
    val url = URL(base.trimEnd('/') + "/" + path.trimStart('/') + queryString(query))
    val conn = url.openConnection() as HttpURLConnection
    try {
        conn.requestMethod = method
        conn.connectTimeout = CONNECT_MS
        conn.readTimeout = READ_MS
        conn.instanceFollowRedirects = false
        conn.setRequestProperty("Accept", "application/json")
        for ((name, value) in headers) conn.setRequestProperty(name, value)
        if (body != null) {
            conn.doOutput = true
            conn.setRequestProperty("Content-Type", "application/json; charset=utf-8")
            conn.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
        }
        HttpDeadline.within(conn, OVERALL_MS) {
            val status = conn.responseCode
            val stream = if (status in 200..299) conn.inputStream else conn.errorStream
            val bytes = stream?.use { it.readBytes() } ?: ByteArray(0)
            if (status !in 200..299) throw ApiProblem.from(status, bytes.decodeToString())
            val answerHeaders = conn.headerFields
                .mapNotNull { (name, values) -> name?.let { it.lowercase() to values.firstOrNull().orEmpty() } }
                .toMap()
            ApiAnswer(bytes, answerHeaders)
        }
    } finally {
        conn.disconnect()
    }
}

private fun queryString(query: List<Pair<String, String>>): String =
    if (query.isEmpty()) ""
    else "?" + query.joinToString("&") { (k, v) ->
        URLEncoder.encode(k, "UTF-8") + "=" + URLEncoder.encode(v, "UTF-8")
    }
