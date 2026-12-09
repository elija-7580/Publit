// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.BuildConfig

/**
 * The app's two servers, both https: the map (TransitGraph), the source of all transit data, and the business API
 * (Sherlane), for the optional account, its synced trips, stops and usual routes, the wallet, tickets, prices and shop.
 */
object AppConfig {
    val mapBaseUrl: String = BuildConfig.MAP_BASE_URL
    val apiBaseUrl: String = BuildConfig.API_BASE_URL
}
