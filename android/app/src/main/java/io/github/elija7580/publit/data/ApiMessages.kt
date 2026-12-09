// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.L10n
import java.io.IOException
import kotlin.coroutines.cancellation.CancellationException

/**
 * A failure the app raises itself with a stable code, as the MAUI app's client-side codes did (for example
 * `GOOGLE_SIGNIN_NOT_CONFIGURED` when this build has no Google client id). [ApiMessages] turns the code into a sentence.
 */
class AppProblem(val code: String) : Exception(code)

/** The person closed the Google or Apple sign-in sheet. Nothing is shown for it. */
class SignInCancelled : Exception("cancelled")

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
    private const val APP_NOT_VERIFIED = "Couldn't verify this app with Google Play. Check your connection and try again."
    private const val GOOGLE_FAILED = "Couldn't sign in with Google. Please try again."
    private const val APPLE_FAILED = "Couldn't sign in with Apple. Please try again."

    /** Code → English sentence (an L10n key), exactly as the MAUI app's table. INTERNAL_ERROR is deliberately absent. */
    private val sentences: Map<String, String> = mapOf(
        "EMAIL_ALREADY_IN_USE" to "Email already in use",
        "INVALID_CREDENTIALS" to "Invalid credentials.",
        "INVALID_REFRESH_TOKEN" to "Invalid refresh token.",
        "REFRESH_TOKEN_EXPIRED" to "Refresh token is invalid or expired.",
        "USER_NOT_AUTHENTICATED" to "User not authenticated.",
        "STOP_TIME_ZONE_UNKNOWN" to "We can't show times for this stop: its local time zone isn't known yet.",
        NETWORK_UNREACHABLE to NETWORK,
        "SERVER_UNAVAILABLE" to "The service is temporarily unavailable. Please try again shortly.",
        "INSUFFICIENT_BALANCE" to "You don't have enough balance for this purchase.",
        "DUPLICATE_PURCHASE" to "You have already bought this ticket.",
        "PURCHASE_FAILED" to "Purchase failed. Please try again.",
        "WALLET_NOT_FOUND" to "Wallet not found.",
        "USER_NOT_FOUND" to "We couldn't find that account.",
        "OPERATOR_NOT_FOUND" to "That operator is no longer available.",
        "INVALID_NAME" to "Please enter a valid name.",
        "NOT_FOUND" to "We couldn't find what you were looking for.",
        "VALIDATION_FAILED" to "Some of the details you entered aren't valid.",
        "UPSTREAM_UNAVAILABLE" to "A service we depend on isn't responding. Please try again shortly.",
        "FORBIDDEN" to "You don't have permission to do that.",
        "CONFLICT" to "That's already been done.",
        "RATE_LIMITED" to "Too many attempts. Please wait a moment and try again.",
        "TIMEOUT" to "That took too long. Please try again.",
        "USUAL_ROUTE_LIMIT" to "You can keep up to 10 usual routes",
        "USUAL_SCHEDULE_INVALID" to "That schedule isn't valid. Check the days, the time and the warning.",
        "USUAL_ROUTE_HAS_TICKETS" to "A usual route can't hold tickets.",
        "USUAL_ROUTE_NEEDS_TRANSIT_LEG" to "A usual route needs at least one transit leg.",
        "ROUTE_LEG_STATION_ID_TOO_LONG" to "A stop's id is too long to save this route.",
        "APP_SESSION_REQUIRED" to APP_NOT_VERIFIED,
        "APP_ATTESTATION_FAILED" to APP_NOT_VERIFIED,
        "APP_ATTESTATION_UNAVAILABLE" to APP_NOT_VERIFIED,
        "TICKET_READING_WAITING" to "That ticket is still being read. Try again in a moment.",
        "TICKET_READING_NOT_FAILED" to "This ticket is already being read again, or its reading is done.",
        "TICKET_READING_UNAVAILABLE" to "AI reading isn't available right now. Fill in the ticket yourself, or try again later.",
        "ACCOUNT_EXISTS_USE_PASSWORD" to "This email already has a Sherlane account. Sign in with your password, then link Google in Profile.",
        "GOOGLE_UNREACHABLE" to NETWORK,
        "GOOGLE_TOKEN_INVALID" to GOOGLE_FAILED,
        "GOOGLE_SIGNIN_NOT_CONFIGURED" to GOOGLE_FAILED,
        "GOOGLE_EMAIL_UNVERIFIED" to "Your Google email address is not verified, so it can't be used to sign in.",
        "GOOGLE_ALREADY_LINKED" to "A Google account is already linked, or this Google account belongs to another Sherlane account.",
        "LAST_SIGN_IN_METHOD" to "Set a password before unlinking Google, so you can still sign in.",
        "NO_PASSWORD_SET" to "This account has no password yet. Set one instead.",
        "PASSWORD_ALREADY_SET" to "This account already has a password. Use Change password instead.",
        "ACCOUNT_EXISTS_USE_OTHER_SIGNIN" to "This email already has a Sherlane account. Sign in the way you used before, then link Apple in Profile.",
        "APPLE_UNREACHABLE" to NETWORK,
        "APPLE_TOKEN_INVALID" to APPLE_FAILED,
        "APPLE_TOKEN_REQUEST_FAILED" to APPLE_FAILED,
        "APPLE_SIGNIN_NOT_CONFIGURED" to APPLE_FAILED,
        "APPLE_EMAIL_UNVERIFIED" to "Your Apple email address is not verified, so it can't be used to sign in.",
        "APPLE_ALREADY_LINKED" to "An Apple account is already linked, or this Apple account belongs to another Sherlane account.",
        "APPLE_NOT_LINKED" to "No Apple account is linked to this account.",
        "DELETE_ACCOUNT_PASSWORD_REQUIRED" to "Enter your password to delete the account.",
        "DELETE_ACCOUNT_PASSWORD_INVALID" to "That password is not right. Nothing was deleted.",
        "DELETE_ACCOUNT_GOOGLE_REQUIRED" to "Confirm with Google to delete this account.",
        "DELETE_ACCOUNT_GOOGLE_INVALID" to "Google could not confirm that this is your account. Choose the Google account you use with Sherlane and try again.",
        "DELETE_ACCOUNT_APPLE_REQUIRED" to "Confirm with Apple to delete this account.",
        "DELETE_ACCOUNT_APPLE_INVALID" to "Apple could not confirm that this is your account. Sign in with the Apple ID you use with Sherlane and try again.",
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

    /** The sentence for any failure. Rethrows a coroutine cancellation. Empty for a closed sign-in sheet (show nothing). */
    fun of(e: Throwable): String = when (e) {
        is CancellationException -> throw e
        is SignInCancelled -> ""
        is ApiProblem -> text(e.code, humanText(e))
        is AppProblem -> text(e.code, null)
        // The app's own refusals of a map answer: their message is already the rider's sentence (TransitousClient).
        is ApiException -> e.message?.takeIf { it.isNotBlank() } ?: L10n.t(GENERIC)
        is IOException -> text(NETWORK_UNREACHABLE, null)
        else -> L10n.t(GENERIC)
    }

    /** [textOr] for any failure: a known code (a transport failure is `NETWORK_UNREACHABLE`) or the screen's own sentence. */
    fun of(e: Throwable, screenGeneric: String): String = when (e) {
        is CancellationException -> throw e
        is SignInCancelled -> ""
        is ApiException -> e.message?.takeIf { it.isNotBlank() } ?: screenGeneric
        else -> textOr(codeOf(e), screenGeneric)
    }

    /** The stable code of a failure: the server's, the app's own, or `NETWORK_UNREACHABLE` for a transport failure. */
    fun codeOf(e: Throwable): String? = when (e) {
        is ApiProblem -> e.code
        is AppProblem -> e.code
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
