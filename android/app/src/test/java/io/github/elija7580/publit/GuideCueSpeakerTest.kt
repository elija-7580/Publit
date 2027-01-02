// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.GuideCueSpeaker
import io.github.elija7580.publit.notify.GuideUtterances
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Who says a cue of the live trip (iOS `testVoiceOverReadsCuesAndPublitsVoiceStaysQuiet`, Publit#300). */
class GuideCueSpeakerTest {
    @Test
    fun screenReaderReadsCuesAndPublitsVoiceStaysQuiet() {
        assertEquals(GuideCueSpeaker.SCREEN_READER, GuideCueSpeaker.choose(screenReaderRunning = true, spokenDirections = false))
        // Never two voices at once.
        assertEquals(GuideCueSpeaker.SCREEN_READER, GuideCueSpeaker.choose(screenReaderRunning = true, spokenDirections = true))
        assertEquals(GuideCueSpeaker.GUIDE_VOICE, GuideCueSpeaker.choose(screenReaderRunning = false, spokenDirections = true))
        assertEquals(GuideCueSpeaker.NOBODY, GuideCueSpeaker.choose(screenReaderRunning = false, spokenDirections = false))
    }

    @Test fun queuedDirectionsStopEvenWhileTheVoiceIsStarting() {
        val cues = GuideUtterances()
        cues.queue("Take U6")
        cues.stop()
        assertNull(cues.start(screenReaderRunning = false))
        cues.queue("Take U6")
        assertNull(cues.start(screenReaderRunning = true))
        assertNull(cues.start(screenReaderRunning = false))
    }

    @Test fun theNewestDirectionOwnsAudioFocus() {
        val cues = GuideUtterances()
        cues.queue("Take U6")
        cues.queue("Platform change: U6 now leaves from platform 52.")
        val first = cues.start(screenReaderRunning = false)!!
        assertEquals("Platform change: U6 now leaves from platform 52.", first.text)
        cues.queue("Get off here: Odeonsplatz")
        val next = cues.start(screenReaderRunning = false)!!
        assertNotEquals(first.id, next.id)
        assertEquals(next, cues.active)
        cues.stop()
        assertNull(cues.active)
    }
}
