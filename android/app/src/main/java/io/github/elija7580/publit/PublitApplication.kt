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
    /** Smart Commute (#444): commutes per saved connection, on this device only. */
    val commutes by lazy { io.github.elija7580.publit.data.CommuteStore(getSharedPreferences("publit", MODE_PRIVATE)) }

    /** Hidden or short of memory: decoded logos go (Google Play's bitmap limit for hidden apps, from Feb 2027). */
    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (level >= TRIM_MEMORY_UI_HIDDEN) io.github.elija7580.publit.ui.LogoCache.clear()
    }

    override fun onCreate() {
        super.onCreate()
        crashLog = CrashLog(this).also { it.install() }
        runCatching { version()?.let { BuildConfigInfo.version = it } }
        runCatching { loadStrings() }
        if (BuildConfig.DEMO_API.isNotEmpty()) demoDefaults()
        io.github.elija7580.publit.live.LiveOverlay.enabled = getSharedPreferences("publit", MODE_PRIVATE).getBoolean("extraLiveSources", true)
        io.github.elija7580.publit.data.SmartRouting.prefs = getSharedPreferences("publit", MODE_PRIVATE)
        io.github.elija7580.publit.data.ExitAdviceCorrections.prefs = getSharedPreferences("publit", MODE_PRIVATE)
        io.github.elija7580.publit.data.DelayHistoryStore.init(this)
        io.github.elija7580.publit.data.CrowdingStore.init(this)
        io.github.elija7580.publit.data.TripLearning.file = java.io.File(filesDir, "trip-learning.json")
        // Exit numbers found once stay on disk: there at once, underground without signal, with Overpass busy.
        // v2: with exit names and doors without a sign (v1 kept numbered ones only).
        java.io.File(cacheDir, "station-exits-v1.json").delete()
        io.github.elija7580.publit.data.StationExits.cacheFile = java.io.File(cacheDir, "station-exits-v2.json")
        // v2: with the ends of the platforms (v1 had their middle only).
        java.io.File(cacheDir, "station-platforms-v1.json").delete()
        io.github.elija7580.publit.data.StationPlatforms.cacheFile = java.io.File(cacheDir, "station-platforms-v2.json")
        io.github.elija7580.publit.data.StationExits.prefs = getSharedPreferences("publit", MODE_PRIVATE)
        runCatching { io.github.elija7580.publit.notify.TripNotifications.channels(this) }
        Fmt.timePattern = if (DateFormat.is24HourFormat(this)) "HH:mm" else "h:mm a"
        client = if (BuildConfig.DEMO_API.isNotEmpty()) TransitousClient(base = BuildConfig.DEMO_API, cacheDir = null)
            else TransitousClient(cacheDir = cacheDir, offline = io.github.elija7580.publit.offline.OfflineAreaStore.init(this))
        location = LocationRepository(this)
        io.github.elija7580.publit.tickets.TicketVision.install(this)
        Thread { runCatching { io.github.elija7580.publit.data.CoverageAtlas.load(this); io.github.elija7580.publit.data.CoverageAtlas.refreshIfNeeded(this) } }.start()
        Thread { runCatching { client.pruneDisk() } }.start()
        // Notices from Publit to everyone: the cached file now, a fresh one at most every three hours.
        io.github.elija7580.publit.data.PublitNoticeStore.init(this)
        Thread { runCatching { io.github.elija7580.publit.data.PublitNoticeStore.refreshIfNeeded() } }.start()
        // A departure followed on the lock screen has its own lifecycle, independent of the live bar.
        kotlinx.coroutines.MainScope().launch {
            io.github.elija7580.publit.notify.DepartureNotifications.observe(this@PublitApplication)
        }
        // The Publit account (optional); saved places, connections and trips go to it only when the person switched it on.
        io.github.elija7580.publit.data.AccountStore.init(this, favorites, trips)
        // Back in the app: what other phones saved meanwhile (only with sync on, at most once a minute).
        androidx.lifecycle.ProcessLifecycleOwner.get().lifecycle.addObserver(object : androidx.lifecycle.DefaultLifecycleObserver {
            override fun onStart(owner: androidx.lifecycle.LifecycleOwner) {
                io.github.elija7580.publit.data.AccountStore.syncIfDue()
                // Newer editions of downloaded timetables (only on Wi-Fi, only when theirs is two weeks old).
                if (BuildConfig.DEMO_API.isEmpty()) io.github.elija7580.publit.offline.OfflineAreaStore.updateIfDue()
                Thread { runCatching { io.github.elija7580.publit.data.PublitNoticeStore.refreshIfNeeded() } }.start()
            }
        })
        kotlinx.coroutines.MainScope().launch {
            kotlinx.coroutines.flow.combine(favorites.state.map { it.items to it.connections }.distinctUntilChanged(),
                trips.state.map { it.trips }.distinctUntilChanged()) { a, b -> a to b }
                .drop(1).collect { io.github.elija7580.publit.data.AccountStore.syncSoon() }
        }
        // Delay messages for saved trips (#509): the next look, and old messages gone with their trip.
        kotlinx.coroutines.MainScope().launch { io.github.elija7580.publit.notify.DelayAlerts.observe(this@PublitApplication) }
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

    /** Screenshot builds only (android/screenshots): skip onboarding, no extra live sources besides the demo server. */
    private fun demoDefaults() {
        val p = getSharedPreferences("publit", MODE_PRIVATE)
        // Demo data has no onboarding and no "What's new" note or story in front of the views (publit://whatsnew opens it).
        if (!p.contains("onboardingDone")) p.edit().putBoolean("onboardingDone", true).putBoolean("extraLiveSources", false)
            .putInt(io.github.elija7580.publit.data.ReleaseNotes.SEEN_BUILD_KEY, Int.MAX_VALUE)
            .putLong(io.github.elija7580.publit.data.ReleaseNotes.SEEN_VERSION_KEY, Long.MAX_VALUE).apply()
    }

    private fun version(): String? = packageManager.getPackageInfo(packageName, 0).versionName

    /** Translations: assets/strings/<lang>.json from the iOS string catalog (tools/strings.py). */
    private fun loadStrings() {
        val locale = Locale.getDefault()
        val available = assets.list("strings")?.map { it.removeSuffix(".json") }?.toSet().orEmpty()
        val candidates = L10n.languageTags(locale)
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
