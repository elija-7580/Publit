// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import android.content.Context
import io.github.elija7580.publit.data.ApiProblem
import io.github.elija7580.publit.data.SherlaneClient
import io.github.elija7580.publit.data.apiJson
import io.github.elija7580.publit.tickets.PassStore
import io.github.elija7580.publit.tickets.PassStyle
import io.github.elija7580.publit.tickets.TicketPass
import kotlinx.serialization.Serializable
import java.math.BigDecimal
import java.time.Instant
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.util.Currency
import java.util.Locale
import java.util.UUID

// Tickets with the Sherlane account (owner, 2026-12-10). Tickets live on this phone and work signed out; signing in is the opt-in:
// the account gets what it lacks (with the file the ticket came from), this phone gets what it lacks (with its file and the code's
// image), and deletions and "used" go both ways, three-way against the last sync, as the usual routes do.

/** `ImportedTicketStatus` as numbers. */
object ImportedStatus {
    const val ACTIVE = 0
    const val USED = 1
    const val EXPIRED = 2
    const val CANCELLED = 3
}

/** `ImportedTicketResponse`, every field the sync reads. The list leaves `rawPayload` and `payloadBytes` out; one ticket has them. */
@Serializable
data class AccountTicketDto(
    val id: Int = 0,
    val clientId: String? = null,
    val operatorNameSnapshot: String? = null,
    val source: Int = 0,
    val status: Int = 0,
    val ticketName: String? = null,
    val routeDescription: String? = null,
    val originName: String? = null,
    val destinationName: String? = null,
    val price: Double? = null,
    val currency: String? = null,
    val validFrom: String? = null,
    val validTo: String? = null,
    val timeZoneId: String? = null,
    val validityHasTime: Boolean? = null,
    val rawPayload: String? = null,
    /** `TicketFormat`: QR 0, Barcode 1, PDF 2, NFC 3, Reference 4. */
    val payloadFormat: Int? = null,
    /** `BarcodeSymbology`: QrCode 0, Aztec 1, Pdf417 2, DataMatrix 3, Code128 4, Code39 5, Ean13 6, Itf 7. */
    val payloadSymbology: Int? = null,
    val payloadBytes: String? = null,
    val payloadBytesExact: Boolean? = null,
    /** `GateCodeKind`: None 0, OriginalImage 1, VerifiedRedraw 2. Above None, `importedtickets/{id}/code` has the image. */
    val gateKind: Int? = null,
    val sourceFileContentType: String? = null,
    val filesRemovedAt: String? = null,
    val journeyId: Int? = null,
    val updatedAt: String? = null,
)

@Serializable
private data class AccountTicketPage(val data: List<AccountTicketDto> = emptyList(), val hasNextPage: Boolean = false)

/** `CreateImportedTicketRequest`. Times are wall clocks in [timeZoneId] (no offset), as the server reads them. */
@Serializable
data class CreateImportedTicket(
    val clientId: String? = null,
    val operatorNameSnapshot: String? = null,
    val source: Int = 0,
    val ticketName: String? = null,
    val routeDescription: String? = null,
    val originName: String? = null,
    val destinationName: String? = null,
    val price: Double? = null,
    val currency: String? = null,
    val validFrom: String? = null,
    val validTo: String? = null,
    val timeZoneId: String? = null,
    val validityHasTime: Boolean = false,
    val rawPayload: String? = null,
    val payloadFormat: Int? = null,
    val sourceFileBlobKey: String? = null,
    val allowDuplicate: Boolean = false,
)

/** `TicketExtractionResult` from pasted text (`importedtickets/extract-text`). */
@Serializable
data class TextReading(
    val ticketName: String? = null,
    val routeDescription: String? = null,
    val originName: String? = null,
    val destinationName: String? = null,
    val operatorNameSnapshot: String? = null,
    val price: Double? = null,
    val currency: String? = null,
    val validFrom: String? = null,
    val validTo: String? = null,
    val timeZoneId: String? = null,
    val validityHasTime: Boolean? = null,
)

@Serializable private data class StatusChange(val status: Int)
@Serializable private data class ExtractText(val text: String)
@Serializable private data class JourneyMembership(val ticketIds: List<Int> = emptyList(), val importedTicketIds: List<Int> = emptyList())

/** The account's imported tickets. Every call carries the account's token; used only signed in. */
object AccountTicketService {
    /** Every imported ticket of the account, cancelled ones included (they mark a ticket deleted elsewhere). */
    suspend fun list(): List<AccountTicketDto> {
        val all = mutableListOf<AccountTicketDto>()
        var page = 1
        while (true) {
            val answer = SherlaneClient.get<AccountTicketPage>("importedtickets", mapOf("page" to page.toString(), "perPage" to "500"))
            all += answer.data
            if (!answer.hasNextPage || page >= 20) break
            page += 1
        }
        return all
    }

    suspend fun get(id: Int): AccountTicketDto = SherlaneClient.get("importedtickets/$id")
    suspend fun create(body: CreateImportedTicket): AccountTicketDto = SherlaneClient.post("importedtickets", body)
    suspend fun file(id: Int): ByteArray = SherlaneClient.bearerCall("GET", "importedtickets/$id/file", emptyMap(), null)
    suspend fun code(id: Int): ByteArray = SherlaneClient.bearerCall("GET", "importedtickets/$id/code", emptyMap(), null)
    suspend fun markUsed(id: Int) { SherlaneClient.patch<StatusChange, Unit>("importedtickets/$id/status", StatusChange(ImportedStatus.USED)) }
    /** The account cancels it; a used or expired ticket stays (400). */
    suspend fun cancel(id: Int) { SherlaneClient.delete<Unit>("importedtickets/$id") }
    suspend fun extractText(text: String): TextReading = SherlaneClient.post("importedtickets/extract-text", ExtractText(text))

    suspend fun addToTrip(journeyId: Int, ticketId: Int) {
        SherlaneClient.post<JourneyMembership, Unit>("journeys/$journeyId/tickets", JourneyMembership(importedTicketIds = listOf(ticketId)))
    }

    suspend fun removeFromTrip(journeyId: Int, ticketId: Int) {
        SherlaneClient.bearerCall("DELETE", "journeys/$journeyId/tickets", emptyMap(),
            apiJson.encodeToString(JourneyMembership.serializer(), JourneyMembership(importedTicketIds = listOf(ticketId))))
    }
}

/**
 * What this phone remembers about the tickets it shares with the account: which ticket here is which account ticket ([links], pass id →
 * ticket id), the account tickets both held after the last sync ([base]), the account tickets deleted here that the account keeps as a
 * record ([dropped]: a used or expired ticket cannot be cancelled), and each linked ticket's trip at the last sync ([trips]).
 */
@Serializable
data class TicketSyncState(
    val links: Map<String, String> = emptyMap(),
    val base: Set<String> = emptySet(),
    val dropped: Set<String> = emptySet(),
    val trips: Map<String, String> = emptyMap(),
)

/** The sync state on this phone (SharedPreferences), forgotten on sign-out. */
class TicketSyncMemory(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences("publit-ticket-sync", Context.MODE_PRIVATE)

    fun load(): TicketSyncState = prefs.getString("state", null)
        ?.let { runCatching { apiJson.decodeFromString(TicketSyncState.serializer(), it) }.getOrNull() } ?: TicketSyncState()

    fun save(state: TicketSyncState) { prefs.edit().putString("state", apiJson.encodeToString(TicketSyncState.serializer(), state)).apply() }

    fun clear() { prefs.edit().clear().apply() }
}

/** The pure plan of one ticket sync. */
object TicketSyncPlan {
    data class Local(val id: String, val waitsForReading: Boolean = false)
    data class Remote(val key: String, val clientId: String?, val status: Int)

    data class Plan(
        val kept: List<String> = emptyList(),
        val create: List<String> = emptyList(),
        val adopt: List<String> = emptyList(),
        val deleteRemote: List<String> = emptyList(),
        val deleteLocal: List<String> = emptyList(),
    )

    fun uuidKey(id: String?): String? = id?.let { runCatching { UUID.fromString(it).toString().lowercase() }.getOrNull() }

    /**
     * Three-way: a ticket linked on both sides is kept; only here, it is created on the account unless the account deleted it since
     * the last sync (then deleted here); only on the account, it is added here unless it was deleted here (then cancelled there).
     * A ticket naming this ticket's id (clientId) is linked, never copied twice. Cancelled and dropped account tickets are not live.
     */
    fun plan(local: List<Local>, server: List<Remote>, state: TicketSyncState): Pair<Plan, TicketSyncState> {
        val links = state.links.toMutableMap()
        val linked = links.values.toSet()
        for (r in server) {
            if (r.status == ImportedStatus.CANCELLED || r.key in linked) continue
            val client = uuidKey(r.clientId) ?: continue
            val match = local.firstOrNull { uuidKey(it.id) == client } ?: continue
            if (links[match.id] == null) links[match.id] = r.key
        }
        val live = server.filter { it.status != ImportedStatus.CANCELLED && it.key !in state.dropped }.map { it.key }.toSet()
        val kept = mutableListOf<String>(); val create = mutableListOf<String>(); val deleteLocal = mutableListOf<String>()
        val linkedLive = mutableSetOf<String>()
        for (l in local.distinctBy { it.id }) {
            val key = links[l.id]
            when {
                key != null && key in live -> { kept += l.id; linkedLive += key }
                key != null && key in state.base -> deleteLocal += l.id
                !l.waitsForReading -> create += l.id
            }
        }
        val adopt = mutableListOf<String>(); val deleteRemote = mutableListOf<String>()
        for (key in server.map { it.key }.distinct()) {
            if (key !in live || key in linkedLive) continue
            if (key in state.base) deleteRemote += key else adopt += key
        }
        val all = server.map { it.key }.toSet()
        return Plan(kept, create, adopt, deleteRemote, deleteLocal) to state.copy(links = links, dropped = state.dropped.intersect(all))
    }

    /** The new base after a sync: every account ticket still linked here. */
    fun rebased(state: TicketSyncState): TicketSyncState {
        val base = state.links.values.toSet()
        return state.copy(base = base, trips = state.trips.filterKeys { it in base })
    }

    enum class StatusMove { NONE, MARK_USED_ON_ACCOUNT, MARK_USED_HERE }

    fun statusMove(usedHere: Boolean, remoteStatus: Int): StatusMove = when {
        usedHere && remoteStatus == ImportedStatus.ACTIVE -> StatusMove.MARK_USED_ON_ACCOUNT
        !usedHere && remoteStatus == ImportedStatus.USED -> StatusMove.MARK_USED_HERE
        else -> StatusMove.NONE
    }

    sealed class TripMove {
        object None : TripMove()
        /** Changed here: put it on [add] (which also takes it off any other), or take it off [remove]. */
        data class Push(val add: String?, val remove: String?) : TripMove()
        /** Changed on the account: the ticket's trip here becomes this journey's (null: no trip). */
        data class Pull(val journey: String?) : TripMove()
    }

    fun tripMove(here: String?, account: String?, base: String?): TripMove = when {
        here == account -> TripMove.None
        here != base -> TripMove.Push(here, if (here == null) account else null)
        else -> TripMove.Pull(account)
    }
}

/** How a ticket here and a ticket on the account map onto each other. Pure, tested without a server. */
object TicketMapping {
    private val wall = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss")

    fun createRequest(p: TicketPass, zone: ZoneId, blobKey: String?, source: TicketPass.Source): CreateImportedTicket {
        val money = price(p.price)
        val v = validity(p.validFrom, p.validUntil, zone)
        var code: String? = null
        var format: Int? = null
        val b = p.barcode
        if (blobKey == null && b != null && b.message != null && b.payload == null) {
            code = b.message.take(8000); format = if (b.format == TicketPass.Barcode.Format.QR) 0 else 1
        } else if (blobKey == null && b == null && p.reference != null) {
            code = p.reference.take(8000); format = 4
        }
        val route = listOfNotNull(p.origin?.takeIf { it.isNotBlank() }, p.destination?.takeIf { it.isNotBlank() })
        return CreateImportedTicket(
            clientId = TicketSyncPlan.uuidKey(p.id),
            operatorNameSnapshot = clip(p.operatorName, 200),
            source = if (blobKey == null && source != TicketPass.Source.MANUAL && source != TicketPass.Source.TEXT) TicketPass.Source.MANUAL.serverValue else source.serverValue,
            ticketName = clip(p.title.ifBlank { p.category.title }, 200),
            routeDescription = clip(p.via?.let { via -> if (route.size == 2) "${route[0]} – $via – ${route[1]}" else via }, 500),
            originName = clip(p.origin, 200),
            destinationName = clip(p.destination, 200),
            price = money?.first?.toDouble(),
            currency = money?.second,
            validFrom = v.first,
            validTo = v.second,
            timeZoneId = if (v.first != null || v.second != null) zone.id else null,
            validityHasTime = v.third,
            rawPayload = code,
            payloadFormat = format,
            sourceFileBlobKey = blobKey,
        )
    }

    /** The validity as wall clocks in [zone]. Dates without a time of day (from 00:00, until 23:59) go as printed days. */
    fun validity(from: Instant?, until: Instant?, zone: ZoneId): Triple<String?, String?, Boolean> {
        val startOfDay = from?.let { it.atZone(zone).toLocalTime().let { t -> t.hour == 0 && t.minute == 0 } } ?: true
        val endOfDay = until?.let { it.atZone(zone).toLocalTime().let { t -> t.hour == 23 && t.minute == 59 } } ?: true
        val hasTime = !(startOfDay && endOfDay) && (from != null || until != null)
        fun text(i: Instant): String {
            val local = i.atZone(zone).toLocalDateTime()
            return (if (hasTime) local else local.toLocalDate().atStartOfDay()).format(wall)
        }
        return Triple(from?.let(::text), until?.let(::text), hasTime)
    }

    private val symbols = listOf("€" to "EUR", "£" to "GBP", "zł" to "PLN", "Kč" to "CZK", "Ft" to "HUF", "lei" to "RON", "₺" to "TRY", "₴" to "UAH", "US$" to "USD")

    /** A printed price as an amount and its ISO currency; null when either is unclear (the account needs both or neither). */
    fun price(text: String?): Pair<BigDecimal, String>? {
        val t = text?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        val currency = symbols.firstOrNull { t.contains(it.first, ignoreCase = true) }?.second
            ?: Regex("\\b[A-Z]{3}\\b").find(t)?.value?.takeIf { runCatching { Currency.getInstance(it) }.isSuccess }
            ?: return null
        val raw = Regex("\\d{1,3}(?:[ .’' ]\\d{3})*(?:[.,]\\d{1,2})?|\\d+(?:[.,]\\d{1,2})?").find(t)?.value ?: return null
        var number = raw.replace(Regex("[ ’' ]"), "")
        val last = number.indexOfLast { it == '.' || it == ',' }
        number = if (last >= 0 && number.length - last <= 3) {
            number.substring(0, last).replace(".", "").replace(",", "") + "." + number.substring(last + 1)
        } else number.replace(".", "").replace(",", "")
        val amount = number.toBigDecimalOrNull()?.takeIf { it.signum() >= 0 } ?: return null
        return amount to currency
    }

    fun format(symbology: Int?): TicketPass.Barcode.Format? = when (symbology) {
        0 -> TicketPass.Barcode.Format.QR; 1 -> TicketPass.Barcode.Format.AZTEC; 2 -> TicketPass.Barcode.Format.PDF417
        3 -> TicketPass.Barcode.Format.DATA_MATRIX; 4 -> TicketPass.Barcode.Format.CODE128; 5 -> TicketPass.Barcode.Format.CODE39
        6 -> TicketPass.Barcode.Format.EAN13; 7 -> TicketPass.Barcode.Format.ITF; else -> null
    }

    /** The code of an account ticket: its exact bytes when the account has them, else its text. */
    fun barcode(t: AccountTicketDto): TicketPass.Barcode? {
        val bytes = if (t.payloadBytesExact == true) t.payloadBytes?.takeIf { it.isNotBlank() } else null
        if (bytes == null && t.rawPayload.isNullOrEmpty()) return null
        val f = format(t.payloadSymbology) ?: when (t.payloadFormat) {
            0 -> TicketPass.Barcode.Format.QR; 1 -> TicketPass.Barcode.Format.CODE128; else -> null
        } ?: return null
        return TicketPass.Barcode(f, message = if (bytes == null) t.rawPayload else null, payload = bytes)
    }

    /** A server instant (UTC, with or without its Z). */
    fun instant(text: String?): Instant? = text?.takeIf { it.isNotBlank() }?.let { t ->
        runCatching { Instant.parse(t) }.getOrNull() ?: runCatching { LocalDateTime.parse(t.take(19)).toInstant(ZoneOffset.UTC) }.getOrNull()
    }

    /** An account ticket as a ticket here (without its files). Nothing is guessed: the type is Other, as the account does not say. */
    fun passFrom(t: AccountTicketDto, id: String, now: Instant = Instant.now()): TicketPass {
        val start = instant(t.validFrom)
        var end = instant(t.validTo)
        val zone = t.timeZoneId?.let { runCatching { ZoneId.of(it) }.getOrNull() }
        // Printed days: the account keeps the last day's start; the ticket is valid to its end.
        if (t.validityHasTime == false && end != null && zone != null && end.atZone(zone).toLocalTime() == LocalTime.MIDNIGHT) {
            end = end.plusSeconds(86_399)
        }
        val price = if (t.price != null && t.currency != null) money(t.price, t.currency) else null
        val code = barcode(t)
        return TicketPass(
            id = id, title = t.ticketName ?: t.routeDescription ?: "", operatorName = t.operatorNameSnapshot,
            category = TicketPass.Category.OTHER, origin = t.originName, destination = t.destinationName, price = price,
            reference = if (t.payloadFormat == 4 && code == null) t.rawPayload else null,
            validFrom = start, validUntil = end, barcode = code,
            style = PassStyle.suggested(t.operatorNameSnapshot) ?: PassStyle.standard,
            timeZone = t.timeZoneId, source = TicketPass.Source.of(t.source),
            usedAt = if (t.status == ImportedStatus.USED) instant(t.updatedAt) ?: now else null,
            createdAt = now, updatedAt = now,
        )
    }

    private fun money(amount: Double, currency: String): String = runCatching {
        val f = java.text.NumberFormat.getCurrencyInstance(Locale.getDefault())
        f.currency = Currency.getInstance(currency)
        f.format(amount)
    }.getOrElse { "$amount $currency" }

    /** What a reading found over a ticket here: each value found replaces the ticket's; the rest stays. The rider checks it. */
    fun apply(e: TextReading, p: TicketPass, phoneZone: ZoneId = ZoneId.systemDefault()): TicketPass {
        val zone = e.timeZoneId?.let { runCatching { ZoneId.of(it) }.getOrNull() } ?: phoneZone
        val hasTime = e.validityHasTime ?: true
        val from = e.validFrom?.let { wallClock(it, zone, false, hasTime) }
        val until = e.validTo?.let { wallClock(it, zone, true, hasTime) }
        return p.copy(
            title = e.ticketName?.takeIf { it.isNotBlank() } ?: e.routeDescription?.takeIf { it.isNotBlank() } ?: p.title,
            operatorName = e.operatorNameSnapshot?.takeIf { it.isNotBlank() } ?: p.operatorName,
            origin = e.originName?.takeIf { it.isNotBlank() } ?: p.origin,
            destination = e.destinationName?.takeIf { it.isNotBlank() } ?: p.destination,
            price = if (e.price != null && e.currency != null) money(e.price, e.currency) else p.price,
            validFrom = from ?: p.validFrom,
            validUntil = until ?: p.validUntil,
            timeZone = if (from != null || until != null) zone.id else p.timeZone,
        )
    }

    /** A reading's printed time ("2026-12-12T10:00:00", a trailing Z meaning no offset) in [zone]; a printed day's end is 23:59:59. */
    fun wallClock(text: String, zone: ZoneId, end: Boolean, hasTime: Boolean): Instant? {
        val local = runCatching { LocalDateTime.parse(text.take(19)) }.getOrNull() ?: return null
        if (!hasTime) {
            val day = local.toLocalDate().atStartOfDay(zone).toInstant()
            return if (end) day.plusSeconds(86_399) else day
        }
        return local.atZone(zone).toInstant()
    }

    /** The content type of a saved image by its first bytes: PNG, WebP, HEIC, else JPEG. */
    fun imageType(b: ByteArray): String = when {
        b.size >= 4 && b[0] == 0x89.toByte() && b[1] == 0x50.toByte() && b[2] == 0x4E.toByte() && b[3] == 0x47.toByte() -> "image/png"
        b.size >= 12 && String(b, 0, 4, Charsets.US_ASCII) == "RIFF" && String(b, 8, 4, Charsets.US_ASCII) == "WEBP" -> "image/webp"
        b.size >= 12 && String(b, 4, 4, Charsets.US_ASCII) == "ftyp" -> "image/heic"
        else -> "image/jpeg"
    }

    private fun clip(text: String?, limit: Int): String? = text?.trim()?.takeIf { it.isNotEmpty() }?.take(limit)
}

/** The file of a ticket the account takes: the original as imported, else the shown PDF or image. At most 10 MB. */
class TicketFile(val bytes: ByteArray, val name: String, val mime: String, val page: Int?)

fun PassStore.accountFile(p: TicketPass): TicketFile? {
    val source = p.importSource
    val original = originalFile(p)
    val ext = source.originalExtension
    val mime = source.originalContentType
    if (original != null && ext != null && mime != null && original.isFile && original.length() in 1..TICKET_UPLOAD_MAX_BYTES.toLong()) {
        return TicketFile(original.readBytes(), "ticket.$ext", mime, null)
    }
    val doc = p.document ?: return null
    val file = documentFile(p)?.takeIf { it.isFile && it.length() in 1..TICKET_UPLOAD_MAX_BYTES.toLong() } ?: return null
    val bytes = file.readBytes()
    if (doc.kind == TicketPass.Document.Kind.PDF) return TicketFile(bytes, "ticket.pdf", "application/pdf", doc.page)
    val type = TicketMapping.imageType(bytes)
    return TicketFile(bytes, "ticket." + type.substringAfter('/'), type, null)
}

/** True for a refusal of one ticket (a duplicate, the limit, a gone upload), not of the whole sync. */
internal fun ApiProblem.refusesOneTicket(): Boolean = status == 400 || status == 409
