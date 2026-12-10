// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import android.content.SharedPreferences
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean

/** Whether crash reports may go to Publit's server. Nothing is sent before the rider chose [SEND]. */
enum class CrashChoice(val stored: String) {
    UNASKED(""), SEND("send"), DONT_SEND("dontSend");

    companion object {
        const val KEY = "crashReports"
        fun from(stored: String?): CrashChoice = entries.firstOrNull { it.stored.isNotEmpty() && it.stored == stored } ?: UNASKED
        fun read(prefs: SharedPreferences): CrashChoice = from(prefs.getString(KEY, null))
        fun write(prefs: SharedPreferences, choice: CrashChoice) { prefs.edit().putString(KEY, choice.stored).apply() }
    }
}

/** What a launch does with the reports saved on the phone. */
enum class CrashLaunchAction { NOTHING, ASK, SEND, DELETE }

/** The rules of the choice, pure so they are pinned by tests. */
object CrashReportPolicy {
    /** At launch: ask once while nobody chose, send when allowed, delete when not; nothing without saved reports. */
    fun onLaunch(choice: CrashChoice, pending: Int): CrashLaunchAction = when {
        pending <= 0 -> CrashLaunchAction.NOTHING
        choice == CrashChoice.UNASKED -> CrashLaunchAction.ASK
        choice == CrashChoice.SEND -> CrashLaunchAction.SEND
        else -> CrashLaunchAction.DELETE
    }

    /** After "Send" / "Don't send" in the dialog, or the switch in Settings. */
    fun afterChoice(choice: CrashChoice): CrashLaunchAction = when (choice) {
        CrashChoice.SEND -> CrashLaunchAction.SEND
        CrashChoice.DONT_SEND -> CrashLaunchAction.DELETE
        CrashChoice.UNASKED -> CrashLaunchAction.NOTHING
    }

    /**
     * Sends each report once, oldest first, and deletes it once the server took it. The first failure stops the round:
     * that report and the rest stay for the next launch (no answer usually means no answer for the others either).
     * Returns how many were sent.
     */
    suspend fun <R> sendEach(reports: List<R>, send: suspend (R) -> Boolean, delete: (R) -> Unit): Int {
        var sent = 0
        for (r in reports) {
            if (!send(r)) break
            delete(r)
            sent++
        }
        return sent
    }
}

/**
 * The text of a crash report: what went wrong (stack trace), the app's version and build, the system's version and the
 * device model, and nothing else. No install id, account, email, place or address: an exception's message is the one place
 * such data could slip in (a failed request quotes its URL with coordinates), so [scrub] runs over every free text.
 * The breadcrumbs of the last steps are saved below [STEPS_MARKER] for "Share diagnostics" and are never sent.
 */
object CrashReportText {
    const val STEPS_MARKER = "--- Last steps (stay on this phone) ---"

    private val uri = Regex("""\b[a-zA-Z][a-zA-Z0-9+.\-]{0,31}://[^\s"'<>)\]}]+""")
    private val email = Regex("""[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}""")
    private val coordinatePair = Regex("""-?\d{1,3}\.\d{2,}\s*[,;]\s*-?\d{1,3}\.\d{2,}""")
    private val position = Regex("""(?i)\b(lat|lon|lng|latitude|longitude)\s*[=:]\s*-?[\d.,]+""")
    private val longDecimal = Regex("""-?\d{1,3}\.\d{4,}""")
    private val uuid = Regex("""\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\b""")
    private val ipv4 = Regex("""\b\d{1,3}(?:\.\d{1,3}){3}\b""")

    /** Takes out what must not leave the phone: a web address keeps only its host; coordinates, positions, long numbers, ids, IP and email addresses become markers. */
    fun scrub(text: String): String {
        var t = uri.replace(text) { m ->
            val raw = m.value
            val host = raw.substringAfter("://").substringBefore('/').substringBefore('?').substringBefore('#').substringAfter('@').substringBefore(':')
            if ((raw.startsWith("http://", true) || raw.startsWith("https://", true)) && host.isNotEmpty())
                raw.substringBefore("://") + "://" + host + "/…"
            else "[uri]"
        }
        t = email.replace(t, "[email]")
        t = coordinatePair.replace(t, "[coords]")
        t = position.replace(t) { "${it.groupValues[1]}=[position]" }
        t = longDecimal.replace(t, "[number]")
        t = uuid.replace(t, "[id]")
        t = ipv4.replace(t, "[ip]")
        return t
    }

    /** The sendable report: one line of versions and device, the thread, and the scrubbed trace, at most [Feedback.MESSAGE_MAX]. */
    fun compose(appVersion: String, os: String, device: String, thread: String, trace: String): String {
        val text = buildString {
            appendLine("Publit $appVersion · $os · $device")
            appendLine("Thread: ${scrub(thread)}")
            appendLine()
            // Scrub at most four times what is kept: a message can be huge, and this runs in the crash handler.
            append(scrub(trace.take(Feedback.MESSAGE_MAX * 4)).trimEnd())
        }
        return Feedback.clip(text, Feedback.MESSAGE_MAX)
    }

    /** The file's text: the sendable report, then the steps that stay on the phone. */
    fun withSteps(report: String, steps: List<String>): String =
        if (steps.isEmpty()) report else report + "\n\n" + STEPS_MARKER + "\n" + steps.joinToString("\n")

    /** What is sent of a saved file: everything above [STEPS_MARKER], cut to the server's cap. */
    fun forSending(saved: String): String =
        Feedback.clip(saved.substringBefore("\n\n$STEPS_MARKER").substringBefore(STEPS_MARKER).trim(), Feedback.MESSAGE_MAX)

    /** The subject staff see in the list: the first line of the trace (the exception), else "Crash". */
    fun subject(report: String): String {
        val lines = report.lines()
        val start = lines.indexOfFirst { it.isBlank() }
        val exception = lines.drop(if (start >= 0) start + 1 else 1).firstOrNull { it.isNotBlank() }?.trim()
        return Feedback.clip(exception?.takeIf { it.isNotEmpty() } ?: "Crash", Feedback.SUBJECT_MAX)
    }
}

/**
 * The crash reports waiting on the phone, one file each in [dir], at most [cap] (the oldest go first). Written
 * synchronously from the crash handler, so nothing here is asynchronous.
 */
class CrashReportStore(private val dir: File, private val cap: Int = CAP) {
    companion object {
        const val FOLDER = "crash-reports"
        const val CAP = 5
    }

    @Synchronized fun save(text: String, nowMillis: Long): File {
        dir.mkdirs()
        var stamp = nowMillis
        var file = File(dir, name(stamp))
        while (file.exists()) file = File(dir, name(++stamp))
        file.writeText(text)
        all().dropLast(cap).forEach { it.delete() }
        return file
    }

    /** Oldest first (the names sort by time). */
    @Synchronized fun all(): List<File> =
        dir.listFiles { f -> f.isFile && f.name.startsWith("crash-") && f.name.endsWith(".txt") }?.sortedBy { it.name }.orEmpty()

    fun count(): Int = all().size
    fun newest(): File? = all().lastOrNull()
    fun read(file: File): String? = runCatching { file.readText() }.getOrNull()
    @Synchronized fun delete(file: File) { file.delete() }
    @Synchronized fun deleteAll() { all().forEach { it.delete() } }

    private fun name(stamp: Long) = String.format(java.util.Locale.ROOT, "crash-%015d.txt", stamp)
}

/** The launch step: sends, deletes or asks, as [CrashReportPolicy] says. */
object CrashReports {
    private val sending = AtomicBoolean(false)
    /** Not tied to a screen: leaving Settings or the first screen does not cancel a send. */
    private val scope = kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.SupervisorJob() + kotlinx.coroutines.Dispatchers.IO)
    /** The launch step runs once per process, not again for each new activity. */
    private val launched = AtomicBoolean(false)

    /** True the first time it is asked in this process. */
    fun firstLaunchStep(): Boolean = launched.compareAndSet(false, true)

    /** Does [action] now: SEND in the background, DELETE at once. ASK and NOTHING are the caller's. */
    fun apply(action: CrashLaunchAction, store: CrashReportStore, appVersion: String) {
        when (action) {
            CrashLaunchAction.SEND -> scope.launch { sendPending(store, appVersion) }
            CrashLaunchAction.DELETE -> store.deleteAll()
            CrashLaunchAction.ASK, CrashLaunchAction.NOTHING -> Unit
        }
    }

    /** Sends every saved report once (only with [CrashChoice.SEND]); one round at a time. */
    suspend fun sendPending(store: CrashReportStore, appVersion: String) {
        if (!sending.compareAndSet(false, true)) return
        try {
            CrashReportPolicy.sendEach(store.all(), send = { file ->
                val text = store.read(file)
                if (text.isNullOrBlank()) true // nothing left to send: the empty file goes
                else try {
                    Feedback.send(Feedback.crash(text, appVersion)); true
                } catch (e: CancellationException) { throw e } catch (e: Exception) {
                    android.util.Log.w("CrashReports", "crash report not sent, kept for the next launch: ${e.javaClass.simpleName}")
                    false
                }
            }, delete = { store.delete(it) })
        } finally {
            sending.set(false)
        }
    }
}
