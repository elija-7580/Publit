// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import java.security.SecureRandom

/**
 * A rider's pick of a row the map's search found (`POST search/pick` on the map, `RecordSearchPickRequest`; iOS
 * `SearchPick`): the text that was typed and the place that was picked. The search learns from these counts. Nothing in it
 * names the rider: no account, no install id, no position but the picked place's own. Only rows of the map's own search are
 * sent ([GeocodeMatch.searchKind] is set only by `TransitGraphMapping.geocodeMatch`); an address, a pin, a recent or a saved
 * place is never sent. A null field is left out of the body.
 */
@Serializable
data class SearchPick(
    val text: String,
    val kind: String,
    val label: String,
    val area: String? = null,
    val category: String? = null,
    val lat: Double,
    val lon: Double,
    val onestopIds: List<String>? = null,
    val caller: String? = null,
) {
    companion object {
        /** The server's length caps. A field past its cap answers 400, so every field is cut here. */
        const val TEXT_MAX = 200
        const val LABEL_MAX = 300
        const val AREA_MAX = 300
        const val CATEGORY_MAX = 64
        const val ONESTOP_IDS_MAX = 50
        const val ONESTOP_ID_MAX = 100

        /** The kinds the server counts; an address (or anything else) is never sent. */
        val COUNTED_KINDS = setOf("station", "settlement", "poi")

        /**
         * The pick of [match] found by typing [typed], or null when it is not sent: no text, a row the map's search did not
         * give, an address, an unusable position or no label.
         */
        fun of(match: GeocodeMatch, typed: String, caller: String? = SearchPickCaller.current): SearchPick? {
            val text = typed.trim().take(TEXT_MAX)
            val kind = match.searchKind
            if (text.isEmpty() || kind == null || kind !in COUNTED_KINDS) return null
            if (!match.lat.isFinite() || !match.lon.isFinite() || kotlin.math.abs(match.lat) > 90 || kotlin.math.abs(match.lon) > 180) return null
            val label = match.name.trim().take(LABEL_MAX)
            if (label.isEmpty()) return null
            val area = (match.areas.firstOrNull { it.default == true } ?: match.areas.firstOrNull())?.name?.take(AREA_MAX)?.ifEmpty { null }
            // An id past its cap would name another stop if it were cut: it is left out instead.
            val ids = match.onestopIds.filter { it.isNotEmpty() && it.length <= ONESTOP_ID_MAX }.take(ONESTOP_IDS_MAX)
            return SearchPick(
                text = text, kind = kind, label = label, area = area,
                category = match.category?.take(CATEGORY_MAX)?.ifEmpty { null },
                lat = match.lat, lon = match.lon,
                onestopIds = if (kind == "station" && ids.isNotEmpty()) ids else null,
                caller = caller?.takeIf { SearchPickCaller.isValid(it) },
            )
        }

        /** Sends the pick of [match] for [typed] through [client], when it is one to send. Fire-and-forget. */
        fun send(client: TransitousClient, match: GeocodeMatch, typed: String?) {
            val pick = typed?.let { of(match, it) } ?: return
            client.sendSearchPick(pick)
        }
    }
}

/**
 * The search caller (owner, 2026-12-09): a random value made once each time the app starts and held in memory only. It is
 * never stored, never logged and never sent anywhere but with a search pick, so the map can count distinct callers without
 * knowing who they are (it keeps only a keyed hash, at most 30 days).
 */
object SearchPickCaller {
    const val MIN_LENGTH = 16
    const val MAX_LENGTH = 64
    private const val ALPHABET = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"
    private val random = SecureRandom()

    /** This run's caller: made on first use, gone when the process ends. */
    val current: String by lazy { make() }

    /** A new random caller of [length] characters (16 to 64; letters, digits, '-' and '_'). */
    fun make(length: Int = 32): String {
        val count = length.coerceIn(MIN_LENGTH, MAX_LENGTH)
        return buildString { repeat(count) { append(ALPHABET[random.nextInt(ALPHABET.length)]) } }
    }

    /** The shape the map accepts: 16 to 64 letters, digits, '-' and '_'. */
    fun isValid(caller: String): Boolean =
        caller.length in MIN_LENGTH..MAX_LENGTH && caller.all { it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' || it == '-' || it == '_' }
}

/** Where fire-and-forget picks run: not tied to a screen, so leaving the search does not cancel one. */
private val searchPickScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

/** Runs [block] on [searchPickScope] and waits for nothing. */
internal fun fireAndForget(block: suspend () -> Unit) {
    searchPickScope.launch { block() }
}
