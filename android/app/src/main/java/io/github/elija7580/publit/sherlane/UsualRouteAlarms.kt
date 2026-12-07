// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.github.elija7580.publit.R
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.Fares
import io.github.elija7580.publit.data.SherlaneAuth
import io.github.elija7580.publit.data.AuthState
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import java.time.Duration
import java.time.Instant

private const val TAG = "UsualRouteAlarms"
private const val CHANNEL = "usual"
private const val PREFS = "publit-usual"
private const val SEEN_KEY = "seen"

/**
 * Usual routes' checks on the phone: an inexact alarm at each route's next check (the morning check at leave time less the
 * lead, the evening check at 20:00 the day before). The alarm runs [UsualRouteReceiver], which asks the map and the fares,
 * notifies each change once, and arms the next check. Arming is repeated on sign-in and on every edit, so a reboot is covered
 * by the next start of the app.
 */
object UsualRouteAlarms {
    const val ACTION = "io.github.elija7580.publit.USUAL_CHECK"
    const val EXTRA_JOURNEY = "journey"

    /** The timing of a route's checks, or null when it has no schedule, notify is off, or it has no zone. */
    fun timingFor(journey: JourneyDto): UsualTiming? {
        val schedule = journey.usualSchedule ?: return null
        val zone = UsualRouteChecks.zoneOf(journey) ?: return null
        val first = journey.routeLegs.firstOrNull() ?: return null
        val last = journey.routeLegs.last()
        val planned = runCatching {
            Duration.between(Instant.parse(first.startTime), Instant.parse(last.endTime))
        }.getOrDefault(Duration.ZERO)
        return UsualRouteRules.timingOf(schedule.days, schedule.leaveAt, schedule.leadMinutes, schedule.notify, zone, planned)
    }

    /** Arms the next check of every route with a schedule. A route that cannot be timed is skipped, and logged. */
    fun armAll(context: Context, journeys: List<JourneyDto>, now: Instant = Instant.now()) {
        journeys.forEach { arm(context, it, now) }
    }

    /** Arms the next check of one route, replacing an alarm already set for it. */
    fun arm(context: Context, journey: JourneyDto, now: Instant = Instant.now()) {
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return
        val timing = timingFor(journey)
        if (timing == null) {
            cancel(context, journey.id)
            return
        }
        val next = UsualRouteRules.next(timing, now)
        if (next == null) {
            cancel(context, journey.id)
            return
        }
        val pending = pendingFor(context, journey.id)
        // Inexact: the system may move it a little, as the schedule allows.
        alarms.set(AlarmManager.RTC_WAKEUP, next.at.toEpochMilli(), pending)
    }

    /** Arms every usual route of the account, from the server's list. A failed list is logged, and nothing is armed. */
    suspend fun rearmAll(context: Context) {
        try {
            armAll(context, SherlaneJourneys.list(usual = true))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.w(TAG, "usual routes not armed: ${e.javaClass.simpleName}")
        }
    }

    fun cancel(context: Context, journeyId: Int) {
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return
        alarms.cancel(pendingFor(context, journeyId))
    }

    private fun pendingFor(context: Context, journeyId: Int): PendingIntent {
        val intent = Intent(context, UsualRouteReceiver::class.java)
            .setAction(ACTION)
            .putExtra(EXTRA_JOURNEY, journeyId)
        return PendingIntent.getBroadcast(context, journeyId, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }
}

/** Runs a route's check when its alarm fires, in the background of the receiver. */
class UsualRouteReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val journeyId = intent.getIntExtra(UsualRouteAlarms.EXTRA_JOURNEY, -1)
        if (journeyId < 0) return
        val pending = goAsync()
        val app = context.applicationContext
        CoroutineScope(SupervisorJob() + Dispatchers.IO).launch {
            try {
                UsualRouteRunner.run(app, journeyId)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w(TAG, "usual route check failed: ${e.javaClass.simpleName}")
            } finally {
                pending.finish()
            }
        }
    }
}

/** One check: asks the map and the fares, notifies each new change once, and arms the next check. */
object UsualRouteRunner {
    suspend fun run(context: Context, journeyId: Int, now: Instant = Instant.now()) {
        if (SherlaneAuth.state.value !is AuthState.SignedIn) return
        val journey = SherlaneJourneys.list(usual = true).firstOrNull { it.id == journeyId } ?: return
        val labels = journey.routeLegs.map { it.routeShortName.orEmpty() }
        val changes = ArrayList<Pair<String, String>>()
        UsualRouteChecks.status(journey, now)?.let { status ->
            UsualRouteText.changes(status, labels).forEach { changes += ("status:" + it.text) to it.text }
        }
        val prices = try {
            val current = UsualRouteChecks.prices(journey, now)
            if (current == null) emptyList() else UsualRouteRules.priceChanges(UsualRouteChecks.savedPrices(journey), current)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // A failed price is never a change: nothing is notified for it.
            Log.w(TAG, "usual route prices not checked: ${e.javaClass.simpleName}")
            emptyList()
        }
        prices.forEach { change ->
            val text = L10n.f(
                "Price changed: %s → %s (%s)",
                Fares.format(change.was, change.currency),
                Fares.format(change.now, change.currency),
                change.name,
            )
            changes += ("price:${change.productId}:${change.was}:${change.now}") to text
        }
        notifyNew(context, journey.id, changes, now)
        UsualRouteAlarms.arm(context, journey, now)
    }

    /** Notifies the changes not announced in the last 14 days, and remembers them. */
    private fun notifyNew(context: Context, routeId: Int, changes: List<Pair<String, String>>, now: Instant) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val seen = loadSeen(prefs.getString(SEEN_KEY, null))
        val fresh = UsualNotifiedRules.unseen(seen, routeId, changes.map { it.first }, now)
        if (fresh.isEmpty()) {
            saveSeen(prefs, seen, now)
            return
        }
        val byKey = changes.toMap()
        fresh.forEach { key ->
            seen[UsualNotifiedRules.key(routeId, key)] = now
            show(context, routeId, key, byKey[key].orEmpty())
        }
        saveSeen(prefs, seen, now)
    }

    private fun show(context: Context, routeId: Int, key: String, text: String) {
        if (text.isBlank()) return
        val manager = NotificationManagerCompat.from(context)
        ensureChannel(context)
        val needsPermission = Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        if (needsPermission || !manager.areNotificationsEnabled()) return
        val n = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_launcher_monochrome)
            .setContentTitle(L10n.t("Usual route"))
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setAutoCancel(true)
            .build()
        try {
            manager.notify((routeId.toString() + key).hashCode(), n)
        } catch (e: SecurityException) {
            Log.w(TAG, "notification refused")
        }
    }

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        manager.createNotificationChannel(NotificationChannel(CHANNEL, L10n.t("Usual routes"), NotificationManager.IMPORTANCE_HIGH))
    }

    /** The seen keys: one `key<TAB>epoch-millis` line each. Unreadable lines are forgotten, never announced again by accident. */
    internal fun loadSeen(text: String?): MutableMap<String, Instant> {
        val out = HashMap<String, Instant>()
        text.orEmpty().lineSequence().forEach { line ->
            val parts = line.split('\t')
            if (parts.size == 2) parts[1].toLongOrNull()?.let { out[parts[0]] = Instant.ofEpochMilli(it) }
        }
        return out
    }

    private fun saveSeen(prefs: android.content.SharedPreferences, seen: Map<String, Instant>, now: Instant) {
        val kept = seen.filter { (_, at) -> !UsualNotifiedRules.isExpired(at, now) }
        prefs.edit().putString(SEEN_KEY, kept.entries.joinToString("\n") { "${it.key}\t${it.value.toEpochMilli()}" }).apply()
    }
}
