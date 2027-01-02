// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.location

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import io.github.elija7580.publit.data.MotionClassifier
import io.github.elija7580.publit.data.MotionSample
import java.time.Instant
import kotlin.math.sqrt

/** Permission-free sensors on the running trip's foreground service. No samples leave memory. */
class RideMotion(context: Context) : SensorEventListener {
    private val manager = context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
    private val sensor = manager?.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)
        ?: manager?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
    private var running = false
    private val magnitudes = ArrayList<Double>(30)
    private var gravity: DoubleArray? = null
    private var lastTimestamp = 0L
    private val history = ArrayList<MotionSample>()
    val samples: List<MotionSample> get() = history

    fun start() {
        if (running || sensor == null) return
        running = manager?.registerListener(this, sensor, 100_000) == true // 10 Hz
    }

    fun stop(reset: Boolean = false) {
        if (running) manager?.unregisterListener(this)
        running = false
        gravity = null
        lastTimestamp = 0
        magnitudes.clear()
        if (reset) history.clear()
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    override fun onSensorChanged(event: SensorEvent) {
        if (!running || event.timestamp - lastTimestamp < 90_000_000L) return
        lastTimestamp = event.timestamp
        val values = event.values
        // Some devices provide only acceleration including gravity. Remove its slow component.
        val g = if (event.sensor.type == Sensor.TYPE_ACCELEROMETER)
            gravity ?: DoubleArray(3) { values[it].toDouble() }.also { gravity = it } else null
        var sum = 0.0
        for (i in 0..2) {
            var a = values[i].toDouble()
            if (g != null) {
                g[i] += 0.1 * (a - g[i])
                a -= g[i]
            }
            sum += a * a
        }
        magnitudes += sqrt(sum) / SensorManager.GRAVITY_EARTH
        if (magnitudes.size < 30) return
        val now = Instant.now()
        history += MotionSample(now, MotionClassifier.state(MotionClassifier.vibration(magnitudes)))
        magnitudes.clear()
        history.removeAll { it.time < now.minusSeconds(30 * 60L) }
    }
}
