// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.offline

import android.content.Context
import android.net.ConnectivityManager
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import io.github.elija7580.publit.BuildConfigInfo
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.text.Collator
import java.time.Instant
import java.util.zip.DataFormatException
import java.util.zip.Inflater

/**
 * Settings → Offline timetables, as `OfflineAreaStore.swift`: which countries there are, getting, updating and
 * deleting them. The files are built every week by `.github/workflows/offline-timetables.yml`; the timetables
 * themselves are in [OfflineLibrary]. Compose state: read and changed on the main thread.
 */
object OfflineAreaStore {
    const val CATALOG_URL = "https://github.com/elija-7580/Publit/releases/download/offline-timetables/catalog.json"

    @Serializable
    private class Catalog(val areas: List<OfflineArea>)

    var areas by mutableStateOf<List<OfflineArea>>(emptyList()); private set
    var installed by mutableStateOf<List<OfflineArea>>(emptyList()); private set
    /** Share of a running download, by area. */
    var progress by mutableStateOf<Map<String, Float>>(emptyMap()); private set
    /** What went wrong, by area; "" is the list itself. */
    var failures by mutableStateOf<Map<String, String>>(emptyMap()); private set
    var isLoadingList by mutableStateOf(false); private set

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val jobs = HashMap<String, Job>()
    private lateinit var library: OfflineLibrary
    private lateinit var catalogFile: File
    private var connectivity: ConnectivityManager? = null
    private var listedAt = 0L

    /** The folder is left out of the phone's backup: timetables can be downloaded again any time. */
    fun init(context: Context): OfflineLibrary {
        library = OfflineLibrary(File(context.noBackupFilesDir, "offline-timetables"))
        catalogFile = File(library.directory, "catalog")
        connectivity = context.getSystemService(ConnectivityManager::class.java)
        OfflineSuggestions.init(context)
        scope.launch {
            val (own, known) = withContext(Dispatchers.IO) {
                // Left over from a download the system ended.
                library.directory.listFiles().orEmpty().filter { it.extension == "part" }.forEach { it.delete() }
                library.installed to runCatching { read(catalogFile.readText()) }.getOrDefault(emptyList())
            }
            installed = own
            if (areas.isEmpty()) areas = known
        }
        return library
    }

    /** Files of a later format are for a later app. */
    private fun read(text: String) =
        OfflineLibrary.json.decodeFromString(Catalog.serializer(), text).areas.filter { it.isUsable }

    /** Countries not on this phone, by name; first those with departures around `here`, the one with the most on top. */
    fun available(here: LatLon?): List<OfflineArea> {
        val own = installed.map { it.id }.toSet()
        val byName = Collator.getInstance(L10n.locale)
        val around = if (here == null) emptyMap() else OfflineSuggestions.all.associate { it.id to it.departures(here) }
        return areas.filter { it.id !in own }
            .sortedWith(compareByDescending<OfflineArea> { a -> around[a.id] ?: 0 }.then { a, b -> byName.compare(a.title(), b.title()) })
    }

    /** The newer edition of a downloaded area, if there is one. */
    fun update(area: OfflineArea): OfflineArea? = areas.firstOrNull { it.id == area.id && it.built > area.built }

    /** The list of countries; asked again after an hour. */
    suspend fun loadList() {
        if (isLoadingList || System.currentTimeMillis() - listedAt < 3_600_000) return
        isLoadingList = true
        try {
            areas = withContext(Dispatchers.IO) {
                val text = connect(CATALOG_URL) { it.bufferedReader().readText() }
                read(text).also {
                    runCatching { library.directory.mkdirs(); catalogFile.writeText(text) }
                }
            }
            listedAt = System.currentTimeMillis()
            failures = failures - ""
        } catch (e: CancellationException) { throw e } catch (e: Exception) {
            failures = failures + ("" to message(e))
        } finally { isLoadingList = false }
    }

    fun isLoading(area: OfflineArea) = area.id in progress

    fun download(area: OfflineArea, quietly: Boolean = false) {
        if (jobs[area.id]?.isActive == true) return
        failures = failures - area.id
        progress = progress + (area.id to 0f)
        jobs[area.id] = scope.launch {
            try {
                withContext(Dispatchers.IO) { fetch(area) }
            } catch (e: CancellationException) { throw e } catch (e: Exception) {
                // An update nobody asked for stays quiet; the timetable there goes on working.
                if (!quietly) failures = failures + (area.id to message(e))
            } finally {
                progress = progress - area.id
                installed = library.installed
            }
        }
    }

    /** A country offered by the card on Plan: the list with its file is only asked for now. */
    fun downloadSuggested(id: String) {
        failures = failures - id
        scope.launch {
            loadList()
            val area = areas.firstOrNull { it.id == id }
            if (area != null) download(area) else failures = failures + (id to (failures[""] ?: message(OfflinePack.Damaged())))
        }
    }

    fun cancel(area: OfflineArea) { jobs.remove(area.id)?.cancel(); progress = progress - area.id }

    fun remove(area: OfflineArea) {
        cancel(area)
        library.remove(area.id)
        installed = library.installed
    }

    /** New editions of the downloaded areas, on Wi-Fi: every week, as some operators (the Barcelona metro) publish their timetable only a week or two ahead. */
    fun updateIfDue(now: Instant = Instant.now()) {
        scope.launch {
            val due = withContext(Dispatchers.IO) { library.installed }.filter { area ->
                runCatching { Instant.parse(area.built).plusSeconds(6 * 24 * 3600L) < now }.getOrDefault(true)
            }
            if (due.isEmpty() || connectivity?.activeNetwork == null || connectivity?.isActiveNetworkMetered != false) return@launch
            loadList()
            due.mapNotNull(::update).forEach { download(it, quietly = true) }
        }
    }

    private suspend fun fetch(area: OfflineArea) {
        library.directory.mkdirs()
        val file = OfflineDownload.partFile(library.directory, area.id)
        try {
            val context = currentCoroutineContext()
            var shown = 0f
            connect(URL(URL(CATALOG_URL), area.file).toString()) { stream ->
                OfflineDownload.unpack(stream, file, area.unpacked, area.sha256) { received ->
                    context.ensureActive()
                    val share = minOf(0.99f, received.toFloat() / maxOf(1L, area.bytes))
                    if (share - shown >= 0.01f) {
                        shown = share
                        scope.launch { if (area.id in progress) progress = progress + (area.id to share) }
                    }
                }
            }
            // Cancelled or deleted meanwhile: it must not come back.
            library.install(area, file) { context.isActive }
        } finally { file.delete() }
    }

    private fun <T> connect(url: String, read: (InputStream) -> T): T {
        val c = URL(url).openConnection() as HttpURLConnection
        c.connectTimeout = 15_000
        c.readTimeout = 30_000
        c.useCaches = false
        c.setRequestProperty("User-Agent", BuildConfigInfo.userAgent)
        try {
            if (c.responseCode != 200) throw OfflineDownload.HttpError(c.responseCode)
            return c.inputStream.use(read)
        } finally { c.disconnect() }
    }

    private fun message(e: Exception): String = when (e) {
        is OfflineDownload.HttpError -> L10n.f("The download failed (HTTP %lld).", e.status)
        else -> L10n.t("The download was incomplete. Try again.")
    }
}

/** Unpacks a download (raw DEFLATE) while it arrives, piece by piece into a file, and checks it (`OfflineUnpacker` on iOS). */
object OfflineDownload {
    class HttpError(val status: Int) : IOException("HTTP $status")

    /**
     * Where a download is unpacked to, under its own name: a cancelled download may still be tidying up when the next
     * one starts. The prefix is longer than the id, as `createTempFile` refuses prefixes under three characters and
     * country ids have two (#487: no country could be downloaded).
     */
    fun partFile(directory: File, id: String): File = File.createTempFile("$id-download-", ".part", directory)

    fun unpack(packed: InputStream, into: File, size: Long, sha256: String, onReceived: (Long) -> Unit = {}) {
        val inflater = Inflater(true)
        val hash = MessageDigest.getInstance("SHA-256")
        val input = ByteArray(1 shl 16)
        val output = ByteArray(1 shl 18)
        var received = 0L
        var written = 0L
        try {
            into.outputStream().use { out ->
                while (!inflater.finished()) {
                    val n = inflater.inflate(output)
                    if (n > 0) {
                        written += n
                        // More than announced is not the file from the list.
                        if (written > size) throw OfflinePack.Damaged()
                        hash.update(output, 0, n)
                        out.write(output, 0, n)
                    } else if (inflater.needsInput()) {
                        val more = packed.read(input)
                        if (more < 0) throw OfflinePack.Damaged()
                        received += more
                        onReceived(received)
                        inflater.setInput(input, 0, more)
                    } else if (!inflater.finished()) throw OfflinePack.Damaged()
                }
            }
            if (written != size || hash.digest().joinToString("") { "%02x".format(it) } != sha256) throw OfflinePack.Damaged()
        } catch (e: DataFormatException) {
            throw OfflinePack.Damaged()
        } finally { inflater.end() }
    }
}
