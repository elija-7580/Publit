// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import io.github.elija7580.publit.data.SherlaneClient
import kotlinx.serialization.Serializable

/** One ticket of a suggested trip (`JourneyLegResponse`), the fields Publit shows. Times are not read. */
@Serializable
data class SuggestionLeg(
    val ticketName: String? = null,
    val routeDescription: String? = null,
    val originName: String? = null,
    val destinationName: String? = null,
    val operatorNameSnapshot: String? = null,
) {
    /** "From → To", else the route or the ticket's name, else null. */
    val title: String?
        get() {
            val from = originName?.trim().orEmpty()
            val to = destinationName?.trim().orEmpty()
            if (from.isNotEmpty() && to.isNotEmpty()) return "$from → $to"
            return listOf(routeDescription, ticketName, from, to).map { it?.trim().orEmpty() }.firstOrNull { it.isNotEmpty() }
        }
}

/**
 * A suggested trip (`JourneySuggestionResponse`, `GET journeys/suggestions`; iOS `SherlaneJourneySuggestion`): tickets on the
 * account that are in no trip yet and look like one journey. The server never applies one; saving it is `POST journeys` with
 * the same ticket ids.
 */
@Serializable
data class JourneySuggestion(
    val suggestedName: String = "",
    /** Why these tickets were grouped, in words the server writes to be shown as they are. */
    val reason: String = "",
    val legs: List<SuggestionLeg> = emptyList(),
    val importedTicketIds: List<Int> = emptyList(),
    val ticketIds: List<Int> = emptyList(),
) {
    val key: String get() = JourneySuggestionRules.key(this)
}

/** `CreateJourneyRequest` for a suggestion: its name and its ticket ids, nothing else (a dated trip). */
@Serializable
data class SaveSuggestion(val name: String, val importedTicketIds: List<Int>, val ticketIds: List<Int>)

/** The pure rules of suggested trips: the key a dismissal is kept by, which ones are shown, and the name saved. */
object JourneySuggestionRules {
    /** The server's name limit (`CreateJourneyRequest.Name`). */
    const val NAME_LIMIT = 200
    /** Dismissals kept at most; the oldest go first. */
    const val DISMISSED_LIMIT = 200
    const val DISMISSED_KEY = "sherlane.suggestions.dismissed"

    /** The same tickets give the same key, in any order. */
    fun key(s: JourneySuggestion): String =
        "i:" + s.importedTicketIds.sorted().joinToString(",") + "|t:" + s.ticketIds.sorted().joinToString(",")

    /** The suggestions to show: not dismissed, and naming at least one ticket. */
    fun shown(list: List<JourneySuggestion>, dismissed: List<String>): List<JourneySuggestion> {
        val gone = dismissed.toSet()
        return list.filter { (it.importedTicketIds.isNotEmpty() || it.ticketIds.isNotEmpty()) && key(it) !in gone }
    }

    /** The dismissals after dismissing [s], newest last, at most [DISMISSED_LIMIT]. */
    fun dismissing(s: JourneySuggestion, dismissed: List<String>): List<String> {
        val k = key(s)
        return (dismissed.filter { it != k } + k).takeLast(DISMISSED_LIMIT)
    }

    /** The trip's name: the server's suggestion, else [fallback], cut to the server's limit. */
    fun name(s: JourneySuggestion, fallback: String): String = s.suggestedName.trim().ifEmpty { fallback }.take(NAME_LIMIT)

    fun request(s: JourneySuggestion, fallbackName: String) = SaveSuggestion(name(s, fallbackName), s.importedTicketIds, s.ticketIds)

    /** The stored dismissals (one key per line) and back. */
    fun parse(stored: String?): List<String> = stored.orEmpty().split('\n').filter { it.isNotBlank() }
    fun format(dismissed: List<String>): String = dismissed.joinToString("\n")
}

/** The suggestions client. Every call needs the signed-in account (the server answers 401 otherwise). */
object SherlaneJourneySuggestions {
    /** `GET journeys/suggestions` (`journeys.view`). */
    suspend fun list(): List<JourneySuggestion> = SherlaneClient.get("journeys/suggestions")

    /** Saves a suggestion as a trip on the account (`POST journeys` with its ticket ids). */
    suspend fun save(s: JourneySuggestion, fallbackName: String): JourneyDto =
        SherlaneClient.post<SaveSuggestion, JourneyDto>("journeys", JourneySuggestionRules.request(s, fallbackName))
}
