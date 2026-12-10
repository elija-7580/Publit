package io.github.elija7580.publit

import android.content.Context
import android.os.Build
import io.github.elija7580.publit.data.CrashReportStore
import io.github.elija7580.publit.data.CrashReportText
import io.github.elija7580.publit.data.Feedback
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Kotlin crashes arrive as plain stack traces on every Android version. Each one is kept as a file (at most five,
 * `CrashReportStore`); at the next start the rider is asked once whether reports may go to Publit's server
 * (`CrashReportPrompt`), and "Share diagnostics" shows the newest one: no adb needed.
 */
class CrashLog(private val context: Context) {
    /** Where builds before crash reports kept the last crash. Shown in diagnostics, never sent. */
    private val legacy get() = File(context.filesDir, "last-crash.txt")
    val store get() = CrashReportStore(File(context.filesDir, CrashReportStore.FOLDER))
    private val notes = ArrayDeque<String>()

    /** Breadcrumbs: what the app was doing just before (screen, permission, fix). Kept short; they stay on the phone. */
    @Synchronized fun note(text: String) {
        notes.addLast(SimpleDateFormat("HH:mm:ss", Locale.ROOT).format(Date()) + " " + text)
        while (notes.size > 40) notes.removeFirst()
    }

    /** Chained to the handler that was there before; the file is written synchronously, the process ends right after. */
    fun install() {
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            runCatching { store.save(report(thread, error), System.currentTimeMillis()) }
            previous?.uncaughtException(thread, error)
        }
    }

    private fun report(thread: Thread, error: Throwable): String {
        val trace = StringWriter().also { error.printStackTrace(PrintWriter(it)) }.toString()
        val sendable = CrashReportText.compose(
            appVersion = Feedback.current(),
            os = "Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})",
            device = "${Build.MANUFACTURER} ${Build.MODEL}",
            thread = thread.name,
            trace = trace,
        )
        val steps = synchronized(this) { notes.toList() }
        return CrashReportText.withSteps(sendable, steps)
    }

    /** The newest crash (a waiting report, else one from an older build), for diagnostics. */
    fun peek(): String? = runCatching {
        store.newest()?.readText() ?: legacy.takeIf { it.exists() }?.readText()
    }.getOrNull()

    /** "Delete diagnostics": every saved crash, waiting reports included. */
    fun clear() { runCatching { store.deleteAll(); legacy.delete() } }
}
