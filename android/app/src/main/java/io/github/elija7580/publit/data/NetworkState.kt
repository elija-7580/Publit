// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/**
 * Whether the phone is really offline: Android reports no default network that reaches the internet (a network with the
 * internet capability that Android has validated). This, not a failed request, is what lets the offline packs answer: a
 * request can fail with the phone online (a server down, one call too slow), and then the error is shown with Retry.
 */
object NetworkState {
    private val state = MutableStateFlow(false)
    val offline: StateFlow<Boolean> get() = state
    @Volatile private var started = false

    /** Until [start] runs (tests, early calls) the phone counts as online, so nothing offline is ever used by mistake. */
    fun isOffline(): Boolean = started && state.value

    fun start(context: Context) {
        if (started) return
        val cm = context.getSystemService(ConnectivityManager::class.java) ?: return
        state.value = !reaches(cm.getNetworkCapabilities(cm.activeNetwork))
        runCatching {
            cm.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
                override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) { state.value = !reaches(caps) }
                override fun onLost(network: Network) { state.value = true }
                override fun onUnavailable() { state.value = true }
            })
            started = true
        }
    }

    private fun reaches(caps: NetworkCapabilities?): Boolean =
        caps != null && caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
            caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
}
