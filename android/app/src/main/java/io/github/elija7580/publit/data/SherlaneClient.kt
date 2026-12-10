// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

/**
 * The account and business API (Sherlane, `AppConfig.apiBaseUrl`). Calls carry the signed-in account's bearer token from
 * [SherlaneAuth]. A 401 asks [SherlaneAuth] to refresh once (single-flight), and the call is made once more.
 * Sign-in and refresh themselves are made by [SherlaneAuth] without this client.
 */
object SherlaneClient {
    suspend inline fun <reified T> get(path: String, query: Map<String, String> = emptyMap()): T =
        decodeJson(bearerCall("GET", path, query, null))

    suspend inline fun <reified T> delete(path: String, query: Map<String, String> = emptyMap()): T =
        decodeJson(bearerCall("DELETE", path, query, null))

    suspend inline fun <reified B, reified T> post(path: String, body: B): T =
        decodeJson(bearerCall("POST", path, emptyMap(), encodeJson(body)))

    suspend inline fun <reified B, reified T> put(path: String, body: B): T =
        decodeJson(bearerCall("PUT", path, emptyMap(), encodeJson(body)))

    suspend inline fun <reified B, reified T> patch(path: String, body: B): T =
        decodeJson(bearerCall("PATCH", path, emptyMap(), encodeJson(body)))

    /**
     * A POST that carries no bearer token, even when an account is signed in (feedback and crash reports: nothing ties
     * them to a rider). The answer's body is not read (a 204); a failure throws as [apiCall] does.
     */
    suspend inline fun <reified B> postAnonymous(path: String, body: B) {
        apiCall(AppConfig.apiBaseUrl, "POST", path, emptyMap(), emptyMap(), encodeJson(body))
    }

    @PublishedApi internal suspend fun bearerCall(method: String, path: String, query: Map<String, String>, body: String?): ByteArray =
        retryOnceAfter401(
            token = { SherlaneAuth.accessTokenOrNull() },
            refresh = { rejected -> SherlaneAuth.refreshAfterRejection(rejected) },
            call = { token ->
                val headers = if (token == null) emptyMap() else mapOf("Authorization" to "Bearer $token")
                apiCall(AppConfig.apiBaseUrl, method, path, query, headers, body)
            },
        )
}
