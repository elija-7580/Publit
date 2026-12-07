// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.BuildConfig

/** The two servers the app talks to (P5): the map (TransitGraph) and the account and business API (Sherlane). Both https. */
object AppConfig {
    val mapBaseUrl: String = BuildConfig.MAP_BASE_URL
    val apiBaseUrl: String = BuildConfig.API_BASE_URL
}
