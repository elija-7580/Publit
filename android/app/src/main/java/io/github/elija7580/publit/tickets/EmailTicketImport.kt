// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.tickets

import io.github.elija7580.publit.core.L10n
import java.net.URLDecoder
import java.nio.charset.Charset
import java.util.Base64

/**
 * A saved email (`.eml`, RFC 5322 with MIME parts), read on this phone (EmailTicketImport on iOS): its subject, its text (HTML reduced
 * to text) and its attachments. A ticket attached to it is read as that file; an email without one is read from its text. The
 * sender's address is never kept.
 */
object EmailTicketImport {
    /** In this order of preference: a Wallet pass carries the code exactly, then a PDF, then the calendar entry, then a picture. */
    enum class Kind { PKPASS, PDF, CALENDAR, IMAGE }

    class Attachment(val contentType: String, val fileName: String?, val data: ByteArray) {
        val kind: Kind?
            get() {
                val type = contentType.lowercase(); val name = fileName?.lowercase().orEmpty()
                return when {
                    "pkpass" in type || name.endsWith(".pkpass") -> Kind.PKPASS
                    type == "application/pdf" || name.endsWith(".pdf") -> Kind.PDF
                    type == "text/calendar" || name.endsWith(".ics") -> Kind.CALENDAR
                    type.startsWith("image/") || listOf(".jpg", ".jpeg", ".png", ".heic", ".webp").any { name.endsWith(it) } -> Kind.IMAGE
                    else -> null
                }
            }
    }

    class Message(val subject: String?, val text: String, val attachments: List<Attachment>) {
        /** The attachment to read as the ticket: the most exact kind, the largest of that kind. */
        val ticketAttachment: Attachment?
            get() = attachments.filter { it.kind != null }.sortedWith(compareBy<Attachment> { it.kind!!.ordinal }.thenByDescending { it.data.size }).firstOrNull()
    }

    class Unreadable : Exception(L10n.t("This email could not be read."))

    private val headerLine = Regex("(?im)^(received|return-path|from|to|subject|mime-version|message-id|date|content-type):")

    /** A file without a name or type that starts with mail headers (at least two of the usual ones, before the first empty line). */
    fun looksLikeEmail(data: ByteArray): Boolean {
        if (data.size < 8 || data[0] == '%'.code.toByte() || data[0] == 'P'.code.toByte() && data[1] == 'K'.code.toByte()) return false
        val head = String(data, 0, minOf(data.size, 4096), Charsets.ISO_8859_1).replace("\r\n", "\n").substringBefore("\n\n")
        return headerLine.findAll(head).count() >= 2
    }

    fun parse(data: ByteArray): Message {
        val entity = Entity.of(data) ?: throw Unreadable()
        val plain = mutableListOf<String>(); val html = mutableListOf<String>(); val attachments = mutableListOf<Attachment>()
        collect(entity, plain, html, attachments, 0)
        val text = if (plain.isEmpty()) html.joinToString("\n") { htmlText(it) } else plain.joinToString("\n")
        val subject = entity.header("subject")?.let { decodeWords(it) }?.trim()?.ifEmpty { null }
        if (subject == null && text.isEmpty() && attachments.isEmpty()) throw Unreadable()
        return Message(subject, text, attachments)
    }

    /** The ticket read from the email's own text, when it has no attachment to read. */
    fun passFromText(message: Message): TicketPass {
        val lines = (listOfNotNull(message.subject) + message.text.lines()).map { TicketTextParser.clean(it) }.filter { it.isNotEmpty() }.take(400)
        val draft = TicketTextParser.parse(lines)
        if (draft.title == null) draft.title = message.subject
        return TicketPass.of(draft, null).copy(source = TicketPass.Source.EMAIL)
    }

    /** One MIME entity: its headers and its raw body. */
    class Entity(val headers: List<Pair<String, String>>, val body: ByteArray) {
        fun header(name: String) = headers.firstOrNull { it.first == name }?.second

        val contentType: String get() = (header("content-type") ?: "text/plain").substringBefore(';').trim().lowercase()

        fun parameter(header: String, name: String): String? {
            val value = header(header) ?: return null
            for (part in value.split(';').drop(1)) {
                val pair = part.split('=', limit = 2).map { it.trim() }
                if (pair.size != 2) continue
                val key = pair[0].lowercase()
                if (key != name && key != "$name*") continue
                val raw = pair[1].trim('"')
                // RFC 2231 (`filename*=UTF-8''name.pdf`).
                if (key.endsWith("*") && "''" in raw) return runCatching { URLDecoder.decode(raw.substringAfter("''").replace("+", "%2B"), "UTF-8") }.getOrDefault(raw)
                return decodeWords(raw)
            }
            return null
        }

        val decodedBody: ByteArray
            get() = when (header("content-transfer-encoding")?.lowercase()) {
                "base64" -> runCatching { Base64.getMimeDecoder().decode(String(body, Charsets.US_ASCII).filterNot { it.isWhitespace() }) }.getOrDefault(ByteArray(0))
                "quoted-printable" -> quotedPrintable(body)
                else -> body
            }

        val text: String get() = text(decodedBody, parameter("content-type", "charset") ?: "utf-8")

        companion object {
            fun of(data: ByteArray): Entity? {
                var split = -1; var bodyStart = 0
                var i = 0
                while (i < data.size) {
                    if (data[i] == '\n'.code.toByte()) {
                        if (i + 1 < data.size && data[i + 1] == '\n'.code.toByte()) { split = i; bodyStart = i + 2; break }
                        if (i + 2 < data.size && data[i + 1] == '\r'.code.toByte() && data[i + 2] == '\n'.code.toByte()) { split = i; bodyStart = i + 3; break }
                    }
                    i++
                }
                val headerText = String(if (split >= 0) data.copyOfRange(0, split) else data, Charsets.UTF_8)
                val headers = mutableListOf<Pair<String, String>>()
                for (line in headerText.replace("\r\n", "\n").split('\n')) {
                    if ((line.startsWith(" ") || line.startsWith("\t")) && headers.isNotEmpty()) {
                        val last = headers.removeAt(headers.size - 1)
                        headers += last.first to (last.second + " " + line.trim())
                    } else if (':' in line) {
                        headers += line.substringBefore(':').lowercase() to line.substringAfter(':').trim()
                    }
                }
                if (headers.isEmpty()) return null
                return Entity(headers, if (split < 0) ByteArray(0) else data.copyOfRange(minOf(bodyStart, data.size), data.size))
            }
        }
    }

    private fun collect(e: Entity, plain: MutableList<String>, html: MutableList<String>, attachments: MutableList<Attachment>, depth: Int) {
        if (depth >= 8) return
        val type = e.contentType
        val boundary = e.parameter("content-type", "boundary")
        if (type.startsWith("multipart/") && boundary != null) {
            for (part in parts(e.body, boundary)) Entity.of(part)?.let { collect(it, plain, html, attachments, depth + 1) }
            return
        }
        if (type == "message/rfc822") { Entity.of(e.decodedBody)?.let { collect(it, plain, html, attachments, depth + 1) }; return }
        val disposition = e.header("content-disposition")?.lowercase().orEmpty()
        val name = e.parameter("content-disposition", "filename") ?: e.parameter("content-type", "name")
        val isAttachment = disposition.startsWith("attachment") || (name != null && type != "text/plain" && type != "text/html")
        if (!isAttachment && type == "text/plain") { plain += e.text; return }
        if (!isAttachment && type == "text/html") { html += e.text; return }
        val data = e.decodedBody
        if (data.isNotEmpty()) attachments += Attachment(type, name, data)
    }

    /** The parts of a multipart body between `--boundary` lines. */
    fun parts(body: ByteArray, boundary: String): List<ByteArray> {
        val delimiter = "--$boundary".toByteArray(Charsets.US_ASCII)
        val out = mutableListOf<ByteArray>()
        var search = 0
        var start = -1
        while (true) {
            val at = indexOf(body, delimiter, search)
            if (at < 0) break
            if (start >= 0) {
                var end = at
                if (end > start && body[end - 1] == '\n'.code.toByte()) end--
                if (end > start && body[end - 1] == '\r'.code.toByte()) end--
                out += body.copyOfRange(start, maxOf(start, end))
            }
            var next = at + delimiter.size
            if (next + 1 < body.size && body[next] == '-'.code.toByte() && body[next + 1] == '-'.code.toByte()) break
            while (next < body.size && body[next] != '\n'.code.toByte()) next++
            start = minOf(next + 1, body.size)
            search = start
        }
        return out
    }

    private fun indexOf(hay: ByteArray, needle: ByteArray, from: Int): Int {
        outer@ for (i in from..hay.size - needle.size) {
            for (j in needle.indices) if (hay[i + j] != needle[j]) continue@outer
            return i
        }
        return -1
    }

    fun quotedPrintable(data: ByteArray): ByteArray {
        val out = java.io.ByteArrayOutputStream(data.size)
        fun hex(b: Byte): Int? = Character.digit(b.toInt().toChar(), 16).takeIf { it >= 0 }
        var i = 0
        while (i < data.size) {
            if (data[i] == '='.code.toByte()) {
                if (i + 1 < data.size && data[i + 1] == '\n'.code.toByte()) { i += 2; continue }
                if (i + 2 < data.size && data[i + 1] == '\r'.code.toByte() && data[i + 2] == '\n'.code.toByte()) { i += 3; continue }
                if (i + 2 < data.size) {
                    val h = hex(data[i + 1]); val l = hex(data[i + 2])
                    if (h != null && l != null) { out.write(h * 16 + l); i += 3; continue }
                }
            }
            out.write(data[i].toInt()); i++
        }
        return out.toByteArray()
    }

    fun text(data: ByteArray, charset: String): String {
        val cs = runCatching { Charset.forName(charset.trim('"')) }.getOrDefault(Charsets.UTF_8)
        return String(data, cs)
    }

    /** RFC 2047 encoded words in a header decoded; the rest as it is. White space between two encoded words is dropped. */
    fun decodeWords(value: String): String {
        val regex = Regex("=\\?([^?]+)\\?([BbQq])\\?([^?]*)\\?=")
        val sb = StringBuilder()
        var last = 0
        var lastWasWord = false
        for (m in regex.findAll(value)) {
            val between = value.substring(last, m.range.first)
            if (!(lastWasWord && between.isBlank())) sb.append(between)
            val (charset, mode, payload) = m.destructured
            val bytes = if (mode.equals("B", true)) runCatching { Base64.getMimeDecoder().decode(payload) }.getOrDefault(ByteArray(0))
                else quotedPrintable(payload.replace('_', ' ').toByteArray(Charsets.US_ASCII))
            sb.append(text(bytes, charset))
            last = m.range.last + 1
            lastWasWord = true
        }
        sb.append(value.substring(last))
        return sb.toString()
    }

    /** HTML reduced to its text: scripts and styles dropped, block ends as line breaks, entities decoded. */
    fun htmlText(html: String): String {
        var s = html.replace(Regex("(?is)<(script|style|head)[^>]*>.*?</\\1>"), "")
        s = s.replace(Regex("(?i)<br\\s*/?>"), "\n").replace(Regex("(?i)</(p|div|tr|li|h[1-6]|table)>"), "\n").replace(Regex("(?s)<[^>]+>"), " ")
        for ((entity, c) in listOf("&nbsp;" to " ", "&amp;" to "&", "&lt;" to "<", "&gt;" to ">", "&quot;" to "\"", "&#39;" to "'", "&euro;" to "€")) {
            s = s.replace(entity, c)
        }
        s = Regex("&#(\\d{1,7});").replace(s) { m -> m.groupValues[1].toIntOrNull()?.takeIf { Character.isValidCodePoint(it) }?.let { String(Character.toChars(it)) } ?: "" }
        return s.lines().map { it.replace(Regex("[ \\t]+"), " ").trim() }.filter { it.isNotEmpty() }.joinToString("\n")
    }
}
