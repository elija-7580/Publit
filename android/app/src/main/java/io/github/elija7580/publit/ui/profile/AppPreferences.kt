// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.profile

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.util.Locale

/** Appearance: follow the phone, or always light or dark. Stored on the device under its raw value. */
enum class AppearanceChoice(val raw: String) {
    SYSTEM("system"),
    LIGHT("light"),
    DARK("dark");

    /** Dark colours show: the choice, else the phone's own setting. */
    fun isDark(systemDark: Boolean): Boolean = when (this) {
        SYSTEM -> systemDark
        LIGHT -> false
        DARK -> true
    }

    companion object {
        /** The stored value, or the phone's setting when nothing (or an unknown value) is stored. */
        fun fromRaw(raw: String?): AppearanceChoice = entries.firstOrNull { it.raw == raw } ?: SYSTEM
    }
}

/** One language Publit has: its tag as the string catalogue names it, and its name in that language. */
data class AppLanguage(val tag: String, val name: String)

object AppLanguages {
    /** The 15 app languages, in the order the list shows them. */
    val all: List<AppLanguage> = listOf(
        AppLanguage("en", "English"),
        AppLanguage("de", "Deutsch"),
        AppLanguage("fr", "Français"),
        AppLanguage("it", "Italiano"),
        AppLanguage("es", "Español"),
        AppLanguage("pt-PT", "Português"),
        AppLanguage("nl", "Nederlands"),
        AppLanguage("pl", "Polski"),
        AppLanguage("uk", "Українська"),
        AppLanguage("ro", "Română"),
        AppLanguage("cs", "Čeština"),
        AppLanguage("sv", "Svenska"),
        AppLanguage("el", "Ελληνικά"),
        AppLanguage("hu", "Magyar"),
        AppLanguage("tr", "Türkçe"),
    )

    /** The stored tag when Publit has that language, else null ("Same as phone"). */
    fun tagOrNull(raw: String?): String? = raw?.takeIf { r -> all.any { it.tag == r } }

    /** The locale of a stored tag, or null for "Same as phone". */
    fun localeFor(tag: String?): Locale? = tagOrNull(tag)?.let { Locale.forLanguageTag(it) }
}

/**
 * The appearance and language the rider chose, kept on the device in the app's own preferences. [appearance] is observed
 * by [io.github.elija7580.publit.ui.PublitTheme], so a change applies at once.
 */
object AppPreferences {
    private const val PREFS = "publit"
    private const val KEY_APPEARANCE = "appearance"
    private const val KEY_LANGUAGE = "appLanguage"

    var appearance: AppearanceChoice by mutableStateOf(AppearanceChoice.SYSTEM)
        private set

    /** The chosen language tag, or null for the phone's language. */
    var language: String? by mutableStateOf<String?>(null)
        private set

    /** Once, at launch (PublitApplication), before the strings are installed. */
    fun init(context: Context) {
        val p = prefs(context)
        appearance = AppearanceChoice.fromRaw(p.getString(KEY_APPEARANCE, null))
        language = AppLanguages.tagOrNull(p.getString(KEY_LANGUAGE, null))
    }

    fun setAppearance(context: Context, choice: AppearanceChoice) {
        prefs(context).edit().putString(KEY_APPEARANCE, choice.raw).apply()
        appearance = choice
    }

    /** Null means "Same as phone". The caller installs the strings again and recreates the screen. */
    fun setLanguage(context: Context, tag: String?) {
        val chosen = AppLanguages.tagOrNull(tag)
        val edit = prefs(context).edit()
        if (chosen == null) edit.remove(KEY_LANGUAGE) else edit.putString(KEY_LANGUAGE, chosen)
        edit.apply()
        language = chosen
    }

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}
