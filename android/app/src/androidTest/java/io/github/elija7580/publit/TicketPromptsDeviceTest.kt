// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import android.os.SystemClock
import android.view.accessibility.AccessibilityNodeInfo
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ReleaseNotes
import io.github.elija7580.publit.data.TicketPrompts
import io.github.elija7580.publit.ui.ONBOARDING_DONE_KEY
import io.github.elija7580.publit.ui.START_TAB_KEY
import io.github.elija7580.publit.ui.TAB_TICKETS_KEY
import org.junit.Assert.assertFalse
import org.junit.Test
import org.junit.runner.RunWith

/** #503: use the real Plan toolbar and the same switches that TalkBack reaches. */
@RunWith(AndroidJUnit4::class)
class TicketPromptsDeviceTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()

    private fun await(label: String, condition: () -> Boolean) {
        val deadline = SystemClock.uptimeMillis() + 25_000
        while (!condition()) {
            check(SystemClock.uptimeMillis() < deadline) { "Timed out waiting for $label" }
            SystemClock.sleep(150)
        }
    }

    // Compose exposes virtual descendants. The platform text index does not
    // reliably return their content descriptions (notably the settings icon).
    private fun controls(root: AccessibilityNodeInfo): Sequence<AccessibilityNodeInfo> = sequence {
        yield(root)
        for (i in 0 until root.childCount) {
            val child = root.getChild(i) ?: continue
            yieldAll(controls(child))
        }
    }

    private fun tap(key: String, checked: Boolean? = null) {
        val label = L10n.t(key)
        await(label) {
            val root = instrumentation.uiAutomation.rootInActiveWindow ?: return@await false
            controls(root).any { match ->
                if (match.text?.toString() != label && match.contentDescription?.toString() != label) return@any false
                val button = generateSequence(match) { it.parent }.firstOrNull { it.isClickable } ?: return@any false
                button.isEnabled && (checked == null || button.isCheckable && button.isChecked == checked) &&
                    button.performAction(AccessibilityNodeInfo.ACTION_CLICK)
            }
        }
    }

    @Test fun singleTicketSwitchWorksWithTheTicketsTabHidden() {
        val prefs = instrumentation.targetContext.getSharedPreferences("publit", 0)
        val before = prefs.all
        val keys = listOf(START_TAB_KEY, ONBOARDING_DONE_KEY, ReleaseNotes.SEEN_BUILD_KEY,
            ReleaseNotes.SEEN_VERSION_KEY, TAB_TICKETS_KEY, TicketPrompts.KEY)
        try {
            prefs.edit().putString(START_TAB_KEY, "plan").putBoolean(ONBOARDING_DONE_KEY, true)
                .putInt(ReleaseNotes.SEEN_BUILD_KEY, Int.MAX_VALUE).putLong(ReleaseNotes.SEEN_VERSION_KEY, Long.MAX_VALUE)
                .putBoolean(TAB_TICKETS_KEY, false).remove(TicketPrompts.KEY).commit()
            ActivityScenario.launch(MainActivity::class.java).use {
                tap("Settings")
                tap("General")
                tap("Single ticket", checked = true)
                await("prompts off") { !prefs.getBoolean(TicketPrompts.KEY, true) }
                tap("Single ticket", checked = false)
                await("prompts on") { prefs.getBoolean(TicketPrompts.KEY, false) }
                assertFalse(prefs.getBoolean(TAB_TICKETS_KEY, true))
            }
        } finally {
            val edit = prefs.edit()
            for (key in keys) when (val value = before[key]) {
                is String -> edit.putString(key, value)
                is Boolean -> edit.putBoolean(key, value)
                is Int -> edit.putInt(key, value)
                is Long -> edit.putLong(key, value)
                null -> edit.remove(key)
            }
            edit.commit()
        }
    }
}
