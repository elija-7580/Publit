// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

/**
 * The map's API (TransitGraph, `AppConfig.mapBaseUrl`). A map call carries no session and no sign-in token: the map's
 * data routes are open, and each call is made once.
 */
object TransitGraphClient {
    /** The answer's bytes for a GET. */
    suspend fun getBytes(path: String, query: Map<String, String> = emptyMap()): ByteArray =
        getAnswer(path, query.entries.map { it.key to it.value }).body

    /**
     * The answer for a GET with its headers (the board's `X-Board-TimeZone`, the plan's `X-Plan-Partial`). A query key may
     * repeat, as `stationIds` does.
     */
    suspend fun getAnswer(path: String, query: List<Pair<String, String>> = emptyList()): ApiAnswer =
        apiCallAnswer(AppConfig.mapBaseUrl, "GET", path, query, emptyMap(), null)

    suspend inline fun <reified T> get(path: String, query: Map<String, String> = emptyMap()): T =
        decodeJson(getBytes(path, query))

    suspend inline fun <reified B, reified T> post(path: String, body: B): T {
        val json = encodeJson(body)
        return decodeJson(postJson(path, json))
    }

    /** The answer for a POST of [json], with its headers. */
    suspend fun postAnswer(path: String, json: String): ApiAnswer =
        apiCallAnswer(AppConfig.mapBaseUrl, "POST", path, emptyList(), emptyMap(), json)

    @PublishedApi internal suspend fun postJson(path: String, json: String): ByteArray = postAnswer(path, json).body
}
