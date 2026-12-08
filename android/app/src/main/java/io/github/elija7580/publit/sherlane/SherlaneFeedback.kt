// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import android.os.Build
import io.github.elija7580.publit.BuildConfig
import io.github.elija7580.publit.data.SherlaneClient
import kotlinx.serialization.Serializable

/** `Ballast.Feedback.FeedbackRequest`, the fields the app sends. [stationId] and [stationName] name the stop the rider meant. */
@Serializable
data class FeedbackBody(
    val message: String,
    val subject: String? = null,
    val email: String? = null,
    val appVersion: String? = null,
    val platform: String? = null,
    val category: String? = null,
    val stationId: Int? = null,
    val stationName: String? = null,
)

/** Sends feedback to the business API (`POST feedback`, anonymous; a signed-in rider's account is not sent). */
object SherlaneFeedback {
    suspend fun send(message: String, stationId: Int?, stationName: String?, category: String?) {
        SherlaneClient.post<FeedbackBody, Unit>(
            "feedback",
            FeedbackBody(
                message = message.trim(),
                category = category,
                appVersion = BuildConfig.VERSION_NAME,
                platform = "android ${Build.VERSION.SDK_INT}",
                stationId = stationId,
                stationName = stationName?.takeIf { it.isNotBlank() },
            ),
        )
    }

    /** A crash report the rider chose to send: the text is cleaned of addresses and paths first (CrashReportText). */
    suspend fun sendCrash(text: String) {
        SherlaneClient.post<FeedbackBody, Unit>(
            "feedback",
            FeedbackBody(
                message = io.github.elija7580.publit.core.CrashReportText.clean(text),
                subject = "Crash",
                category = "Crash",
                email = null,
                appVersion = BuildConfig.VERSION_NAME,
                platform = "android ${Build.VERSION.SDK_INT}",
            ),
        )
    }
}
