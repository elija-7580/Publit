// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.ui.map

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.provider.Settings
import android.util.Log
import android.webkit.CookieManager
import android.webkit.GeolocationPermissions
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.view.ViewGroup
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.AppConfig
import io.github.elija7580.publit.data.AppSession
import io.github.elija7580.publit.data.AuthState
import io.github.elija7580.publit.data.SherlaneAuth
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

private const val TAG = "OurMapScreen"
private const val PREFS = "publit"
private const val FILTERS_KEY = "MapFilters"
private const val LOCATION_ASKED_KEY = "mapLocationAsked"

/** Where the map screen stands. */
private sealed interface MapLoad {
    data object Loading : MapLoad
    data class Ready(val url: String) : MapLoad
    data class Failed(val offline: Boolean) : MapLoad
    data object Verification : MapLoad
}

private sealed interface MapDialog {
    data class Message(val text: String) : MapDialog
    data object LocationSettings : MapDialog
}

/**
 * Our map page (`map/public.html`) in a WebView, the Android counterpart of MAUI's `MapPage`. The page loads
 * through a web ticket, so the WebView carries the `gt_app` session cookie. Each `/__gtapp/…` sentinel the page
 * navigates to is cancelled and acted on here; see [OurMapHandoffParser] for the rules and [OurMapHandoffs] for prices.
 *
 * @param onJourney the planner's chosen itinerary, as the JSON the page sent (the trip page consumes it later).
 * @param onStopStar a station or dock star: id, onestop id, name, and whether it is a dock.
 * @param onCompare a comparison request's itineraries JSON.
 * @param onReport a station's feedback handoff.
 */
@Composable
fun OurMapScreen(
    onBack: () -> Unit,
    onJourney: (String) -> Unit = {},
    onStopStar: (Int, String, String, Boolean) -> Unit = { _, _, _, _ -> },
    onCompare: (String) -> Unit = {},
    onReport: (Int) -> Unit = {},
    /** The page's query inputs (`flagged=`, `planfrom=`… `planpick=`), already encoded; empty for none. */
    extraQuery: String = "",
    /** The URL fragment for the page (`#gttrip=…` for "See on map"); empty for none. */
    fragment: String = "",
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val lifecycleOwner = LocalLifecycleOwner.current
    val prefs = remember { context.getSharedPreferences(PREFS, Context.MODE_PRIVATE) }
    val mapBase = AppConfig.mapBaseUrl
    val lang = L10n.locale.language.ifBlank { "en" }
    var load by remember { mutableStateOf<MapLoad>(MapLoad.Loading) }
    var attempt by remember { mutableStateOf(0) }
    var limiter by remember { mutableStateOf(OurMapHandoffParser.SessionRenewLimiter()) }
    var dialog by remember { mutableStateOf<MapDialog?>(null) }
    var webView by remember { mutableStateOf<WebView?>(null) }
    var locationPending by remember { mutableStateOf(false) }
    // Publit's colours on the page (in the app only), following the app's appearance setting.
    val skin = PublitMapSkin.css(io.github.elija7580.publit.ui.LocalInk.current)
    val currentSkin by androidx.compose.runtime.rememberUpdatedState(skin)
    LaunchedEffect(skin) { webView?.evaluateJavascript(PublitMapSkin.script(skin), null) }

    // A fresh ticket for each attempt. A failure is shown with Retry; no substitute page is loaded.
    LaunchedEffect(attempt) {
        load = MapLoad.Loading
        load = try {
            MapLoad.Ready(OurMapHandoffParser.entryUrl(AppSession.webTicket(), mapBase, lang, extraQuery, fragment))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.w(TAG, "web ticket failed: ${e.javaClass.simpleName}")
            MapLoad.Failed(offline = !isOnline(context))
        }
    }

    fun reloadPage() {
        webView?.reload()
    }

    fun locationAllowed(): Boolean =
        context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            context.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

    val permissionLauncher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        prefs.edit().putBoolean(LOCATION_ASKED_KEY, true).apply()
        if (granted) reloadPage()
    }

    // The locate button after a refusal: the system prompt while Android allows one, else the Settings dialog.
    fun askLocation() {
        if (locationAllowed()) {
            reloadPage()
            return
        }
        val asked = prefs.getBoolean(LOCATION_ASKED_KEY, false)
        val rationale = (context as? Activity)?.shouldShowRequestPermissionRationale(Manifest.permission.ACCESS_FINE_LOCATION) == true
        if (!asked || rationale) {
            permissionLauncher.launch(Manifest.permission.ACCESS_FINE_LOCATION)
        } else {
            dialog = MapDialog.LocationSettings
        }
    }

    // The page's data was refused for want of a session: attest again and load the page with a new cookie, at most
    // twice a minute. Past that, the verification error with Retry.
    fun renewSession() {
        if (!limiter.tryBegin(System.currentTimeMillis())) {
            load = MapLoad.Verification
            return
        }
        scope.launch {
            try {
                AppSession.invalidate()
                val url = OurMapHandoffParser.entryUrl(AppSession.webTicket(), mapBase, lang, extraQuery, fragment)
                val view = webView
                if (view != null) {
                    view.loadUrl(url)
                } else {
                    load = MapLoad.Ready(url)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w(TAG, "session renewal failed: ${e.javaClass.simpleName}")
                load = MapLoad.Verification
            }
        }
    }

    fun handle(handoff: OurMapHandoff) {
        when (handoff) {
            is OurMapHandoff.Journey -> onJourney(handoff.legsJson)
            is OurMapHandoff.Prices -> scope.launch {
                val signedIn = SherlaneAuth.state.value is AuthState.SignedIn
                val script = pricesScript(handoff.req, handoff.keys, handoff.itineraries, signedIn)
                webView?.evaluateJavascript(script, null)
            }
            is OurMapHandoff.Stop -> onStopStar(handoff.stationId, handoff.onestopId, handoff.name, handoff.isDock)
            is OurMapHandoff.Filters -> prefs.edit().putString(FILTERS_KEY, handoff.state).apply()
            is OurMapHandoff.Compare -> onCompare(handoff.itinerariesJson)
            is OurMapHandoff.OfflineBoard -> dialog = MapDialog.Message(L10n.t("No offline schedule in this app"))
            is OurMapHandoff.Report -> onReport(handoff.stationId)
            OurMapHandoff.Session -> renewSession()
            OurMapHandoff.Location -> askLocation()
            is OurMapHandoff.Refused -> {
                if (handoff.kind == "journey") {
                    dialog = MapDialog.Message(L10n.t("This route is too large to open in the app."))
                }
            }
            OurMapHandoff.Ignored -> Unit
        }
    }

    // Back to the map's previous page first, then out of the screen.
    BackHandler {
        val view = webView
        if (view != null && view.canGoBack()) view.goBack() else onBack()
    }

    // Location allowed in system settings: the map reloads once, so its "you are here" dot starts.
    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME && locationPending && locationAllowed()) {
                locationPending = false
                reloadPage()
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    Box(Modifier.fillMaxSize()) {
        when (val state = load) {
            MapLoad.Loading -> CircularProgressIndicator(Modifier.align(Alignment.Center))
            is MapLoad.Ready -> AndroidView(
                // The page's own top bar would sit under the status bar (WebView reports no safe-area inset).
                modifier = Modifier.fillMaxSize().statusBarsPadding(),
                factory = { ctx ->
                    val view = WebView(ctx)
                    // Without explicit MATCH_PARENT the WebView is measured as wrap_content, the page's
                    // `html, body { height: 100% }` resolves to 0 and the map draws into a zero-height box.
                    view.layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
                    view.settings.javaScriptEnabled = true
                    view.settings.domStorageEnabled = true
                    view.settings.setGeolocationEnabled(true)
                    // The page's "you are here" dot: the WebView asks here, and gets Android's own answer. Without
                    // this client every geolocation call is refused, and the locate button reloaded the page in a loop.
                    view.webChromeClient = object : WebChromeClient() {
                        override fun onGeolocationPermissionsShowPrompt(origin: String, callback: GeolocationPermissions.Callback) {
                            val sameOrigin = origin.trimEnd('/').equals(mapBase.trimEnd('/'), ignoreCase = true)
                            callback.invoke(origin, sameOrigin && locationAllowed(), false)
                        }
                    }
                    CookieManager.getInstance().setAcceptCookie(true)
                    CookieManager.getInstance().setAcceptThirdPartyCookies(view, true)
                    view.webViewClient = object : WebViewClient() {
                        override fun shouldOverrideUrlLoading(v: WebView, request: WebResourceRequest): Boolean =
                            when (val nav = OurMapHandoffParser.classify(request.url.toString(), mapBase)) {
                                is MapNavigation.Handoff -> {
                                    handle(nav.handoff)
                                    true
                                }
                                MapNavigation.Internal -> false
                                is MapNavigation.External -> {
                                    openExternal(ctx, nav.url)
                                    true
                                }
                                MapNavigation.Block -> true
                            }

                        override fun onPageFinished(v: WebView, url: String) {
                            if (OurMapHandoffParser.classify(url, mapBase) == MapNavigation.Internal) {
                                v.evaluateJavascript(PublitMapSkin.script(currentSkin), null)
                            }
                        }

                        override fun onReceivedError(v: WebView, request: WebResourceRequest, error: WebResourceError) {
                            if (request.isForMainFrame) load = MapLoad.Failed(offline = !isOnline(ctx))
                        }
                    }
                    webView = view
                    view.loadUrl(state.url)
                    view
                },
                onRelease = { view ->
                    view.stopLoading()
                    view.destroy()
                    if (webView === view) webView = null
                },
            )
            is MapLoad.Failed -> MapMessage(
                text = if (state.offline) L10n.t("You're offline. The map needs a connection.") else L10n.t("Couldn't open the map."),
                onRetry = { attempt += 1 },
            )
            MapLoad.Verification -> MapMessage(
                text = L10n.t("Couldn't verify this app."),
                onRetry = {
                    limiter = OurMapHandoffParser.SessionRenewLimiter()
                    attempt += 1
                },
            )
        }
    }

    when (val d = dialog) {
        is MapDialog.Message -> AlertDialog(
            onDismissRequest = { dialog = null },
            text = { Text(d.text) },
            confirmButton = { TextButton(onClick = { dialog = null }) { Text(L10n.t("OK")) } },
        )
        MapDialog.LocationSettings -> AlertDialog(
            onDismissRequest = { dialog = null },
            title = { Text(L10n.t("Location is off")) },
            text = { Text(L10n.t("Turn on location for Publit in Settings to see where you are on the map.")) },
            confirmButton = {
                TextButton(onClick = {
                    dialog = null
                    locationPending = true
                    openAppSettings(context)
                }) { Text(L10n.t("Open Settings")) }
            },
            dismissButton = { TextButton(onClick = { dialog = null }) { Text(L10n.t("Not now")) } },
        )
        null -> Unit
    }
}

@Composable
private fun androidx.compose.foundation.layout.BoxScope.MapMessage(text: String, onRetry: () -> Unit) {
    Column(
        modifier = Modifier.align(Alignment.Center).padding(24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(text, textAlign = TextAlign.Center)
        Button(onClick = onRetry) { Text(L10n.t("Try again")) }
    }
}

private fun isOnline(context: Context): Boolean {
    val manager = context.getSystemService(ConnectivityManager::class.java) ?: return true
    val capabilities = manager.getNetworkCapabilities(manager.activeNetwork) ?: return false
    return capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
}

private fun openExternal(context: Context, url: String) {
    try {
        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
    } catch (e: Exception) {
        Log.w(TAG, "no app opens this link")
    }
}

private fun openAppSettings(context: Context) {
    try {
        context.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null)))
    } catch (e: Exception) {
        Log.w(TAG, "no settings screen")
    }
}
