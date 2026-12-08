// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.TransitGraphClient
import kotlinx.serialization.Serializable
import java.time.Duration
import java.time.Instant
import java.time.ZoneId

/** One leg for the map's `POST journeys/usual-status` (`UsualRouteLegRequest`). An empty operator means the map cannot check the line. */
@Serializable
data class UsualLegRequest(
    val operatorGlobalId: String = "",
    val routeShortName: String? = null,
    val tripShortName: String? = null,
    val fromStationGlobalId: String? = null,
    val toStationGlobalId: String? = null,
    val fromName: String? = null,
    val toName: String? = null,
)

@Serializable
data class UsualStatusRequest(val fromUtc: String, val toUtc: String, val legs: List<UsualLegRequest>)

@Serializable
data class UsualStationStatus(
    val state: String = "NotAsked",
    val globalId: String? = null,
    val successorGlobalId: String? = null,
    val successorName: String? = null,
)

@Serializable
data class UsualCancellations(val cancelledTrips: Int = 0, val scheduledTrips: Int = 0, val observableTrips: Int = 0, val source: String = "")

@Serializable
data class UsualAlert(val header: String? = null, val description: String? = null, val severity: String? = null)

@Serializable
data class UsualLegStatus(
    val operatorKnown: Boolean = false,
    val operatorName: String? = null,
    val zoneKnown: Boolean = false,
    val lineState: String = "NotAsked",
    val fromStation: UsualStationStatus = UsualStationStatus(),
    val toStation: UsualStationStatus = UsualStationStatus(),
    val alertsChecked: Boolean = false,
    val alerts: List<UsualAlert> = emptyList(),
    val cancellations: UsualCancellations? = null,
)

@Serializable
data class UsualStatusResponse(val checkedAt: String = "", val legs: List<UsualLegStatus> = emptyList())

/** One line of a card's status. [warning] lines get the warning colour. */
data class UsualLine(val text: String, val warning: Boolean)

/** The checks of a usual route: its status on the map, and its ticket prices now. Nothing is checked without a zone. */
object UsualRouteChecks {
    /** The route's zone, from its first leg, or null when the leg has none (nothing is guessed). */
    fun zoneOf(journey: JourneyDto): ZoneId? {
        val name = journey.routeLegs.firstOrNull()?.fromTimeZone ?: return null
        return runCatching { ZoneId.of(name) }.getOrNull()
    }

    /** The map's status for the window from [now] to the end of the operator's day. Null when there is no zone or no leg. */
    suspend fun status(journey: JourneyDto, now: Instant): UsualStatusResponse? {
        val zone = zoneOf(journey) ?: return null
        val end = UsualRouteRules.endOfLocalDay(now, zone)
        val legs = journey.routeLegs.map { leg ->
            UsualLegRequest(
                operatorGlobalId = leg.operatorGlobalId.orEmpty(),
                routeShortName = leg.routeShortName,
                tripShortName = leg.tripShortName,
                fromStationGlobalId = leg.fromStationGlobalId,
                toStationGlobalId = leg.toStationGlobalId,
                fromName = leg.fromName,
                toName = leg.toName,
            )
        }
        return TransitGraphClient.post<UsualStatusRequest, UsualStatusResponse>(
            "journeys/usual-status",
            UsualStatusRequest(fromUtc = now.toString(), toUtc = end.toString(), legs = legs),
        )
    }

    /**
     * The route's ticket prices now: its legs moved to the next departure (`pricingDeparture`), priced by `fares/price`,
     * as facts for the price-change rule. Null when the legs cannot be timed.
     */
    suspend fun prices(journey: JourneyDto, now: Instant): List<UsualPriceFact>? {
        val zone = zoneOf(journey) ?: return null
        val schedule = journey.usualSchedule
        val firstStart = journey.routeLegs.firstOrNull()?.let { runCatching { Instant.parse(it.startTime) }.getOrNull() } ?: return null
        val leaveAt = schedule?.let { UsualRouteRules.parseLeaveAt(it.leaveAt) }
        val target = UsualRouteRules.pricingDeparture(now, zone, leaveAt, schedule?.days ?: 0)
        val shift = Duration.between(firstStart, target)
        val legs = journey.routeLegs.map { leg ->
            val start = runCatching { Instant.parse(leg.startTime) }.getOrNull() ?: return null
            val end = runCatching { Instant.parse(leg.endTime) }.getOrNull() ?: return null
            leg.copy(
                startTime = start.plus(shift).toString(),
                endTime = end.plus(shift).toString(),
                scheduledStartTime = null,
                scheduledEndTime = null,
            )
        }
        val price = SherlanePricing.price(legs)
        return price.tickets.map { UsualPriceFact(it.productId, it.nameEn.ifBlank { it.nameHr }, it.priceState, it.amount, it.currency) }
    }

    /** A usual route's check older than this is checked again when its card is on screen. */
    const val MAX_AGE_SECONDS = 180L

    /** True when the route was never checked, or its last check is at least [MAX_AGE_SECONDS] old. */
    fun isStale(checkedAt: Instant?, now: Instant): Boolean =
        checkedAt == null || Duration.between(checkedAt, now).seconds >= MAX_AGE_SECONDS

    /** The fares a route was saved with, as the same facts. */
    fun savedPrices(journey: JourneyDto): List<UsualPriceFact> =
        journey.priceSnapshot?.tickets.orEmpty().map { UsualPriceFact(it.productId, it.nameEn.ifBlank { it.nameHr }, it.priceState, it.amount, it.currency) }
}

/** The card's text for a status answer, and the changes worth a notification. Pure. */
object UsualRouteText {
    fun lines(status: UsualStatusResponse, labels: List<String>): List<UsualLine> {
        val out = ArrayList<UsualLine>()
        status.legs.forEachIndexed { index, leg ->
            val label = labels.getOrNull(index)?.takeIf { it.isNotBlank() } ?: L10n.t("This route")
            if (leg.lineState == "NotFound") {
                out += UsualLine(L10n.f("%s is not in the timetable any more", label), true)
                return@forEachIndexed
            }
            if (!leg.alertsChecked) out += UsualLine(L10n.f("Alerts for %s were not checked", label), true)
            leg.alerts.forEach { out += UsualLine(it.header?.takeIf { h -> h.isNotBlank() } ?: it.description.orEmpty().ifBlank { L10n.t("Service alert") }, true) }
            listOf(leg.fromStation, leg.toStation).forEach { stop ->
                when (stop.state) {
                    "Retired" -> out += UsualLine(L10n.t("A stop on this route is closed"), true)
                    "Gone" -> out += UsualLine(L10n.t("A stop on this route is gone"), true)
                    "Replaced" -> if (!stop.successorName.isNullOrBlank()) out += UsualLine(L10n.f("A stop on this route is now %s", stop.successorName.orEmpty()), true)
                }
            }
            leg.cancellations?.takeIf { it.cancelledTrips > 0 }?.let {
                out += UsualLine(L10n.f("%d of %d runs cancelled (%s)", it.cancelledTrips, it.scheduledTrips, it.source), true)
            }
            if (out.isEmpty() && leg.alertsChecked) out += UsualLine(L10n.f("No changes reported for %s", label), false)
        }
        return out
    }

    /** The warning lines only: what a notification is about. */
    fun changes(status: UsualStatusResponse, labels: List<String>): List<UsualLine> = lines(status, labels).filter { it.warning }
}
