// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import android.util.Log
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.Fares
import io.github.elija7580.publit.data.TransitGraphClient
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

private const val TAG = "UsualRouteCheck"

/** One leg for the map's `POST journeys/usual-status` (`UsualRouteLegRequest`). */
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

/** `UsualRouteAlertDto`: the fields the card reads. `origin` "general" is a general event (roadworks, weather), a warning only. */
@Serializable
data class UsualAlert(
    val header: String? = null,
    val description: String? = null,
    val sourceName: String? = null,
    val origin: String? = null,
    val activeUntilUtc: String? = null,
)

/** `PlanGeneralWarningDto`: a general event near the leg, already worded by the map. */
@Serializable
data class UsualGeneralWarning(val sentence: String? = null, val header: String? = null)

/** `ReadNoticeResponse`, the fields the card reads: whose notice, its date and its header. */
@Serializable
data class UsualReadNotice(
    val operatorName: String = "",
    val officialName: String = "",
    val header: String? = null,
    val noticeDate: String? = null,
)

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
    val generalWarnings: List<UsualGeneralWarning> = emptyList(),
    val readNotices: List<UsualReadNotice> = emptyList(),
    val cancellations: UsualCancellations? = null,
)

@Serializable
data class UsualStatusResponse(val checkedAt: String = "", val legs: List<UsualLegStatus> = emptyList())

/** The status of a usual route's check: the card's lines, the notifiable items, or why it failed (never "no changes"). */
data class UsualStatusCheck(val ok: Boolean, val lines: List<UsualLine>, val items: List<UsualCheckItem>, val checkedAt: Instant?, val failureText: String?)

/** The price check: the tickets whose price changed since the save. [ok] is false when it failed (a failure is never a change). */
data class UsualPriceCheck(val ok: Boolean, val answer: JourneyPrice?, val changes: List<UsualPriceChange>) {
    fun lines(): List<String> = changes.map { UsualRouteRules.priceLine(it, Fares::format, L10n::t) }
    fun items(): List<UsualCheckItem> = changes.mapIndexed { i, c -> UsualRouteRules.priceItem(c, lines()[i]) }
}

/**
 * The status and price checks of a usual route, ported from the MAUI app's `UsualRouteChecker`. The card on Nearby and the background
 * check share it, so both ask the same questions and read the same answers. Each check fails on its own; a failure is never reported as
 * a clear route.
 */
object UsualRouteChecker {
    /** The window of "today" for a card: from now to the next midnight in the route's zone (a day when the zone is unknown). */
    fun endOfToday(route: UsualRoute, now: Instant): Instant =
        route.zone?.let { UsualRouteRules.endOfLocalDay(now, it) } ?: now.plusSeconds(24 * 3600)

    /**
     * The status of a route for the window [from] to [to]. A leg the map cannot check is reported as not checked, and no call is made
     * when no leg can be checked.
     */
    suspend fun status(route: UsualRoute, now: Instant, from: Instant, to: Instant): UsualStatusCheck {
        val transit = route.legs.filter { it.isTransit }
        if (transit.isEmpty()) return failed(L10n.t("This route has no transit leg to check."))
        val checkable = transit.filter { UsualRouteRules.isCheckable(it) }
        val dates = transit.map { localDate(it, now) }
        if (checkable.isEmpty()) {
            val facts = transit.map { factOf(route, it, null) }
            return UsualStatusCheck(true, UsualRouteRules.statusLines(facts, L10n::t), UsualRouteRules.items(facts, dates, L10n::t), now, null)
        }
        val answer = try {
            TransitGraphClient.post<UsualStatusRequest, UsualStatusResponse>(
                "journeys/usual-status",
                UsualStatusRequest(from.toString(), to.toString(), checkable.map { requestLeg(it) }),
            )
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.w(TAG, "usual-status failed: ${e.javaClass.simpleName}")
            return failed(UsualRouteRules.failedStatus(UsualRouteRules.lineLabel(transit[0]), L10n::t).text)
        }
        val facts = transit.map { leg ->
            val i = checkable.indexOf(leg)
            factOf(route, leg, if (i >= 0) answer.legs.getOrNull(i) else null)
        }
        val checkedAt = runCatching { Instant.parse(answer.checkedAt) }.getOrNull() ?: now
        return UsualStatusCheck(true, UsualRouteRules.statusLines(facts, L10n::t), UsualRouteRules.items(facts, dates, L10n::t), checkedAt, null)
    }

    /**
     * The price of a route at its usual time (the next one, or now when there is no schedule), compared with the saved snapshot. A price
     * that is unknown on either side is never a change; a failed call is not ok, and changes nothing.
     */
    suspend fun price(route: UsualRoute, now: Instant): UsualPriceCheck {
        if (route.legs.isEmpty()) return UsualPriceCheck(false, null, emptyList())
        val zone = route.zone
        val schedule = route.schedule
        val leaveAt = schedule?.let { UsualRouteRules.parseLeaveAt(it.leaveAt) }
        val target = if (zone == null || leaveAt == null) now else UsualRouteRules.pricingDeparture(now, zone, leaveAt, schedule.days)
        val times = route.legs.map { leg ->
            val start = runCatching { Instant.parse(leg.startTime) }.getOrNull() ?: return UsualPriceCheck(false, null, emptyList())
            val end = runCatching { Instant.parse(leg.endTime) }.getOrNull() ?: return UsualPriceCheck(false, null, emptyList())
            start to end
        }
        val moved = UsualRouteRules.retime(times, target)
        val legs = route.legs.mapIndexed { i, leg ->
            leg.copy(startTime = moved[i].first.toString(), endTime = moved[i].second.toString(), scheduledStartTime = null, scheduledEndTime = null)
        }
        val answer = try {
            SherlanePricing.price(legs)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.w(TAG, "price failed: ${e.javaClass.simpleName}")
            return UsualPriceCheck(false, null, emptyList())
        }
        val saved = route.priceSnapshot ?: return UsualPriceCheck(true, answer, emptyList())
        return UsualPriceCheck(true, answer, UsualRouteRules.priceChanges(facts(saved), facts(answer)))
    }

    /** The notification's title: the route's name and its first line, "Work (tram 2)". */
    fun notificationTitle(route: UsualRoute): String {
        val label = route.legs.firstOrNull { it.isTransit }?.let { UsualRouteRules.lineLabel(it) }.orEmpty()
        return if (label.isEmpty()) route.name else L10n.f("%@ (%@)", route.name, label)
    }

    private fun failed(text: String) = UsualStatusCheck(false, listOf(UsualLine(text, true)), emptyList(), null, text)

    private fun facts(price: JourneyPrice): List<UsualPriceFact> {
        val hr = L10n.locale.language == "hr"
        return price.tickets.map { UsualPriceFact(it.productId, if (hr) it.nameHr.ifBlank { it.nameEn } else it.nameEn.ifBlank { it.nameHr }, it.priceState, it.amount, it.currency) }
    }

    private fun legZone(leg: RouteLeg): ZoneId =
        leg.fromTimeZone?.let { runCatching { ZoneId.of(it) }.getOrNull() } ?: ZoneId.systemDefault()

    private fun localDate(leg: RouteLeg, now: Instant): LocalDate = UsualRouteRules.localDateOf(now, legZone(leg))

    private fun requestLeg(leg: RouteLeg) = UsualLegRequest(
        operatorGlobalId = leg.operatorGlobalId.orEmpty(),
        routeShortName = leg.routeShortName,
        tripShortName = leg.tripShortName,
        fromStationGlobalId = leg.fromStationGlobalId,
        toStationGlobalId = leg.toStationGlobalId,
        fromName = leg.fromStopName ?: leg.fromName,
        toName = leg.toStopName ?: leg.toName,
    )

    private fun factOf(route: UsualRoute, leg: RouteLeg, reply: UsualLegStatus?): UsualLegFact {
        val label = UsualRouteRules.lineLabel(leg)
        val fromName = leg.fromStopName ?: leg.fromName
        val toName = leg.toStopName ?: leg.toName
        if (reply == null) {
            return UsualLegFact(label, agencyOf(route, leg, null), false, UsualLineState.NOT_ASKED,
                station(fromName), station(toName), false, emptyList(), null)
        }
        val general = L10n.t("General warning, not a timetable change:")
        val warnings = ArrayList<String>()
        reply.alerts.forEach { alert ->
            val line = alertLine(alert, legZone(leg))
            warnings += if (alert.origin == "general") "$general $line" else line
        }
        reply.generalWarnings.forEach { g ->
            (g.sentence?.takeIf { it.isNotBlank() } ?: g.header)?.takeIf { it.isNotBlank() }?.let { warnings += "$general $it" }
        }
        reply.readNotices.forEach { r ->
            val op = r.operatorName.ifBlank { r.officialName }
            val day = r.noticeDate?.let { runCatching { LocalDate.parse(it) }.getOrNull() }
            val warning = if (day == null) L10n.f("Read by AI from %@'s notice, may be wrong:", op)
                else L10n.f("Read by AI from %@'s notice of %@, may be wrong:", op, day.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(L10n.locale)))
            warnings += r.header?.takeIf { it.isNotBlank() }?.let { "$warning $it" } ?: warning
        }
        val cancellations = reply.cancellations?.let { c ->
            UsualCancellationFact(c.cancelledTrips, c.scheduledTrips, c.observableTrips, c.source.ifBlank { agencyOf(route, leg, reply) })
        }
        return UsualLegFact(label, agencyOf(route, leg, reply), reply.zoneKnown, lineState(reply.lineState),
            stationFact(reply.fromStation, fromName), stationFact(reply.toStation, toName), reply.alertsChecked, warnings, cancellations)
    }

    private fun alertLine(alert: UsualAlert, zone: ZoneId): String {
        val head = alert.header?.trim()?.takeIf { it.isNotEmpty() } ?: alert.description?.trim()?.takeIf { it.isNotEmpty() } ?: L10n.t("Service alert")
        val until = alert.activeUntilUtc?.let { runCatching { Instant.parse(if (it.endsWith("Z") || it.contains('+')) it else it + "Z") }.getOrNull() }
            ?.let { L10n.f("until %@", it.atZone(zone).format(DateTimeFormatter.ofPattern("d MMM", L10n.locale))) }
        return listOfNotNull(head, alert.sourceName?.takeIf { it.isNotBlank() }, until).joinToString(" · ")
    }

    private fun lineState(state: String): UsualLineState = when (state) {
        "Found" -> UsualLineState.FOUND
        "NotFound" -> UsualLineState.NOT_FOUND
        else -> UsualLineState.NOT_ASKED
    }

    private fun stationFact(s: UsualStationStatus, name: String?): UsualStationFact? {
        val kind = when (s.state) {
            "Active" -> UsualStationKind.ACTIVE
            "Replaced" -> UsualStationKind.REPLACED
            "Retired" -> UsualStationKind.RETIRED
            "Gone" -> UsualStationKind.GONE
            "NotAsked" -> UsualStationKind.NOT_ASKED
            else -> UsualStationKind.UNKNOWN
        }
        return UsualStationFact(kind, name.orEmpty(), s.successorName)
    }

    private fun station(name: String?): UsualStationFact? =
        name?.takeIf { it.isNotBlank() }?.let { UsualStationFact(UsualStationKind.ACTIVE, it) }

    /** The agency a card line names: the map's own, else the saved price's, else nothing (never invented). */
    private fun agencyOf(route: UsualRoute, leg: RouteLeg, reply: UsualLegStatus?): String {
        reply?.operatorName?.takeIf { it.isNotEmpty() }?.let { return it }
        reply?.cancellations?.source?.takeIf { it.isNotEmpty() }?.let { return it }
        reply?.alerts?.firstOrNull { !it.sourceName.isNullOrBlank() }?.sourceName?.let { return it }
        val index = route.legs.indexOf(leg)
        return route.priceSnapshot?.tickets?.firstOrNull { index >= 0 && index in it.legIndexes }?.operatorLabel.orEmpty()
    }
}
