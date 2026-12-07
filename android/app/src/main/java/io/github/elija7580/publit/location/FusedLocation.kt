// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.location

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.os.Looper
import androidx.core.content.ContextCompat
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.location.LocationAvailability
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority

/**
 * Google's fused location provider (Play services location). Returns null when Play services are missing or not
 * working, or when no location permission is granted: the platform GPS and network providers then do the work alone.
 */
object FusedLocation {
    private const val SOURCE = "fused"

    /**
     * Starts updates. [offer] receives each fix (or null when the provider reports no location is available) with the
     * source name. The returned function stops the updates.
     */
    fun start(context: Context, precise: Boolean, offer: (Location?, String) -> Unit): (() -> Unit)? {
        val granted = ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        if (!granted) return null
        if (GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(context) != ConnectionResult.SUCCESS) return null

        val client = runCatching { LocationServices.getFusedLocationProviderClient(context) }.getOrNull() ?: return null
        val priority = if (precise) Priority.PRIORITY_HIGH_ACCURACY else Priority.PRIORITY_BALANCED_POWER_ACCURACY
        val request = LocationRequest.Builder(priority, 5_000L)
            .setMinUpdateIntervalMillis(2_000L)
            .build()
        val callback = object : LocationCallback() {
            override fun onLocationResult(result: LocationResult) {
                result.lastLocation?.let { offer(it, SOURCE) }
            }

            override fun onLocationAvailability(availability: LocationAvailability) {
                if (!availability.isLocationAvailable) offer(null, SOURCE)
            }
        }
        return try {
            client.requestLocationUpdates(request, callback, Looper.getMainLooper())
            // A last known fix at once, so the first screen is not empty while the first update is awaited.
            client.lastLocation.addOnSuccessListener { location -> location?.let { offer(it, SOURCE) } }
            val stop: () -> Unit = { client.removeLocationUpdates(callback) }
            stop
        } catch (e: SecurityException) {
            null
        }
    }
}
