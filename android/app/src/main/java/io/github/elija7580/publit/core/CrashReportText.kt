// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.core

/**
 * Takes what could identify a rider or a place out of a crash report before it is shown or sent: web
 * addresses (kept to their host), e-mail addresses, coordinates, file paths and long identifiers. Exception
 * types, messages and stack frames stay readable.
 */
object CrashReportText {
    /** The server's limit for a feedback message. */
    const val MAX_LENGTH = 4000

    private val url = Regex("""\b[a-zA-Z][a-zA-Z0-9+.\-]*://(?:[^/\s?#@<>"']*@)?([^/\s?#:<>"']+)(?::\d+)?[^\s<>"']*""")
    private val email = Regex("""[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}""")
    private val coordinates = Regex("""(?<![\w.])-?\d{1,3}\.\d{4,}(?:\s*,\s*|\s+)-?\d{1,3}\.\d{4,}""")
    private val path = Regex("""(?<![\w/])/(?:data|storage|sdcard|mnt)/[^\s"'<>()]*|\b[A-Za-z]:\\[^\s"'<>()]*""")
    private val uuid = Regex("""\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\b""")
    private val longHex = Regex("""\b[0-9a-fA-F]{32,}\b""")

    /** The report with those parts replaced, cut to [MAX_LENGTH] characters at the end. */
    fun clean(raw: String): String = raw
        .replace(url) { it.groupValues[1] }
        .replace(email, "[email]")
        .replace(coordinates, "[coordinates]")
        .replace(path, "[path]")
        .replace(uuid, "[id]")
        .replace(longHex, "[id]")
        .take(MAX_LENGTH)
}
