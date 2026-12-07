// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import io.github.elija7580.publit.data.SherlaneClient
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.Serializable

/** `AppVersionResponse` (Ballast.AppUpdates): the newest and the lowest build still allowed, for one platform. */
@Serializable
data class AppVersionInfo(
    val platform: String = "",
    val latestBuild: Int = 0,
    val minimumBuild: Int = 0,
    val latestVersion: String? = null,
    val storeUrl: String? = null,
    val channel: String? = null,
    /** The server's messages, keyed by language code. */
    val messages: Map<String, String> = emptyMap(),
)

enum class UpdateDecision { NONE, AVAILABLE, REQUIRED }

object AppUpdateRules {
    /** Required below the minimum build; available below the latest; nothing when the answer is unusable. */
    fun decide(build: Int, info: AppVersionInfo?): UpdateDecision = when {
        info == null || build <= 0 -> UpdateDecision.NONE
        info.minimumBuild > 0 && build < info.minimumBuild -> UpdateDecision.REQUIRED
        info.latestBuild > 0 && build < info.latestBuild -> UpdateDecision.AVAILABLE
        else -> UpdateDecision.NONE
    }

    /** The message for a language, else English, else null. */
    fun messageFor(info: AppVersionInfo, language: String): String? =
        info.messages[language] ?: info.messages["en"]
}

/** The update check: `GET app/version` on the business API. A failed check gives no decision (never a guess). */
object AppUpdates {
    suspend fun fetch(platform: String = "android"): AppVersionInfo? =
        try {
            SherlaneClient.get<AppVersionInfo>("app/version", mapOf("platform" to platform))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            null
        }
}
