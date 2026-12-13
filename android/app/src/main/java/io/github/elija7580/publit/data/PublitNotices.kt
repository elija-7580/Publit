// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.time.Instant
import java.time.ZoneId
import java.util.Locale

/**
 * A short notice from Publit to everyone (e.g. the yearly timetable change), as on iOS (PublitNotices.swift).
 * publit.eu publishes them in hinweise/hinweise.json; the newest one that fits shows once as a card on Nearby,
 * until it is closed or expires. No push, no account: only that one public file is fetched.
 */
object PublitNotices {
    const val REMOTE = "https://publit.eu/hinweise/hinweise.json"

    @Serializable
    data class Notice(
        val id: String = "",
        /** First and last day it is shown (yyyy-MM-dd, Europe/Vienna, both inclusive). */
        val from: String = "",
        val until: String = "",
        /** ISO country codes of the phone's region it is meant for; empty or missing means everyone. */
        val countries: List<String>? = null,
        /** SF Symbol name; Android maps it like the release notes (releaseNoteIcon). */
        val symbol: String? = null,
        val title: Map<String, String> = emptyMap(),
        val text: Map<String, String> = emptyMap(),
        val url: String? = null,
        val link: Map<String, String>? = null,
    ) {
        /** Only https links to publit.eu or its subdomains open from a notice. */
        val linkUrl: String?
            get() {
                val u = url ?: return null
                val uri = runCatching { java.net.URI(u) }.getOrNull() ?: return null
                val host = uri.host?.lowercase() ?: return null
                return if (uri.scheme == "https" && (host == "publit.eu" || host.endsWith(".publit.eu"))) u else null
            }
    }

    @Serializable
    data class Feed(val notices: List<Notice> = emptyList())

    private val json = Json { ignoreUnknownKeys = true; explicitNulls = false; coerceInputValues = true }

    /** A downloaded file is taken only if it decodes and has at most 20 notices. */
    fun parse(text: String): Feed? = runCatching {
        if (text.length > 200_000) return null
        json.decodeFromString(Feed.serializer(), text).takeIf { it.notices.size <= 20 }
    }.getOrNull()

    /** The day in Vienna, as the file writes it. */
    fun day(now: Instant): String = now.atZone(ZoneId.of("Europe/Vienna")).toLocalDate().toString()

    /** The notice to show now: within its days, for this region, not closed, with title and text. The last one wins. */
    fun current(feed: Feed?, now: Instant, region: String?, dismissed: Set<String>): Notice? {
        val today = day(now)
        val r = region?.uppercase()?.takeIf { it.isNotBlank() }
        return feed?.notices?.lastOrNull { n ->
            if (n.id.isEmpty() || n.id in dismissed || n.from > today || today > n.until) return@lastOrNull false
            if (ReleaseNotes.localized(n.title, emptyList()).isEmpty() || ReleaseNotes.localized(n.text, emptyList()).isEmpty()) return@lastOrNull false
            val countries = n.countries.orEmpty()
            countries.isEmpty() || (r != null && countries.any { it.uppercase() == r })
        }
    }

    /** The device language first, then English (as the release notes). */
    fun languages(locale: Locale = Locale.getDefault()): List<String> =
        listOf(locale.toLanguageTag(), locale.language + "-" + locale.country, locale.language).distinct()
}

/** The last download (kept in filesDir, so the card is there at launch) and the ids the person closed. */
object PublitNoticeStore {
    private const val CACHE = "publit-notices.json"
    private const val DISMISSED = "publitNoticesDismissed"
    private const val CHECKED = "publitNoticesChecked"
    /** Screenshots and device tests run without notices. */
    const val OFF = "publitNoticesOff"

    var feed by mutableStateOf<PublitNotices.Feed?>(null); private set
    var dismissed by mutableStateOf<Set<String>>(emptySet()); private set
    private var off = false
    @Volatile private var lastTry = 0L
    private var prefs: android.content.SharedPreferences? = null
    private var cacheFile: java.io.File? = null

    fun init(ctx: Context) {
        val p = ctx.getSharedPreferences("publit", Context.MODE_PRIVATE)
        prefs = p
        off = p.getBoolean(OFF, false)
        dismissed = p.getStringSet(DISMISSED, emptySet()).orEmpty().toSet()
        cacheFile = java.io.File(ctx.filesDir, CACHE)
        runCatching { cacheFile?.readText()?.let(PublitNotices::parse) }.getOrNull()?.let { feed = it }
    }

    /** The notice for the card right now, or null. Reads Compose state, so the board updates by itself. */
    fun current(now: Instant = Instant.now(), region: String? = Locale.getDefault().country): PublitNotices.Notice? =
        if (off) null else PublitNotices.current(feed, now, region, dismissed)

    fun dismiss(id: String) {
        dismissed = dismissed + id
        prefs?.edit()?.putStringSet(DISMISSED, dismissed.sorted().takeLast(100).toSet())?.apply()
    }

    fun install(text: String) {
        val new = PublitNotices.parse(text) ?: return
        feed = new
        runCatching { cacheFile?.writeText(text) }
    }

    /** At most every three hours (also across launches); failures are silent. Off the main thread. */
    fun refreshIfNeeded(nowMs: Long = System.currentTimeMillis()) {
        val p = prefs ?: return
        if (nowMs - p.getLong(CHECKED, 0) < 3 * 3_600_000L) return
        // A failed try (often offline at launch) only waits five minutes, so a short notice is not missed.
        synchronized(this) { if (nowMs - lastTry < 5 * 60_000L) return; lastTry = nowMs }
        runCatching {
            val c = java.net.URL(PublitNotices.REMOTE).openConnection() as java.net.HttpURLConnection
            c.connectTimeout = 15_000; c.readTimeout = 20_000; c.setRequestProperty("Accept", "application/json")
            try {
                if (c.responseCode == 200) {
                    val text = c.inputStream.bufferedReader().readText()
                    if (PublitNotices.parse(text) == null) return@runCatching
                    p.edit().putLong(CHECKED, nowMs).apply()
                    android.os.Handler(android.os.Looper.getMainLooper()).post { install(text) }
                }
            } finally { c.disconnect() }
        }
    }
}
