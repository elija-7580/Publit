package io.github.elija7580.publit

import android.app.Application
import android.text.format.DateFormat
import android.icu.text.PluralRules
import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.TransitousClient
import io.github.elija7580.publit.location.LocationRepository
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.util.Locale
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch

class PublitApplication : Application() {
    lateinit var client: TransitousClient
    lateinit var location: LocationRepository
    lateinit var crashLog: CrashLog
    val passes by lazy { io.github.elija7580.publit.tickets.PassStore(filesDir) }
    val trips by lazy { io.github.elija7580.publit.data.TripStore(filesDir) }
    val favorites by lazy { io.github.elija7580.publit.data.FavoritesStore(getSharedPreferences("publit", MODE_PRIVATE)) }
    /** Usual routes, kept on this phone (and copied to the optional account when signed in). */
    val usualRoutes by lazy { io.github.elija7580.publit.sherlane.UsualRouteStore(filesDir) }

    override fun onCreate() {
        super.onCreate()
        crashLog = CrashLog(this).also { it.install() }
        runCatching { version()?.let { BuildConfigInfo.version = it } }
        runCatching { loadStrings() }
        if (BuildConfig.DEMO_API.isNotEmpty()) demoDefaults()
        io.github.elija7580.publit.data.SmartRouting.prefs = getSharedPreferences("publit", MODE_PRIVATE)
        io.github.elija7580.publit.data.ExitAdviceCorrections.prefs = getSharedPreferences("publit", MODE_PRIVATE)
        io.github.elija7580.publit.data.TripLearning.file = java.io.File(filesDir, "trip-learning.json")
        runCatching { io.github.elija7580.publit.notify.TripNotifications.channels(this) }
        Fmt.timePattern = if (DateFormat.is24HourFormat(this)) "HH:mm" else "h:mm a"
        // The map's API (TransitGraph) for every build, the screenshot build included.
        // Offline maps: whether the phone is really offline, and the country packs on it (their boards answer only then).
        runCatching { io.github.elija7580.publit.data.NetworkState.start(this) }
        runCatching { io.github.elija7580.publit.data.OfflineMaps.init(this) }
        client = TransitousClient(cacheDir = cacheDir, offline = io.github.elija7580.publit.data.OfflineTimetable)
        location = LocationRepository(this)
        io.github.elija7580.publit.tickets.TicketVision.install(this)
        // The optional Sherlane account: restores a signed-in account from its sealed tokens, then keeps the phone's usual
        // routes, saved stops and trips copied with it while signed in (signed out, nothing is sent).
        io.github.elija7580.publit.data.SherlaneAuth.init(this)
        io.github.elija7580.publit.sherlane.AccountSync.start(this, usualRoutes, favorites, trips, passes)
        // The usual routes' checks (leave time less the lead, 20:00 the evening before), armed from this phone's copy.
        runCatching { io.github.elija7580.publit.sherlane.UsualRouteAlarms.syncAll(this, usualRoutes.routes.value) }
        Thread { runCatching { client.pruneDisk() } }.start()
        // Long-press on the app icon: Home, Work and saved places (iOS Siri "Route home").
        kotlinx.coroutines.MainScope().launch {
            favorites.state.map { it.items }.distinctUntilChanged().collect {
                io.github.elija7580.publit.widget.LauncherShortcuts.update(this@PublitApplication, it)
            }
        }
        // The shortcuts widget follows Home, Work and saved places (iOS Publit#6).
        kotlinx.coroutines.MainScope().launch {
            favorites.state.map { it.items }.distinctUntilChanged().drop(1).collect {
                runCatching { io.github.elija7580.publit.widget.ShortcutsWidget.refreshAll(this@PublitApplication) }
            }
        }
    }

    /** Screenshot builds only (android/screenshots): skip onboarding and the "What's new" note. */
    private fun demoDefaults() {
        val p = getSharedPreferences("publit", MODE_PRIVATE)
        // Demo data has no onboarding and no "What's new" note or story in front of the views (publit://whatsnew opens it).
        if (!p.contains("onboardingDone")) p.edit().putBoolean("onboardingDone", true)
            .putInt(io.github.elija7580.publit.data.ReleaseNotes.SEEN_BUILD_KEY, Int.MAX_VALUE)
            .putLong(io.github.elija7580.publit.data.ReleaseNotes.SEEN_VERSION_KEY, Long.MAX_VALUE).apply()
    }

    private fun version(): String? = packageManager.getPackageInfo(packageName, 0).versionName

    /** Translations: assets/strings/<lang>.json from the iOS string catalog (tools/strings.py). */
    private fun loadStrings() {
        val locale = Locale.getDefault()
        val available = assets.list("strings")?.map { it.removeSuffix(".json") }?.toSet().orEmpty()
        val candidates = listOf(locale.toLanguageTag(), locale.language + "-" + locale.country, locale.language)
        val lang = candidates.firstOrNull { it in available } ?: return
        val text = assets.open("strings/$lang.json").bufferedReader(Charsets.UTF_8).use { it.readText() }
        val root = Json.parseToJsonElement(text) as JsonObject
        val table = HashMap<String, Any>(root.size)
        for ((k, v) in root) {
            table[k] = if (v is JsonPrimitive) v.content
            else (v as JsonObject).mapValues { (it.value as JsonPrimitive).content }
        }
        val rules = PluralRules.forLocale(locale)
        L10n.install(table, locale) { rules.select(it.toDouble()) }
    }
}
