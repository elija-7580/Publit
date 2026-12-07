// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

/** The code a map answer carries when the request had no valid app session (401). */
const val APP_SESSION_REQUIRED = "APP_SESSION_REQUIRED"

/**
 * Runs [call] with an app session. When the server answers 401 `APP_SESSION_REQUIRED`, the session is dropped with
 * [invalidate] and the call is made once more with a fresh one. Any other failure is thrown as it is, and a second
 * refusal is thrown too: there is exactly one retry.
 */
internal suspend fun <T> retryOnAppSessionRefusal(
    session: suspend () -> String,
    invalidate: suspend () -> Unit,
    call: suspend (String) -> T,
): T {
    try {
        return call(session())
    } catch (e: ApiProblem) {
        if (!(e.status == 401 && e.code == APP_SESSION_REQUIRED)) throw e
    }
    invalidate()
    return call(session())
}

/**
 * Runs [call] with the access token (null when signed out). A 401 means the token was refused: [refresh] is asked, with
 * the refused token, and when it says the new token is ready the call is made once more. If [refresh] says no, the 401
 * is thrown. Only one retry; [refresh] is responsible for the single-flight lock.
 */
internal suspend fun <T> retryOnceAfter401(
    token: suspend () -> String?,
    refresh: suspend (rejected: String?) -> Boolean,
    call: suspend (String?) -> T,
): T {
    val first = token()
    try {
        return call(first)
    } catch (e: ApiProblem) {
        if (e.status != 401) throw e
        if (!refresh(first)) throw e
    }
    return call(token())
}
