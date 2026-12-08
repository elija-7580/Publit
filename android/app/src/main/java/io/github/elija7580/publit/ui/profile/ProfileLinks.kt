// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.profile

/** The web addresses Profile and Settings open. */
object PublitLinks {
    /** The privacy policy (the Sherlane API's legal page for Publit). */
    const val PRIVACY = "https://api.sherlane.unseenhorizonshq.com/legal/privacy.html"

    /** The terms of use (the Sherlane API's legal page for Publit). */
    const val TERMS = "https://api.sherlane.unseenhorizonshq.com/legal/terms.html"

    /** The Play listing, used when the server gives no https store address. */
    const val PLAY_LISTING = "https://play.google.com/store/apps/details?id=io.github.elija7580.publit"

    /** Rate Publit: the server's store address when it is https, else the Play listing. */
    fun rateUrl(storeUrl: String?): String = storeUrl?.takeIf { it.startsWith("https://") } ?: PLAY_LISTING
}
