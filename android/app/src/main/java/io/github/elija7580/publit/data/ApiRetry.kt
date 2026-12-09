// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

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
