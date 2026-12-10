// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import java.net.URLEncoder

/**
 * "Report a problem" (Settings → Community, as on iOS): the message goes to Publit's own server from the app
 * (`ProblemReportDialog`, [Feedback]), no account and no email needed (tester feedback 2 Dec 2026: "where can I report
 * minor bugs?"). The other way is a GitHub issue with version and device filled in, built here.
 */
object ProblemReport {
    const val REPOSITORY = "https://github.com/elija-7580/Publit"

    /** "Publit 1.2.0 · Google Pixel 8 · Android 15": under every GitHub issue. */
    fun footer(version: String, device: String, android: String): String = "Publit $version · $device · Android $android"

    /** A new GitHub issue with the same facts filled in. */
    fun issueUrl(footer: String): String {
        val body = "**What happened?**\n\n\n**What did you expect?**\n\n\n---\n$footer\n" +
            "If you can, attach the file from Settings → Diagnostics → Share diagnostics."
        return "$REPOSITORY/issues/new?body=${encode(body)}"
    }

    private fun encode(s: String): String = URLEncoder.encode(s, "UTF-8").replace("+", "%20")
}
