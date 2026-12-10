// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import android.content.Context
import io.github.elija7580.publit.data.SherlaneClient
import io.github.elija7580.publit.data.apiJson
import kotlinx.serialization.json.jsonObject
import io.github.elija7580.publit.tickets.TicketDraft
import kotlinx.serialization.Serializable

private const val PREFS = "publit-readings"
private const val OPENED_KEY = "opened"
private const val DISMISSED_KEY = "dismissed"

/** The reading states the server gives (`TicketReadingStates`). */
const val READING_READY = "Ready"
const val READING_FAILED = "Failed"

/** One of the caller's uploads whose AI reading is waiting, ready or failed (`importedtickets/uploads/readings`). */
@Serializable
data class TicketReadingItem(
    val blobKey: String = "",
    val state: String = "",
    val failure: String? = null,
    val createdAtUtc: String? = null,
    val fileType: Int? = null,
)

/** The fields a reading gave (`TicketExtractionResult`); each may be missing. */
@Serializable
data class ReadingExtraction(
    val ticketName: String? = null,
    val routeDescription: String? = null,
    val originName: String? = null,
    val destinationName: String? = null,
)

/**
 * An upload's reading form (`importedtickets/uploads/{blobKey}/reading`), answered once the reading has ended. [fields] is the same
 * extraction with every field it has (operator, price, times), which the ticket sync applies over the ticket here.
 */
@Serializable
data class ReadingForm(
    val blobKey: String = "",
    val extraction: ReadingExtraction? = null,
) {
    @kotlinx.serialization.Transient var fields: TextReading? = null
}

enum class ReadingCardKind { READY, FAILED }

/** A notice on the Tickets tab about one reading. */
data class ReadingCard(val blobKey: String, val kind: ReadingCardKind)

object ReadingCards {
    /**
     * The notices a reading list shows. A Ready reading not yet opened on this phone is a card to check; a Failed one not yet
     * dismissed is a card to read again or dismiss. A waiting reading shows nothing.
     */
    fun of(items: List<TicketReadingItem>, opened: Set<String>, dismissed: Set<String>): List<ReadingCard> = items.mapNotNull { r ->
        when {
            r.blobKey.isBlank() -> null
            r.state == READING_READY && r.blobKey !in opened -> ReadingCard(r.blobKey, ReadingCardKind.READY)
            r.state == READING_FAILED && r.blobKey !in dismissed -> ReadingCard(r.blobKey, ReadingCardKind.FAILED)
            else -> null
        }
    }
}

/** The draft the reading gives, for the ticket editor to check (the rider confirms every field there). */
fun ReadingForm.toDraft(): TicketDraft {
    val e = extraction
    return TicketDraft(
        title = e?.ticketName?.ifBlank { null } ?: e?.routeDescription?.ifBlank { null },
        origin = e?.originName?.ifBlank { null },
        destination = e?.destinationName?.ifBlank { null },
    )
}

/** Which notices the phone has opened or dismissed (kept on this phone only). */
class ReadingMemory(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun opened(): Set<String> = prefs.getStringSet(OPENED_KEY, emptySet()).orEmpty().toSet()

    fun dismissed(): Set<String> = prefs.getStringSet(DISMISSED_KEY, emptySet()).orEmpty().toSet()

    fun markOpened(blobKey: String) {
        prefs.edit().putStringSet(OPENED_KEY, opened() + blobKey).apply()
    }

    fun dismiss(blobKey: String) {
        prefs.edit().putStringSet(DISMISSED_KEY, dismissed() + blobKey).apply()
    }
}

/** The account's ticket readings. A failed call throws; the caller shows no notice then. */
object TicketReadings {
    /** The caller's readings that are waiting, ready or failed. */
    suspend fun list(): List<TicketReadingItem> = SherlaneClient.get<List<TicketReadingItem>>("importedtickets/uploads/readings")

    /** Asks for the reading of a failed upload again. */
    suspend fun readAgain(blobKey: String) {
        SherlaneClient.post<NoBody, Unit>("importedtickets/uploads/$blobKey/read-again", NoBody)
    }

    /** The form of a reading that has ended. The server answers 409 while it still waits, which throws. */
    suspend fun form(blobKey: String): ReadingForm {
        val bytes = SherlaneClient.bearerCall("GET", "importedtickets/uploads/$blobKey/reading", emptyMap(), null).decodeToString()
        val form = apiJson.decodeFromString(ReadingForm.serializer(), bytes)
        form.fields = runCatching {
            apiJson.parseToJsonElement(bytes).jsonObject["extraction"]?.let { apiJson.decodeFromJsonElement(TextReading.serializer(), it) }
        }.getOrNull()
        return form
    }

    @Serializable
    private object NoBody
}
