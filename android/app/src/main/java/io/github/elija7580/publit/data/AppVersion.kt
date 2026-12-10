// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import kotlinx.serialization.Serializable

/**
 * `AppVersionResponse` of SherlaneAPI (`GET app/version`, anonymous; iOS `AppVersionInfo`): which builds are published and
 * which are still supported, for one platform and install channel. Builds are whole numbers (the versionCode), never display
 * strings. [latestBuild] 0 means the server announces none; [minimumBuild] 0 means there is no minimum.
 */
@Serializable
data class AppVersionInfo(
    val platform: String? = null,
    val latestBuild: Int = 0,
    val minimumBuild: Int = 0,
    /** Display text for the note ("1.4"); null when the server has none. */
    val latestVersion: String? = null,
    /** Where this channel gets the build (an absolute https link), or null. */
    val storeUrl: String? = null,
    val channel: String? = null,
    /** Optional extra text by language code ("en", "de"). A language with no entry has no message. */
    val messages: Map<String, String> = emptyMap(),
) {
    /** The server's extra text in [language] ("de", "pt-PT"), else in its base language ("pt"), else null. */
    fun message(language: String): String? =
        (messages[language] ?: messages[language.substringBefore('-')])?.takeIf { it.isNotBlank() }
}

/** What the app says about its own build after a check. */
sealed interface AppUpdateVerdict {
    /** Below the minimum: a blocking "Update needed" screen. */
    data object Required : AppUpdateVerdict
    /** Below the newest build, not offered for that build yet: one gentle, dismissible note. */
    data class Offer(val build: Int) : AppUpdateVerdict
    /** Up to date, already offered, or the check failed: nothing is shown. */
    data object None : AppUpdateVerdict
}

/** The update prompt's rules, pure so they can be tested (iOS `AppUpdateRules`). */
object AppUpdateRules {
    /** A check is made at most once a day… */
    const val CHECK_INTERVAL_MS = 24L * 3600 * 1000

    const val PLAY_INSTALLER = "com.android.vending"
    const val PLAY = "play"
    const val DIRECT = "direct"

    /**
     * …unless the last answer was Required: a blocked build asks again at every launch, so it is let go as soon as the
     * minimum is lowered. No check yet ([lastCheckMs] null), or a last check in the future (the clock moved), is due as well.
     */
    fun isDue(lastCheckMs: Long?, nowMs: Long, lastWasRequired: Boolean): Boolean {
        if (lastCheckMs == null || lastWasRequired) return true
        if (lastCheckMs > nowMs) return true
        return nowMs - lastCheckMs >= CHECK_INTERVAL_MS
    }

    /**
     * The verdict for the installed [currentBuild]. [info] is null when the check failed (no answer, an error, an unreadable
     * body): that shows nothing and never blocks. [offeredBuild] is the newest build the note was already shown for.
     */
    fun verdict(currentBuild: Int, info: AppVersionInfo?, offeredBuild: Int?): AppUpdateVerdict {
        if (info == null || currentBuild <= 0) return AppUpdateVerdict.None
        if (info.minimumBuild > 0 && currentBuild < info.minimumBuild) return AppUpdateVerdict.Required
        if (info.latestBuild > currentBuild && info.latestBuild > (offeredBuild ?: 0)) return AppUpdateVerdict.Offer(info.latestBuild)
        return AppUpdateVerdict.None
    }

    /**
     * The install channel: Play's own installer is `play`, any other known installer `direct`. Where the installer is not
     * known, a release build is `play` and a debug build `direct`.
     */
    fun channel(installer: String?, debug: Boolean): String = when {
        installer == PLAY_INSTALLER -> PLAY
        !installer.isNullOrBlank() -> DIRECT
        debug -> DIRECT
        else -> PLAY
    }

    /** The link to open: the server's (https only), else the Play listing of [packageName]. */
    fun storeUrl(info: AppVersionInfo?, packageName: String): String {
        val url = info?.storeUrl?.trim()
        if (url != null && url.startsWith("https://", ignoreCase = true) && url.length > "https://".length) return url
        return "https://play.google.com/store/apps/details?id=$packageName"
    }
}

/** The one call of the update prompt. Anonymous: no account token is sent, even when signed in. Any failure throws. */
object AppVersionService {
    const val PLATFORM = "android"

    fun query(channel: String): Map<String, String> = linkedMapOf("platform" to PLATFORM, "channel" to channel)

    suspend fun fetch(channel: String): AppVersionInfo =
        decodeJson(apiCall(AppConfig.apiBaseUrl, "GET", "app/version", query(channel), emptyMap(), null))
}
