// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import kotlinx.serialization.Serializable

/**
 * The body of SherlaneAPI's anonymous `POST feedback` (Ballast.Feedback's `FeedbackRequest`, camelCase JSON). The request
 * also knows `email`, `stationId` and `stationName`; Publit never sends them: no address and no identifier leave the phone
 * (no-tracking rule). Nulls are left out of what is sent (`apiJson`). [appVersion] and [platform] have no default on
 * purpose: a property left at its default is not written.
 */
@Serializable
data class FeedbackBody(
    val message: String,
    val subject: String? = null,
    val category: String? = null,
    val appVersion: String?,
    val platform: String?,
)

/**
 * Feedback and crash reports to Publit's own server (SherlaneAPI `POST feedback`, 204). Staff read category `Crash` on
 * the Crashes page and everything else on the Feedback page. Sent without the account's token, even when signed in.
 */
object Feedback {
    /** The server's caps (Ballast.Feedback `FeedbackLimits`): a longer value is refused. */
    const val MESSAGE_MAX = 4000
    const val SUBJECT_MAX = 200
    private const val APP_VERSION_MAX = 64

    const val CATEGORY_CRASH = "Crash"
    const val CATEGORY_PROBLEM = "Problem"
    const val PLATFORM = "Android"

    /** "1.3.5 (1004005)": version name and build. */
    fun appVersion(versionName: String, versionCode: Int): String = clip("$versionName ($versionCode)", APP_VERSION_MAX)

    /** This build's [appVersion]. */
    fun current(): String = appVersion(io.github.elija7580.publit.BuildConfigInfo.version, io.github.elija7580.publit.BuildConfig.VERSION_CODE)

    /** "Report a problem": the rider's own words, trimmed and cut to the server's cap; null while blank (Send stays off). */
    fun problem(text: String, appVersion: String): FeedbackBody? {
        val words = text.trim()
        if (words.isEmpty()) return null
        return FeedbackBody(message = clip(words, MESSAGE_MAX), category = CATEGORY_PROBLEM, appVersion = appVersion, platform = PLATFORM)
    }

    /** A saved crash report as it is sent: its sendable part only (never the steps kept for diagnostics). */
    fun crash(savedReport: String, appVersion: String): FeedbackBody {
        val text = CrashReportText.forSending(savedReport)
        return FeedbackBody(message = text, subject = CrashReportText.subject(text), category = CATEGORY_CRASH,
            appVersion = appVersion, platform = PLATFORM)
    }

    /** Sends one message. Throws [ApiProblem] for a refusal and an IOException when no answer came: never "sent" then. */
    suspend fun send(body: FeedbackBody) = SherlaneClient.postAnonymous("feedback", body)

    /** [text] cut to at most [max] characters, never between the two halves of a surrogate pair. */
    fun clip(text: String, max: Int): String {
        if (text.length <= max) return text
        var keep = max
        if (keep > 0 && Character.isHighSurrogate(text[keep - 1])) keep--
        return text.substring(0, keep)
    }
}
