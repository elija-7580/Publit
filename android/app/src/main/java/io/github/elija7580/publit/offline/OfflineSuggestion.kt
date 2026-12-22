// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.offline

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import java.util.Locale
import kotlin.math.floor

/**
 * A country whose timetable can be downloaded, as the app knows it without asking anyone (`OfflineSuggestion` on iOS):
 * `OfflineAreas.json` comes with the app (`tools/offline/app_list.py` writes it from the published list). So Plan can
 * offer the country you are in, and the list on GitHub is only read once you tap.
 */
@Serializable
data class OfflineSuggestion(
    val id: String,
    val country: String,
    val name: String,
    /** Size of the download when the app was built. */
    val bytes: Long,
    /** Departures per quarter of a degree of latitude and longitude (Vienna: "192,65"): the file that knows most about a place is its country's. */
    val near: Map<String, Int>,
) {
    /** The country in the user's language. */
    fun title(locale: Locale = L10n.locale): String = Locale("", country).getDisplayCountry(locale).takeIf { it.isNotEmpty() && it != country } ?: name

    fun departures(p: LatLon): Int = if (p.isValid) near["${floor(p.lat * 4).toInt()},${floor(p.lon * 4).toInt()}"] ?: 0 else 0

    companion object {
        const val ASSET = "OfflineAreas.json"

        fun parse(text: String): List<OfflineSuggestion> = OfflineLibrary.json.decodeFromString(ListSerializer(serializer()), text)

        /**
         * The country to offer: where you are, or without a position the phone's region. At a border two files know the
         * place (Bregenz, Konstanz, Maastricht): there the phone's region decides, if it is one of them. Null when it is
         * on the phone already, when its card was closed, and where there is no timetable.
         */
        fun pick(list: List<OfflineSuggestion>, here: LatLon?, region: String?, installed: Set<String>, closed: Set<String>): OfflineSuggestion? {
            val around = if (here != null) list.filter { it.departures(here) > 0 } else list
            val found = around.firstOrNull { it.country == region } ?: if (here != null) around.maxByOrNull { it.departures(here) } else null
            return found?.takeIf { it.id !in installed && it.id !in closed }
        }
    }
}

/** The countries that come with the app, and whose cards were closed. Compose state: read and changed on the main thread. */
object OfflineSuggestions {
    private const val CLOSED = "offlineCardClosed"

    var all by mutableStateOf<List<OfflineSuggestion>>(emptyList()); private set
    var closed by mutableStateOf<Set<String>>(emptySet()); private set
    private var prefs: SharedPreferences? = null

    fun init(context: Context) {
        prefs = context.getSharedPreferences("publit", Context.MODE_PRIVATE)
        closed = prefs?.getStringSet(CLOSED, emptySet()).orEmpty().toSet()
        all = runCatching { OfflineSuggestion.parse(context.assets.open(OfflineSuggestion.ASSET).bufferedReader().use { it.readText() }) }.getOrDefault(emptyList())
    }

    fun close(id: String) {
        closed = closed + id
        prefs?.edit()?.putStringSet(CLOSED, closed)?.apply()
    }
}
