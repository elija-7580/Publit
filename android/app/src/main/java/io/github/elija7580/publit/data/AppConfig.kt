// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.BuildConfig

/** The server the app's data comes from: the map (TransitGraph). Https only. */
object AppConfig {
    val mapBaseUrl: String = BuildConfig.MAP_BASE_URL
}
