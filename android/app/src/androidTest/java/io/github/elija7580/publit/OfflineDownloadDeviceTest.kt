// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import io.github.elija7580.publit.offline.OfflineAreaStore
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * A real download of an offline timetable on the emulator (#487: on Android no country could be downloaded),
 * the whole way the Download button takes: the published list, the file, unpacking, checking, installing.
 * Albania, the smallest file (under 100 kB).
 */
@RunWith(AndroidJUnit4::class)
class OfflineDownloadDeviceTest {
    @Test fun downloadsACountry() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val ctx = instrumentation.targetContext
        instrumentation.runOnMainSync { OfflineAreaStore.init(ctx) }
        runBlocking { OfflineAreaStore.loadList() }
        assertEquals(null, OfflineAreaStore.failures[""])
        val area = OfflineAreaStore.areas.minByOrNull { it.bytes }
        assertTrue("the published list is empty", area != null)
        area!!
        instrumentation.runOnMainSync {
            OfflineAreaStore.installed.firstOrNull { it.id == area.id }?.let { OfflineAreaStore.remove(it) }
            OfflineAreaStore.download(area)
        }
        val until = System.currentTimeMillis() + 120_000
        while (System.currentTimeMillis() < until) {
            var done = false
            instrumentation.runOnMainSync { done = !OfflineAreaStore.isLoading(area) }
            if (done) break
            Thread.sleep(250)
        }
        var failure: String? = null
        var installed = false
        instrumentation.runOnMainSync {
            failure = OfflineAreaStore.failures[area.id]
            installed = OfflineAreaStore.installed.any { it.id == area.id && it.built == area.built }
            OfflineAreaStore.installed.firstOrNull { it.id == area.id }?.let { OfflineAreaStore.remove(it) }
        }
        assertEquals(null, failure)
        assertTrue("${area.id} was not installed", installed)
    }
}
