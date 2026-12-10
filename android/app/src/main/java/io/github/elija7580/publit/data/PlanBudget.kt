// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlin.coroutines.AbstractCoroutineContextElement
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.coroutineContext

/**
 * Transitous' limit for route searches (and live map vehicles), per IP address, as its nginx sets it
 * (public-transport/transitous, ansible/roles/nginx: limit_req zone=api_ip rate=20r/m burst=20 delay=10,
 * limit_conn api_ip_ua_conn 3 on /plan and /map/trips): 20 a minute, 10 more at once, each further one held back
 * 3 s more than the one before, and a fourth at the same time refused (429). iOS: PlanBudget.swift.
 *
 * The app asks for much more than the route list (second walk limit, late trains, cycling/driving, catching a
 * change earlier, the minute's refresh, the map), so a few searches in a row used up the allowance and the next one
 * waited in the server's queue until it timed out (iPhone diagnostics 07.–10.12.2026). The app now keeps the same
 * count: at most three at once, and extras (run inside [extra]) start only while enough is left for the person's
 * next search; an extra that would wait longer than [EXTRA_PATIENCE_MS] is dropped (CancellationException).
 */
class PlanBudget(private val clock: () -> Long = System::currentTimeMillis) {
    /** Marks work nobody waits for right now: `withContext(PlanBudget.Extra) { … }` or [extra]. */
    object Extra : AbstractCoroutineContextElement(Key) { object Key : CoroutineContext.Key<Extra> }

    private val lock = Mutex()
    private var tokens = CAPACITY
    private var updated = clock()
    private var running = 0

    private fun refill(now: Long) {
        tokens = minOf(CAPACITY, tokens + (now - updated) / 1000.0 * RATE_PER_SECOND)
        updated = now
    }

    suspend fun available(): Double = lock.withLock { refill(clock()); tokens }
    suspend fun inFlight(): Int = lock.withLock { running }

    suspend fun enter(extra: Boolean) {
        val started = clock()
        while (true) {
            val go = lock.withLock {
                val now = clock()
                refill(now)
                val ok = if (extra) running < MAX_AT_ONCE - 1 && tokens >= RESERVE + 1 else running < MAX_AT_ONCE
                if (ok) { running++; tokens -= 1 }
                else if (extra && now - started > EXTRA_PATIENCE_MS) throw CancellationException("extra dropped: Transitous allowance low")
                ok
            }
            if (go) return
            delay(150)
        }
    }

    // NonCancellable: leave runs from a finally, often because the search was cancelled; withLock would then throw
    // without running the body and the slot would leak (three leaks and every search waits forever).
    suspend fun leave(status: Int?) = withContext(NonCancellable) {
        lock.withLock {
            running = maxOf(0, running - 1)
            // Refused by the server: our count was too kind, start from empty.
            if (status == 429) { refill(clock()); tokens = minOf(tokens, 0.0) }
        }
    }

    companion object {
        val shared = PlanBudget()
        const val RATE_PER_SECOND = 20.0 / 60
        const val CAPACITY = 10.0
        const val MAX_AT_ONCE = 3
        const val RESERVE = 3.0
        const val EXTRA_PATIENCE_MS = 20_000L

        fun isLimited(url: String): Boolean {
            val path = url.substringBefore('?')
            return path.endsWith("/plan") || path.endsWith("/map/trips") || path.endsWith("/one-to-all")
        }

        suspend fun isExtra(): Boolean = coroutineContext[Extra.Key] != null

        suspend fun <T> extra(block: suspend () -> T): T = withContext(Extra) { block() }
    }
}
