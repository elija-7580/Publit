// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.profile

import android.app.Activity
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material3.RadioButton
import androidx.compose.material3.RadioButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.PublitApplication
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.ui.InkCard
import io.github.elija7580.publit.ui.LocalInk

/** The label of an appearance choice, as the Appearance row and its page show it. */
fun appearanceLabel(choice: AppearanceChoice): String = when (choice) {
    AppearanceChoice.SYSTEM -> L10n.t("Same as phone")
    AppearanceChoice.LIGHT -> L10n.t("Light")
    AppearanceChoice.DARK -> L10n.t("Dark")
}

/** One row of a choice list: the title, and a radio that shows the chosen one. */
@Composable
private fun ChoiceRow(title: String, selected: Boolean, onClick: () -> Unit) {
    val ink = LocalInk.current
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 8.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically) {
        RadioButton(selected = selected, onClick = null,
            colors = RadioButtonDefaults.colors(selectedColor = ink.ink), modifier = Modifier.padding(8.dp))
        Text(title, fontSize = 16.sp, color = ink.ink)
    }
}

/**
 * Language: "Same as phone" or one of the app's 15 languages, each in its own name. Stored on the device; the strings are
 * installed again and the screen recreated at once.
 */
@Composable
fun LanguageScreen(onBack: () -> Unit) {
    val context = LocalContext.current
    val current = AppPreferences.language
    fun choose(tag: String?) {
        if (tag == current) return
        AppPreferences.setLanguage(context, tag)
        (context.applicationContext as? PublitApplication)?.reloadStrings()
        (context as? Activity)?.recreate()
    }
    Column(Modifier.fillMaxSize().statusBarsPadding(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        ProfileTopBar(L10n.t("Language"), onBack)
        InkCard {
            Column(Modifier.padding(vertical = 4.dp)) {
                ChoiceRow(L10n.t("Same as phone"), selected = current == null) { choose(null) }
                AppLanguages.all.forEach { lang ->
                    ChoiceRow(lang.name, selected = current == lang.tag) { choose(lang.tag) }
                }
            }
        }
    }
}

/** Appearance: Same as phone, Light or Dark. Stored on the device and applied at once. */
@Composable
fun AppearanceScreen(onBack: () -> Unit) {
    val context = LocalContext.current
    val current = AppPreferences.appearance
    Column(Modifier.fillMaxSize().statusBarsPadding(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        ProfileTopBar(L10n.t("Appearance"), onBack)
        InkCard {
            Column(Modifier.padding(vertical = 4.dp)) {
                AppearanceChoice.entries.forEach { choice ->
                    ChoiceRow(appearanceLabel(choice), selected = current == choice) { AppPreferences.setAppearance(context, choice) }
                }
            }
        }
    }
}
