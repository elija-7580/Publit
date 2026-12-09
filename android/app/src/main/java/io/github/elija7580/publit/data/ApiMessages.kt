// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.L10n
import java.io.IOException
import kotlin.coroutines.cancellation.CancellationException

/**
 * The one place a failed call becomes on-screen text (port of the MAUI app's `ApiMessageMapper`).
 *
 * A known code becomes its sentence. Anything else falls back to the server's own human text, but only if it reads like
 * human text: an unmapped code, or a code arriving in the text slot, becomes the generic sentence instead. A transport
 * failure (no connection, a timeout, the request deadline) is `NETWORK_UNREACHABLE`. A raw code, a trace id, or an
 * exception's class or JVM message is never shown.
 */
object ApiMessages {
    const val NETWORK_UNREACHABLE = "NETWORK_UNREACHABLE"
    private const val INTERNAL_ERROR = "INTERNAL_ERROR"
    private const val GENERIC = "Something went wrong. Please try again."
    private const val NETWORK = "Can't reach the server. Check your connection and try again."

    /** Code → English sentence (an L10n key) for the map's codes. INTERNAL_ERROR is deliberately absent. */
    private val sentences: Map<String, String> = mapOf(
        "STOP_TIME_ZONE_UNKNOWN" to "We can't show times for this stop: its local time zone isn't known yet.",
        NETWORK_UNREACHABLE to NETWORK,
        "SERVER_UNAVAILABLE" to "The service is temporarily unavailable. Please try again shortly.",
        "OPERATOR_NOT_FOUND" to "That operator is no longer available.",
        "NOT_FOUND" to "We couldn't find what you were looking for.",
        "VALIDATION_FAILED" to "Some of the details you entered aren't valid.",
        "UPSTREAM_UNAVAILABLE" to "A service we depend on isn't responding. Please try again shortly.",
        "FORBIDDEN" to "You don't have permission to do that.",
        "RATE_LIMITED" to "Too many attempts. Please wait a moment and try again.",
        "TIMEOUT" to "That took too long. Please try again.",
    )

    /** Every English sentence this table can show (for the catalogue check in the tests). */
    internal val allSentences: Set<String> get() = sentences.values.toSet() + GENERIC

    /** All caps, digits and underscores: server codes look like this, and nothing written for a person does. */
    private val codeShaped = Regex("^[A-Z][A-Z0-9_]*$")

    /**
     * The sentence for a failed call: the code's sentence when the code is known; else [fallback] (the server's own text)
     * when it reads like human text; else the generic sentence. INTERNAL_ERROR is always the generic sentence.
     */
    fun text(code: String?, fallback: String?): String {
        if (code == INTERNAL_ERROR) return L10n.t(GENERIC)
        code?.let { sentences[it] }?.let { return L10n.t(it) }
        val human = fallback?.trim()
        if (!human.isNullOrEmpty() && !codeShaped.matches(human)) return human
        return L10n.t(GENERIC)
    }

    /**
     * The sentence for a failed call on a screen with its own wording: the code's sentence when the code is known, else
     * [screenGeneric] (already localized). The server's own text is never shown here.
     */
    fun textOr(code: String?, screenGeneric: String): String =
        code?.takeIf { it != INTERNAL_ERROR }?.let { sentences[it] }?.let { L10n.t(it) } ?: screenGeneric

    /** The sentence for any failure. Rethrows a coroutine cancellation. */
    fun of(e: Throwable): String = when (e) {
        is CancellationException -> throw e
        is ApiProblem -> text(e.code, humanText(e))
        // The app's own refusals of a map answer: their message is already the rider's sentence (TransitousClient).
        is ApiException -> e.message?.takeIf { it.isNotBlank() } ?: L10n.t(GENERIC)
        is IOException -> text(NETWORK_UNREACHABLE, null)
        else -> L10n.t(GENERIC)
    }

    /** [textOr] for any failure: a known code (a transport failure is `NETWORK_UNREACHABLE`) or the screen's own sentence. */
    fun of(e: Throwable, screenGeneric: String): String = when (e) {
        is CancellationException -> throw e
        is ApiException -> e.message?.takeIf { it.isNotBlank() } ?: screenGeneric
        else -> textOr(codeOf(e), screenGeneric)
    }

    /** The stable code of a failure: the server's, or `NETWORK_UNREACHABLE` for a transport failure. */
    fun codeOf(e: Throwable): String? = when (e) {
        is ApiProblem -> e.code
        is ApiException -> null
        is IOException -> NETWORK_UNREACHABLE
        else -> null
    }

    /** The server's human text: its title, else its detail; never one that carries the trace id. */
    private fun humanText(p: ApiProblem): String? {
        val text = p.title ?: p.detail ?: return null
        val trace = p.traceId
        return if (trace != null && text.contains(trace)) null else text
    }
}
