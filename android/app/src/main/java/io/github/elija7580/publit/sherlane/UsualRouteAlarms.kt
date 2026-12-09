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
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.github.elija7580.publit.MainActivity
import io.github.elija7580.publit.PublitApplication
import io.github.elija7580.publit.R
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.notify.TripNotifications
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeout
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

private const val TAG = "UsualRouteAlarms"
private const val CHANNEL = "usual-routes"

/**
 * The usual routes' background checks (ported from the MAUI app's `AndroidUsualRouteAlarms`). Each route has one inexact alarm
 * (`setAndAllowWhileIdle`, so no exact-alarm permission is asked), with its own request code. It is set to the route's next check
 * (the leave time less the lead, and 20:00 the evening before), after each save, schedule change, fire and reboot; it is cancelled when
 * the route has no check to make. Nothing is armed while notifications are off (a check would have nothing to show). The routes are read
 * from this phone, so the checks work signed out.
 */
object UsualRouteAlarms {
    const val ACTION = "io.github.elija7580.publit.USUAL_CHECK"
    const val EXTRA_ROUTE = "usualRoute"
    const val EXTRA_ARMED_AT = "usualArmedAt"
    /** The value of [TripNotifications.EXTRA_TRIP] that opens Nearby on the usual routes' cards. */
    const val OPEN_PREFIX = "usual:"

    fun notificationsAllowed(context: Context): Boolean {
        val granted = Build.VERSION.SDK_INT < 33 ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        return granted && NotificationManagerCompat.from(context).areNotificationsEnabled()
    }

    /** Arms (or cancels) every route on the phone. Called at start, after boot and after a sign-in merge. */
    fun syncAll(context: Context, routes: List<UsualRoute>) = routes.forEach { sync(context, it) }

    /** Arms the route's next check, or cancels it: no schedule, notify off, no known zone, no next check, or notifications off. */
    fun sync(context: Context, route: UsualRoute, now: Instant = Instant.now()) {
        try {
            val timing = route.timing
            if (timing == null) {
                if (route.schedule?.notify == true && route.zone == null) Log.i(TAG, "a usual route has no known zone; no checks are made for it")
                cancel(context, route.id)
                return
            }
            if (!notificationsAllowed(context)) { cancel(context, route.id); return }
            val next = UsualRouteRules.next(timing, now) ?: run { cancel(context, route.id); return }
            val alarms = context.getSystemService(AlarmManager::class.java) ?: return
            // Inexact on purpose: the check may run a few minutes late, and the card shows the same facts when the rider opens the app.
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.at.toEpochMilli(),
                pending(context, route.id, next.at, PendingIntent.FLAG_UPDATE_CURRENT)!!)
        } catch (e: Exception) {
            Log.w(TAG, "usual route not armed: ${e.javaClass.simpleName}")
        }
    }

    fun cancel(context: Context, routeId: String) {
        val p = pending(context, routeId, null, PendingIntent.FLAG_NO_CREATE) ?: return
        context.getSystemService(AlarmManager::class.java)?.cancel(p)
        p.cancel()
    }

    private fun pending(context: Context, routeId: String, at: Instant?, mode: Int): PendingIntent? {
        val intent = Intent(context, UsualRouteReceiver::class.java).setAction(ACTION)
            .putExtra(EXTRA_ROUTE, routeId)
            .putExtra(EXTRA_ARMED_AT, at?.epochSecond ?: 0L)
        return PendingIntent.getBroadcast(context, requestCode(routeId), intent, PendingIntent.FLAG_IMMUTABLE or mode)
    }

    /** One request code per route, so each route keeps its own alarm. */
    private fun requestCode(routeId: String): Int = ("usualcheck:$routeId").hashCode()
}

/** Runs a route's check when its alarm fires. The work runs off the main thread (goAsync) and always re-arms the next check. */
class UsualRouteReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val routeId = intent.getStringExtra(UsualRouteAlarms.EXTRA_ROUTE) ?: return
        val armedAt = intent.getLongExtra(UsualRouteAlarms.EXTRA_ARMED_AT, 0L)
        val app = context.applicationContext
        val pending = goAsync()
        CoroutineScope(SupervisorJob() + Dispatchers.IO).launch {
            try {
                UsualRouteRunner.run(app, routeId, Instant.ofEpochSecond(armedAt))
            } catch (e: Exception) {
                Log.w(TAG, "usual route check failed: ${e.javaClass.simpleName}")
            } finally {
                pending.finish()
            }
        }
    }
}

/**
 * One check of a route, for the instant its alarm was set for (MAUI `UsualRouteCheckReceiver.CheckAsync`): the map's status in the
 * check's window and the fares' price, then one notification with the changes not yet announced. A failed or timed-out check (20
 * seconds) notifies nothing, is logged, and is re-armed for the next instant; it is never reported as clear.
 */
object UsualRouteRunner {
    private const val LIMIT_MS = 20_000L

    suspend fun run(context: Context, routeId: String, armedAt: Instant) {
        val store = (context.applicationContext as? PublitApplication)?.usualRoutes ?: return
        val route = store.route(routeId)
        if (route == null) {
            UsualRouteAlarms.cancel(context, routeId)
            return
        }
        try {
            val timing = route.timing ?: return
            val check = UsualRouteRules.planAt(timing, armedAt) ?: return
            withTimeout(LIMIT_MS) {
                val now = Instant.now()
                val (from, to) = UsualRouteRules.windowFor(check, now, timing.zone)
                val status = UsualRouteChecker.status(route, now, from, to)
                if (!status.ok) {
                    Log.w(TAG, "usual route status failed; nothing is announced")
                    return@withTimeout
                }
                // A price that failed is no change; it never adds an item.
                val price = UsualRouteChecker.price(route, now)
                val items = status.items + (if (price.ok) price.items() else emptyList())
                val notified = UsualRouteNotified(context)
                val keys = items.map { it.key }
                val fresh = notified.unseen(route.id, keys, now)
                notified.remember(route.id, keys, now)
                if (fresh.isEmpty()) return@withTimeout
                val shown = items.filter { it.key in fresh }.map {
                    if (check.kind == UsualCheckKind.EVENING) L10n.f("Tomorrow: %@", it.text) else it.text
                }
                var body = shown.take(2).joinToString("\n")
                if (shown.size > 2) body += "\n" + L10n.f("and %lld more", shown.size - 2)
                body += "\n" + L10n.f("Checked %@", now.atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("HH:mm")))
                UsualRouteNotifications.post(context, route.id, UsualRouteChecker.notificationTitle(route), body, now)
            }
        } catch (e: kotlinx.coroutines.TimeoutCancellationException) {
            Log.w(TAG, "usual route check ran past 20 seconds; nothing is announced")
        } finally {
            // Whatever happened, the next check is armed: a failed check is retried at the next instant, never reported as clear.
            store.route(routeId)?.let { UsualRouteAlarms.sync(context, it) }
        }
    }
}

/** The usual routes' notification: on its own channel, titled with the route, tapped to open Nearby with the route's card. */
object UsualRouteNotifications {
    fun post(context: Context, routeId: String, title: String, body: String, checkedAt: Instant) {
        if (!UsualRouteAlarms.notificationsAllowed(context)) return
        if (Build.VERSION.SDK_INT >= 26) {
            context.getSystemService(NotificationManager::class.java)
                ?.createNotificationChannel(NotificationChannel(CHANNEL, L10n.t("Usual routes"), NotificationManager.IMPORTANCE_DEFAULT))
        }
        val open = Intent(context, MainActivity::class.java)
            .putExtra(TripNotifications.EXTRA_TRIP, UsualRouteAlarms.OPEN_PREFIX + routeId)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val tap = PendingIntent.getActivity(context, ("usualopen:$routeId").hashCode(), open,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val n = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_launcher_monochrome)
            .setContentTitle(title)
            .setContentText(body.lineSequence().first())
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setContentIntent(tap)
            .build()
        try {
            NotificationManagerCompat.from(context).notify(("usualroute:$routeId:${checkedAt.toEpochMilli()}").hashCode(), n)
        } catch (e: SecurityException) {
            Log.w(TAG, "notification refused")
        }
    }
}

/**
 * The phone's record of the changes already announced (once per change, 14 days), kept in its own preferences as JSON. The evening check stores its items, so the morning check does not
 * announce them again.
 */
class UsualRouteNotified(context: Context) {
    private val prefs: SharedPreferences = context.applicationContext.getSharedPreferences("publit-usual", Context.MODE_PRIVATE)

    fun unseen(routeId: String, itemKeys: List<String>, now: Instant): List<String> =
        UsualNotifiedRules.unseen(load(), routeId, itemKeys, now)

    @Synchronized fun remember(routeId: String, itemKeys: List<String>, now: Instant) {
        val kept = UsualNotifiedRules.remember(load(), routeId, itemKeys, now)
        prefs.edit().putString(SEEN_KEY, encode(kept)).apply()
    }

    private fun load(): Map<String, Instant> = decode(prefs.getString(SEEN_KEY, null))

    companion object {
        private const val SEEN_KEY = "seen"

        private val ser = kotlinx.serialization.builtins.MapSerializer(
            kotlinx.serialization.serializer<String>(), kotlinx.serialization.serializer<Long>())

        /** The record as JSON (item key → epoch millis first seen). A damaged record is read as empty. */
        fun decode(text: String?): Map<String, Instant> {
            if (text.isNullOrBlank()) return emptyMap()
            return runCatching { kotlinx.serialization.json.Json.decodeFromString(ser, text) }.getOrNull()
                ?.mapValues { Instant.ofEpochMilli(it.value) } ?: emptyMap()
        }

        fun encode(seen: Map<String, Instant>): String =
            kotlinx.serialization.json.Json.encodeToString(ser, seen.mapValues { it.value.toEpochMilli() })
    }
}
