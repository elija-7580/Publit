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
    /** The phone's own language, read before any language of Publit's is set (for "Same as phone"). */
    private val phoneLocale: Locale = Locale.getDefault()

    /** The app's data client, backed by TransitGraph (see [TransitousClient]). */
    lateinit var client: TransitousClient
    lateinit var location: LocationRepository
    lateinit var crashLog: CrashLog
    val passes by lazy { io.github.elija7580.publit.tickets.PassStore(filesDir) }
    val trips by lazy { io.github.elija7580.publit.data.TripStore(filesDir) }
    val favorites by lazy { io.github.elija7580.publit.data.FavoritesStore(getSharedPreferences("publit", MODE_PRIVATE)) }

    override fun onCreate() {
        super.onCreate()
        crashLog = CrashLog(this).also { it.install() }
        runCatching { version()?.let { BuildConfigInfo.version = it } }
        // The language and appearance the rider chose (Profile), before any text is shown.
        io.github.elija7580.publit.ui.profile.AppPreferences.init(this)
        runCatching { reloadStrings() }
        io.github.elija7580.publit.data.SmartRouting.prefs = getSharedPreferences("publit", MODE_PRIVATE)
        io.github.elija7580.publit.data.ExitAdviceCorrections.prefs = getSharedPreferences("publit", MODE_PRIVATE)
        io.github.elija7580.publit.data.TripLearning.file = java.io.File(filesDir, "trip-learning.json")
        // Exit numbers found before stay on disk (no outside server is asked for them any more).
        io.github.elija7580.publit.data.StationExits.cacheFile = java.io.File(cacheDir, "station-exits-v1.json")
        runCatching { io.github.elija7580.publit.notify.TripNotifications.channels(this) }
        Fmt.timePattern = if (DateFormat.is24HourFormat(this)) "HH:mm" else "h:mm a"
        client = TransitousClient(cacheDir = cacheDir)
        location = LocationRepository(this)
        io.github.elija7580.publit.tickets.TicketVision.install(this)
        Thread { runCatching { client.pruneDisk() } }.start()
        // The app session (Play Integrity, P3) and the Sherlane account (P6): both keep their tokens sealed in the Keystore.
        io.github.elija7580.publit.data.AppSession.init(this)
        io.github.elija7580.publit.data.SherlaneAuth.init(this)
        // Publit-core removed (Sherlane merge): the Publit account sync that stood here went with AccountStore.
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

    private fun version(): String? = packageManager.getPackageInfo(packageName, 0).versionName

    /**
     * Installs the strings of the chosen language (Profile → Language), or of the phone's language for "Same as phone".
     * Called at start and again when the language changes; the caller recreates the screen after it.
     */
    fun reloadStrings() {
        val locale = io.github.elija7580.publit.ui.profile.AppLanguages.localeFor(io.github.elija7580.publit.ui.profile.AppPreferences.language)
            ?: phoneLocale
        Locale.setDefault(locale)
        loadStrings(locale)
    }

    /** Translations: assets/strings/<lang>.json from the iOS string catalog (tools/strings.py). */
    private fun loadStrings(locale: Locale) {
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
