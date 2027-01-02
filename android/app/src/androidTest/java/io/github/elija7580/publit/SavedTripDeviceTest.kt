// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import android.content.Context
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.TripStore
import io.github.elija7580.publit.notify.TripNotifications
import io.github.elija7580.publit.ui.TripSession
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.nio.file.Files
import java.time.Instant

@RunWith(AndroidJUnit4::class)
class SavedTripDeviceTest {
    /** FavoritesView removes the leave reminder for the deleted trip only. */
    @Test fun deletingAnotherUpcomingTripKeepsTheLiveTripAndItsReminder() {
        val ctx = InstrumentationRegistry.getInstrumentation().targetContext
        val folder = Files.createTempDirectory(ctx.cacheDir.toPath(), "trips").toFile()
        val store = TripStore(folder)
        val start = Instant.now().plusSeconds(3600)
        val route = Itinerary(id = "first", duration = 600, startTime = start, endTime = start.plusSeconds(600), legs = emptyList())
        val a = store.save(route, "A", "B")
        val b = store.save(route.copy(id = "later", startTime = start.plusSeconds(3600), endTime = start.plusSeconds(4200)), "C", "D")
        store.start(b.id)
        // Simulate pending reminders without scheduling a real alarm or requesting notification permission.
        val prefs = ctx.getSharedPreferences("publit.reminders", Context.MODE_PRIVATE)
        val keys = prefs.getStringSet("keys", emptySet()).orEmpty()
        try {
            prefs.edit().putStringSet("keys", keys + TripNotifications.leaveKey(a.id) + TripNotifications.leaveKey(b.id)).apply()
            assertTrue(TripNotifications.isLeaveScheduled(ctx, a.id))
            TripSession.forget(ctx, store, a)
            assertFalse(TripNotifications.isLeaveScheduled(ctx, a.id))
            assertTrue(TripNotifications.isLeaveScheduled(ctx, b.id))
            assertNull(store.trip(a.id))
            assertEquals(b.id, store.state.value.activeId)
        } finally {
            prefs.edit().putStringSet("keys", keys).apply()
            folder.deleteRecursively()
        }
    }
}
