// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.*
import io.github.elija7580.publit.data.MotionState.*
import io.github.elija7580.publit.data.RideEstimate.Basis.*
import io.github.elija7580.publit.data.RideLead.Anchor
import io.github.elija7580.publit.data.TripProgress.AtStop
import io.github.elija7580.publit.data.TripProgress.Between
import org.junit.Assert.*
import org.junit.Test
import java.time.Instant
import kotlin.math.sqrt

/** RideEstimateTests.swift: the same metro, time origin, five-second samples, dwell and drift cases. */
class RideEstimateTest {
    private val t0 = Instant.ofEpochSecond(1_800_000_000)
    private fun t(seconds: Int) = t0.plusSeconds(seconds.toLong())
    private fun stops(n: Int = 6) = List(n) { k ->
        val arr = t(k * 120)
        val dep = arr.plusSeconds(30)
        Place(name = "S$k", stopId = "s$k", lat = 48.1 + k * 0.005, lon = 11.5,
            arrival = arr, departure = dep, scheduledArrival = arr, scheduledDeparture = dep)
    }

    private fun samples(start: Instant, vararg phases: Pair<MotionState, Int>) = buildList {
        for ((state, seconds) in phases) repeat(seconds / 5) { add(MotionSample(start.plusSeconds(5L * size), state)) }
    }

    @Test fun classifierAndRootMeanSquare() {
        assertEquals(MOVING, MotionClassifier.state(0.06))
        assertEquals(STATIONARY, MotionClassifier.state(0.005))
        assertEquals(UNKNOWN, MotionClassifier.state(0.018))
        assertEquals(MOVING, MotionClassifier.state(0.018, automotive = true, stationary = false))
        assertEquals(STATIONARY, MotionClassifier.state(0.018, automotive = false, stationary = true))
        assertEquals(MOVING, MotionClassifier.state(0.08, automotive = false, stationary = true))
        assertEquals(UNKNOWN, MotionClassifier.state(null))
        assertNull(MotionClassifier.vibration(emptyList()))
        assertEquals(sqrt(0.0025 / 2), MotionClassifier.vibration(listOf(0.03, -0.04))!!, 1e-9)
    }

    @Test fun dwellsNeedARunAndAStandLongEnough() {
        val s = samples(t0, STATIONARY to 30, MOVING to 90, STATIONARY to 30, MOVING to 90, STATIONARY to 5,
            MOVING to 60, STATIONARY to 20)
        val stops = StopAndGo.dwells(s)
        assertEquals(2, stops.size)
        assertNotNull(stops.first().end)
        assertNull(stops.last().end)
        assertTrue(StopAndGo.dwells(samples(t0, STATIONARY to 30, MOVING to 10, STATIONARY to 30)).isEmpty())
        val unknown = samples(t0, MOVING to 60, UNKNOWN to 20, MOVING to 20, STATIONARY to 20)
        assertEquals(1, StopAndGo.dwells(unknown.reversed()).size)
    }

    @Test fun gpsWinsAndIsTheOnlyConfirmedSource() {
        val gps = RideEstimate.estimate(stops(), t(200), true, AtStop(2), null, emptyList())
        assertEquals(RideEstimate.Result(AtStop(2), GPS), gps)
        assertTrue(gps.fromGps)
        val live = RideEstimate.estimate(stops(), t(130), true, null, null, emptyList())
        assertEquals(LIVE_TIMES, live.basis)
        assertFalse(live.fromGps)
        val plan = RideEstimate.estimate(stops(), t(130), false, null, null, emptyList())
        assertEquals(TIMETABLE, plan.basis)
        assertEquals(TripProgress.at(t(130), stops()), plan.progress)
        assertEquals(L10n.t("Confirmed"), GPS.mark)
        for (basis in listOf(MOTION, LIVE_TIMES, TIMETABLE, LAST_FIX)) assertEquals(L10n.t("Estimated"), basis.mark)
        assertNotEquals(MOTION.label, LIVE_TIMES.label)
    }

    @Test fun lastFixAdvancesTheTimesOnlyWithinBounds() {
        val st = stops()
        assertEquals(160.0, RideLead.lead(AtStop(3), t(200), st), 0.0)
        assertEquals(-105.0, RideLead.lead(Between(1, 0.5), t(300), st), 0.0)
        assertEquals(0.0, RideLead.lead(AtStop(0), t(-200), st), 0.0)
        val anchor = Anchor.from(AtStop(2), t(60), st)!!
        assertEquals(180.0, anchor.lead, 0.0)
        val result = RideEstimate.estimate(st, t(130), true, null, anchor, emptyList())
        assertEquals(LAST_FIX, result.basis)
        assertEquals(TripProgress.at(t(310), st), result.progress)
        assertTrue(result.progress.stopValue(6) > TripProgress.at(t(130), st).stopValue(6))
        assertEquals(0.0, RideLead.usable(Anchor(t0, 20.0), t(130)), 0.0)
        assertEquals(0.0, RideLead.usable(Anchor(t0, 600.0), t(130)), 0.0)
        assertEquals(120.0, RideLead.usable(Anchor(t0, 120.0), t(130)), 0.0)
        assertEquals(0.0, RideLead.usable(Anchor(t0, 120.0), t(1201)), 0.0)
        val between = Anchor.from(Between(2, 0.4), t0, st)!!
        assertFalse(between.atStop)
        assertEquals(2, between.stopIndex)
        assertTrue(Anchor.from(AtStop(3), t0, st)!!.atStop)
        assertEquals(5, Anchor.from(TripProgress.Finished, t0, st)?.stopIndex)
    }

    @Test fun ridingPutsTheVehicleOnYou() {
        val st = stops()
        fun riding(speed: Double?) = VehiclePositionSource.riding(st[2].coordinate, speed, st, emptyList(), t(130))
        assertEquals(AtStop(2), riding(12.0))
        assertNull(riding(0.0))
        assertNull(riding(null))
        assertEquals(VehiclePositionSource.YOUR_LOCATION, VehiclePositionSource.estimate(riding(12.0), null, st, false, t(130)).second)
        val anchor = Anchor.from(AtStop(2), t(60), st)
        val result = VehiclePositionSource.estimate(null, anchor, st, false, t(200))
        assertEquals(VehiclePositionSource.LAST_FIX, result.second)
        assertEquals(TripProgress.at(t(380), st), result.first)
        assertEquals(VehiclePositionSource.TIMETABLE, VehiclePositionSource.estimate(null, null, st, false, t(200)).second)
    }

    @Test fun countsStopsFromTheAnchorEvenWithDelay() {
        val anchor = Anchor(t(120), stopIndex = 1)
        val s = samples(anchor.at, STATIONARY to 30, MOVING to 90, STATIONARY to 30, MOVING to 90, STATIONARY to 15)
        val counted = RideEstimate.estimate(stops(), t(375), true, null, anchor, s)
        assertEquals(RideEstimate.Result(AtStop(3), MOTION), counted)
        assertFalse(counted.fromGps)
        val moving = samples(anchor.at, STATIONARY to 30, MOVING to 45)
        val result = RideEstimate.estimate(stops(), t(195), true, null, anchor, moving)
        val progress = result.progress as Between
        assertEquals(1, progress.index)
        assertTrue(progress.fraction > 0.5 && progress.fraction <= 0.95)
        assertEquals(MOTION, result.basis)
        val late = samples(anchor.at, STATIONARY to 150, MOVING to 90, STATIONARY to 20)
        assertEquals(RideEstimate.Result(AtStop(2), MOTION), RideEstimate.estimate(stops(), t(380), false, null, anchor, late))
        val between = Anchor(t(280), stopIndex = 2, atStop = false)
        val run = samples(between.at, MOVING to 30, STATIONARY to 15)
        assertEquals(AtStop(3), RideEstimate.estimate(stops(), t(325), true, null, between, run).progress)
    }

    @Test fun driftStaleMotionAndLastStop() {
        val phases = List(5) { listOf(MOVING to 30, STATIONARY to 10) }.flatten().toTypedArray()
        assertEquals(LIVE_TIMES, RideEstimate.estimate(stops(10), t(200), true, null, Anchor(t0), samples(t0, *phases)).basis)
        val anchor = Anchor(t(120), stopIndex = 1)
        assertEquals(LIVE_TIMES, RideEstimate.estimate(stops(), t(280), true, null, anchor, samples(t(120), MOVING to 60)).basis)
        val end = Anchor(t(480), stopIndex = 4)
        val s = samples(end.at, MOVING to 60, STATIONARY to 20, MOVING to 60, STATIONARY to 20)
        assertEquals(AtStop(5), RideEstimate.estimate(stops(), t(640), true, null, end, s).progress)
    }

    @Test fun gpsFreshnessAndSensorPreRoll() {
        assertFalse(RideEstimate.gpsIsFresh(null, t0))
        assertTrue(RideEstimate.gpsIsFresh(t(-30), t0))
        assertFalse(RideEstimate.gpsIsFresh(t(-60), t0))
        assertFalse(RideEstimate.needsMotion(t(-7), t0))
        assertTrue(RideEstimate.needsMotion(t(-8), t0))
        assertTrue(RideEstimate.usableFix(45.0, 199f, riding = true))
        assertFalse(RideEstimate.usableFix(45.1, 199f, riding = true))
        assertTrue(RideEstimate.usableFix(119.0, 199f, riding = false))
        assertFalse(RideEstimate.usableFix(120.0, 199f, riding = false))
        assertFalse(RideEstimate.usableFix(1.0, 200f, riding = false))
        assertFalse(RideEstimate.usableFix(1.0, -1f, riding = false))
    }

    @Test fun getOffAlertFromEstimate() {
        assertTrue(GetOffWatch.isDueEstimated(GetOffAlert.ONE_STOP_BEFORE, AtStop(4), 6))
        assertFalse(GetOffWatch.isDueEstimated(GetOffAlert.ONE_STOP_BEFORE, AtStop(3), 6))
        assertTrue(GetOffWatch.isDueEstimated(GetOffAlert.TWO_STOPS_BEFORE, Between(3, 0.1), 6))
        assertFalse(GetOffWatch.isDueEstimated(GetOffAlert.APPROACHING, Between(4, 0.3), 6))
        assertTrue(GetOffWatch.isDueEstimated(GetOffAlert.APPROACHING, Between(4, 0.6), 6))
        assertTrue(GetOffWatch.isDueEstimated(GetOffAlert.APPROACHING, AtStop(5), 6))
        assertFalse(GetOffWatch.isDueEstimated(GetOffAlert.TIME_ONLY, AtStop(5), 6))
    }
}
