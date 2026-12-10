// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Build
import android.util.Log
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.SystemUpdate
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import io.github.elija7580.publit.BuildConfig
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.AppUpdateRules
import io.github.elija7580.publit.data.AppUpdateVerdict
import io.github.elija7580.publit.data.AppVersionInfo
import io.github.elija7580.publit.data.AppVersionService
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.withTimeoutOrNull

private const val TAG = "AppUpdate"
private const val LAST_CHECK_KEY = "appUpdate.lastCheck"
private const val LAST_REQUIRED_KEY = "appUpdate.lastWasRequired"
private const val OFFERED_BUILD_KEY = "appUpdate.offeredBuild"
/** A slow answer must not hold the other launch prompts back for long. */
private const val CHECK_TIMEOUT_MS = 10_000L

/** Whether the update check at launch has settled; the crash question and "What's new" wait for it. */
private sealed interface UpdatePhase {
    data object Checking : UpdatePhase
    data object Settled : UpdatePhase
    data class Required(val info: AppVersionInfo) : UpdatePhase
    data class Offer(val info: AppVersionInfo) : UpdatePhase
}

/**
 * The update check at launch (`GET app/version`, [AppUpdateRules], iOS `AppUpdatePrompt`), once per process once the
 * first screen is settled ([ready]): at most once a day, or at every launch while the last answer said this build is no
 * longer supported. A build below the minimum gets the blocking "Update needed" screen, a build below the newest one a gentle
 * note once per version. A failed check shows nothing and blocks nothing. [onSettled] is called once nothing of it is on
 * screen or still to come, so the other launch prompts never show at the same time.
 */
@Composable
fun AppUpdatePrompt(prefs: SharedPreferences, ready: Boolean, onSettled: () -> Unit) {
    val context = LocalContext.current
    var phase by remember { mutableStateOf<UpdatePhase>(UpdatePhase.Checking) }
    LaunchedEffect(ready) {
        if (!ready || phase != UpdatePhase.Checking) return@LaunchedEffect
        phase = check(context, prefs)
        if (phase == UpdatePhase.Settled) onSettled()
    }
    when (val p = phase) {
        is UpdatePhase.Required -> UpdateNeededScreen(p.info) { openStore(context, p.info) }
        is UpdatePhase.Offer -> {
            fun close() { phase = UpdatePhase.Settled; onSettled() }
            AlertDialog(
                onDismissRequest = ::close,
                title = { Text(L10n.t("Update available")) },
                text = { Text(offerText(p.info)) },
                confirmButton = { TextButton({ close(); openStore(context, p.info) }) { Text(L10n.t("Update")) } },
                dismissButton = { TextButton(::close) { Text(L10n.t("Not now")) } },
            )
        }
        else -> Unit
    }
}

private suspend fun check(context: Context, prefs: SharedPreferences): UpdatePhase {
    // The screenshot build shows demo data only and is never published.
    if (BuildConfig.BUILD_TYPE == "screenshots") return UpdatePhase.Settled
    val last = prefs.getLong(LAST_CHECK_KEY, -1L).takeIf { it >= 0 }
    if (!AppUpdateRules.isDue(last, System.currentTimeMillis(), prefs.getBoolean(LAST_REQUIRED_KEY, false))) return UpdatePhase.Settled
    val channel = AppUpdateRules.channel(installerOf(context), BuildConfig.DEBUG)
    val info = try {
        withTimeoutOrNull(CHECK_TIMEOUT_MS) { AppVersionService.fetch(channel) }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        // Shown nowhere, never blocking: the next launch asks again.
        Log.w(TAG, "app version not checked: ${e.javaClass.simpleName}")
        null
    }
    val offered = prefs.getInt(OFFERED_BUILD_KEY, 0).takeIf { it > 0 }
    val verdict = AppUpdateRules.verdict(BuildConfig.VERSION_CODE, info, offered)
    if (info != null) {
        prefs.edit().putLong(LAST_CHECK_KEY, System.currentTimeMillis())
            .putBoolean(LAST_REQUIRED_KEY, verdict == AppUpdateVerdict.Required).apply()
    }
    return when {
        info == null -> UpdatePhase.Settled
        verdict == AppUpdateVerdict.Required -> UpdatePhase.Required(info)
        verdict is AppUpdateVerdict.Offer -> {
            // Once per version: the note is not offered again for this build, whatever the rider does with it.
            prefs.edit().putInt(OFFERED_BUILD_KEY, verdict.build).apply()
            UpdatePhase.Offer(info)
        }
        else -> UpdatePhase.Settled
    }
}

/** Who installed this app, or null when Android does not say. */
@Suppress("DEPRECATION")
private fun installerOf(context: Context): String? = runCatching {
    val pm = context.packageManager
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) pm.getInstallSourceInfo(context.packageName).installingPackageName
    else pm.getInstallerPackageName(context.packageName)
}.getOrNull()

private fun openStore(context: Context, info: AppVersionInfo) {
    val url = AppUpdateRules.storeUrl(info, context.packageName.removeSuffix(".debug"))
    runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
        .onFailure { Log.w(TAG, "store not opened: ${it.javaClass.simpleName}") }
}

private fun language(): String = L10n.locale.toLanguageTag().ifEmpty { "en" }

private fun offerText(info: AppVersionInfo): String {
    val line = info.latestVersion?.takeIf { it.isNotBlank() }?.let { L10n.f("Publit %@ is ready to install.", it) }
        ?: L10n.t("A new version of Publit is ready to install.")
    return info.message(language())?.let { line + "\n\n" + it } ?: line
}

/**
 * "Update needed": this build is below the server's minimum. It covers the app until Publit is updated (or the minimum is
 * lowered: the next launch asks again); Back does not leave it, and the only way on is the store.
 */
@Composable
private fun UpdateNeededScreen(info: AppVersionInfo, onUpdate: () -> Unit) {
    val ink = LocalInk.current
    BackHandler {}
    Surface(Modifier.fillMaxSize(), color = ink.ground) {
        Box(Modifier.fillMaxSize().statusBarsPadding().padding(16.dp), contentAlignment = Alignment.Center) {
            val line = L10n.t("This version of Publit no longer works with our servers. Please update it to go on.")
            EmptyState(L10n.t("Update needed"), Icons.Filled.SystemUpdate,
                message = info.message(language())?.let { line + "\n\n" + it } ?: line) {
                InkButton(L10n.t("Update"), onClick = onUpdate)
            }
        }
    }
}
