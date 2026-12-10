// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import android.content.Context
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.moveOver
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap

/** A download under way (or just failed) for one country. */
data class PackDownload(
    val id: String,
    val part: PackPart,
    val done: Long,
    val total: Long,
    /** The rider's sentence when it failed; the row then offers the download again. */
    val error: String? = null,
) {
    val running: Boolean get() = error == null
}

/**
 * The offline maps on this phone: one folder per country under the app's no-backup storage (never in a cloud backup or a
 * phone-to-phone copy), holding `{id}.pmtiles`, `schedule.sqlite` and `pack.json`. A file is downloaded to a `.partial`
 * beside it, checked (size, the catalogue's SHA-256 where given, the map file's header) and only then moved into place;
 * `pack.json` is written last, so a failed or cut download is never shown as installed.
 *
 * Downloads use the server's short-lived signed link (`map/packs/{id}/link`, `…/schedule-link`), asked anew for each
 * attempt; that storage link is the one address outside our own servers the app reads from.
 */
object OfflineMaps {
    private const val FOLDER = "mappacks"
    private const val SIDECAR = "pack.json"
    const val SCHEDULE_FILE = "schedule.sqlite"
    /** Room left on the phone beyond the download itself. */
    private const val SPACE_MARGIN = 50L * 1024 * 1024

    @Volatile private var root: File? = null
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val jobs = ConcurrentHashMap<String, Job>()

    private val installedState = MutableStateFlow<List<InstalledPack>>(emptyList())
    val installed: StateFlow<List<InstalledPack>> get() = installedState
    private val downloadState = MutableStateFlow<Map<String, PackDownload>>(emptyMap())
    val downloads: StateFlow<Map<String, PackDownload>> get() = downloadState

    /** Called once at launch: finds the folder, removes half-written files and reads what is installed. */
    fun init(context: Context) {
        val dir = File(context.noBackupFilesDir, FOLDER).apply { mkdirs() }
        root = dir
        dir.listFiles()?.forEach { pack -> pack.listFiles()?.filter { it.name.endsWith(".partial") || it.name.endsWith(".tmp") }?.forEach { it.delete() } }
        reload()
    }

    /** The online map styles saved for the offline map ([OfflineMapStyle]), beside the packs. */
    fun stylesDir(): File? = root?.parentFile?.let { File(it, "mapstyles") }

    fun folder(id: String): File? = root?.let { File(it, id) }
    fun mapFile(id: String): File? = folder(id)?.let { File(it, "$id.pmtiles") }
    fun scheduleFile(id: String): File? = folder(id)?.let { File(it, SCHEDULE_FILE) }

    /** Re-reads the folders: a pack counts only with its `pack.json` and the files it names. */
    fun reload() {
        val dir = root ?: return
        val packs = dir.listFiles()?.filter { it.isDirectory && MapPacks.safeId(it.name) }?.mapNotNull { folder ->
            val sidecar = File(folder, SIDECAR).takeIf { it.exists() } ?: return@mapNotNull null
            val pack = runCatching { apiJson.decodeFromString(InstalledPack.serializer(), sidecar.readText()) }.getOrNull() ?: return@mapNotNull null
            if (pack.id != folder.name) return@mapNotNull null
            val mapOk = !pack.hasMap || File(folder, "${pack.id}.pmtiles").length() == pack.mapSizeBytes
            val scheduleOk = !pack.hasSchedule || File(folder, SCHEDULE_FILE).length() == pack.scheduleSizeBytes
            pack.takeIf { mapOk && scheduleOk && (it.hasMap || it.hasSchedule) }
        }.orEmpty().sortedBy { it.displayName.lowercase() }
        installedState.value = packs
    }

    /** Bytes the offline maps take on the phone (every file in their folders). */
    fun spaceUsed(): Long = root?.walkTopDown()?.filter { it.isFile }?.sumOf { it.length() } ?: 0L

    fun delete(id: String) {
        if (!MapPacks.safeId(id)) return
        cancel(id)
        folder(id)?.deleteRecursively()
        reload()
    }

    fun cancel(id: String) {
        jobs.remove(id)?.cancel()
        downloadState.update { it - id }
    }

    fun clearError(id: String) = downloadState.update { m -> m[id]?.takeIf { it.error != null }?.let { m - id } ?: m }

    /** Downloads what [entry] offers that this phone lacks or has older ([MapPacks.partsToDownload]). */
    fun download(entry: MapPackEntry) {
        if (!MapPacks.safeId(entry.id) || jobs[entry.id]?.isActive == true) return
        val old = installed.value.firstOrNull { it.id == entry.id }
        val parts = MapPacks.partsToDownload(entry, old)
        if (parts.isEmpty()) return
        jobs[entry.id] = scope.launch {
            val first = if (PackPart.MAP in parts) PackPart.MAP else PackPart.SCHEDULE
            downloadState.update { it + (entry.id to PackDownload(entry.id, first, 0, MapPacks.downloadBytes(entry, parts))) }
            try {
                install(entry, old, parts)
                downloadState.update { it - entry.id }
            } catch (e: CancellationException) {
                folder(entry.id)?.listFiles()?.filter { it.name.endsWith(".partial") }?.forEach { it.delete() }
                downloadState.update { it - entry.id }
                throw e
            } catch (e: Exception) {
                folder(entry.id)?.listFiles()?.filter { it.name.endsWith(".partial") }?.forEach { it.delete() }
                val message = when (e) {
                    is PackProblem -> e.message ?: L10n.t("The download failed. Try again.")
                    else -> ApiMessages.of(e, L10n.t("The download failed. Try again."))
                }
                downloadState.update { it + (entry.id to PackDownload(entry.id, first, 0, 0, message)) }
            } finally {
                jobs.remove(entry.id)
                reload()
            }
        }
    }

    private class PackProblem(message: String) : IOException(message)

    private suspend fun install(entry: MapPackEntry, old: InstalledPack?, parts: Set<PackPart>) {
        val dir = folder(entry.id) ?: throw PackProblem(L10n.t("The download failed. Try again."))
        dir.mkdirs()
        val total = MapPacks.downloadBytes(entry, parts)
        if (dir.usableSpace < total + SPACE_MARGIN) throw PackProblem(L10n.t("Not enough free space for this download."))
        var before = 0L
        var bounds: PmtilesBounds? = null
        val ready = mutableListOf<Pair<File, File>>()
        for (part in listOf(PackPart.MAP, PackPart.SCHEDULE).filter { it in parts }) {
            val target = if (part == PackPart.MAP) File(dir, "${entry.id}.pmtiles") else File(dir, SCHEDULE_FILE)
            val partial = File(dir, target.name + ".partial")
            val expectedSize = if (part == PackPart.MAP) entry.sizeBytes else entry.scheduleSizeBytes
            val expectedHash = if (part == PackPart.SCHEDULE) entry.scheduleSha256 else null
            val path = if (part == PackPart.MAP) "map/packs/${entry.id}/link" else "map/packs/${entry.id}/schedule-link"
            // A new link for each attempt: links last minutes, and a stored one is never reused.
            val link = TransitGraphClient.get<MapPackLink>(path)
            val hash = fetch(link.url, partial) { done ->
                downloadState.update { it + (entry.id to PackDownload(entry.id, part, before + done, total)) }
            }
            when {
                MapPackValidation.size(partial.length(), expectedSize) != PackCheck.OK ->
                    throw PackProblem(L10n.t("The download was incomplete. Try again."))
                MapPackValidation.sha256(hash, expectedHash) != PackCheck.OK ->
                    throw PackProblem(L10n.t("The downloaded file is damaged. Try again."))
            }
            if (part == PackPart.MAP) {
                val header = ByteArray(MapPackValidation.HEADER_BYTES)
                RandomAccessFile(partial, "r").use { it.readFully(header) }
                bounds = MapPackValidation.pmtilesHeader(header) ?: throw PackProblem(L10n.t("The downloaded file is damaged. Try again."))
            }
            before += partial.length()
            ready += partial to target
        }
        // Every part passed: into place, then the record that says it is installed.
        val sidecar = File(dir, SIDECAR)
        for ((partial, target) in ready) partial.moveOver(target)
        val pack = MapPacks.installed(entry, old, parts, bounds)
        val tmp = File(dir, "$SIDECAR.tmp")
        tmp.writeText(apiJson.encodeToString(InstalledPack.serializer(), pack))
        tmp.moveOver(sidecar)
    }

    /** Streams [url] into [into], answering the file's SHA-256 (hex). Only https. Each read checks for a cancel. */
    private suspend fun fetch(url: String, into: File, progress: (Long) -> Unit): String = withContext(Dispatchers.IO) {
        val address = URL(url)
        if (address.protocol != "https") throw PackProblem(L10n.t("The download failed. Try again."))
        val conn = address.openConnection() as HttpURLConnection
        conn.connectTimeout = 20_000
        conn.readTimeout = 30_000
        conn.instanceFollowRedirects = false
        try {
            if (conn.responseCode !in 200..299) throw PackProblem(L10n.t("The download failed. Try again."))
            val digest = MessageDigest.getInstance("SHA-256")
            var done = 0L
            var shown = 0L
            conn.inputStream.use { input ->
                into.outputStream().use { out ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        ensureActive()
                        val n = input.read(buffer)
                        if (n < 0) break
                        out.write(buffer, 0, n)
                        digest.update(buffer, 0, n)
                        done += n
                        if (done - shown > 256 * 1024) { shown = done; progress(done) }
                    }
                }
            }
            progress(done)
            MapPackValidation.hex(digest.digest())
        } finally {
            conn.disconnect()
        }
    }
}
