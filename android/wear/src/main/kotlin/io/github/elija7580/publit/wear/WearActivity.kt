// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.wear

import android.Manifest
import android.content.pm.PackageManager
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.wear.compose.material.*
// The lists come from wear foundation: unlike the older material copy they scroll with the rotating bezel or
// crown (focus taken by themselves) and tick with haptics while turning.
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import androidx.wear.compose.foundation.lazy.rememberScalingLazyListState
import java.time.Instant

/**
 * The watch's own screen: the trip under way from the phone (over Bluetooth, see [PhoneLink]) and the way to bring the
 * trip onto the watch. Nearby departures are not on the watch: the watch calls no outside server (owner's rule,
 * 2026-12-07), and asking the phone needs a request channel the link does not have yet.
 */
class WearActivity : ComponentActivity() {
    /** Bluetooth allowed for the trip from the phone (Publit#242). */
    private var linkAllowed by mutableStateOf(false)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // The trip under way shows as an ongoing activity; it needs permission for notifications (Wear OS 4 and later).
        if (android.os.Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 2)
        }
        val liveFlow = LiveTripStore.trip(this)
        setContent {
            MaterialTheme(colors = Colors(primary = Color.White, onPrimary = Color.Black)) {
                val list = rememberScalingLazyListState()
                val liveTrip by liveFlow.collectAsStateWithLifecycle()
                val linkPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
                    linkAllowed = PhoneLink.hasPermissions(this@WearActivity)
                    PhoneLink.listen(this@WearActivity)
                }
                Scaffold(timeText = { TimeText() }, positionIndicator = { PositionIndicator(list) }, vignette = { Vignette(vignettePosition = VignettePosition.TopAndBottom) }) {
                    ScalingLazyColumn(state = list, modifier = Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 12.dp, vertical = 32.dp)) {
                        liveTrip?.let { t ->
                            item {
                                Chip(onClick = { openLive() }, colors = ChipDefaults.primaryChipColors(backgroundColor = Color(0xFF1F4D33)),
                                    label = { Text(t.headline, maxLines = 2, fontWeight = FontWeight.Bold) },
                                    secondaryLabel = { Text("● " + stringResource(R.string.live_trip) + " · " + t.destination, maxLines = 1) },
                                    modifier = Modifier.fillMaxWidth())
                            }
                        }
                        // Asked for only on a tap: the trip under way from the phone over Bluetooth, no Google services.
                        if (!linkAllowed) item {
                            Chip(onClick = { linkPermission.launch(PhoneLink.permissions().toTypedArray()) },
                                label = { Text(stringResource(R.string.trips_from_phone), maxLines = 1) },
                                secondaryLabel = { Text(stringResource(R.string.trips_from_phone_note), maxLines = 2) },
                                colors = ChipDefaults.secondaryChipColors(),
                                modifier = Modifier.fillMaxWidth())
                        }
                    }
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        // In front, Publit may also start following a trip the background scan could not start (Publit#242).
        linkAllowed = PhoneLink.hasPermissions(this)
        PhoneLink.listen(this)
        // A trip started on the phone opens by itself, once each time the app comes to the front.
        val trip = LiveTripStore.trip(this).value
        if (trip != null && trip.id != autoOpened && System.currentTimeMillis() < trip.end) openLive()
    }

    override fun onStop() {
        super.onStop()
        if (openingLive) openingLive = false else autoOpened = null
    }

    private fun openLive() {
        autoOpened = LiveTripStore.trip(this).value?.id
        openingLive = true
        startActivity(android.content.Intent(this, LiveTripActivity::class.java))
    }

    /** The live trip opened by itself since the app came to the front (as WatchAutoOpen on the Apple Watch). */
    private var autoOpened: String? = null
    private var openingLive = false
}
