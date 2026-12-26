package io.github.elija7580.publit.notify

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.view.accessibility.AccessibilityManager
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.GuideCueSpeaker

/** A cue may wait for TTS initialization. Only the newest cue can start or release audio focus. */
internal class GuideUtterances {
    data class Cue(val id: String, val text: String)
    private var next = 0L
    private var pending: Cue? = null
    var active: Cue? = null
        private set

    fun queue(text: String) { pending = Cue("guide${++next}", text) }

    fun start(screenReaderRunning: Boolean): Cue? {
        val cue = pending ?: return null
        pending = null
        if (GuideCueSpeaker.choose(screenReaderRunning, true) != GuideCueSpeaker.GUIDE_VOICE) return null
        active = cue
        return cue
    }

    fun stop() { pending = null; active = null }
}

/** Main-thread owner of TTS and transient navigation focus, only while the live guide is open. */
object GuideVoice {
    private val main = Handler(Looper.getMainLooper())
    private var tts: TextToSpeech? = null
    private var ready = false
    private val cues = GuideUtterances()
    private var focus: AudioFocusRequest? = null
    private var audio: AudioManager? = null
    private var accessibility: AccessibilityManager? = null
    private val readerChanged = AccessibilityManager.TouchExplorationStateChangeListener { enabled -> if (enabled) stop() }
    private val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build()

    fun say(ctx: Context, text: String) {
        val app = ctx.applicationContext
        if (accessibility == null) {
            accessibility = app.getSystemService(AccessibilityManager::class.java)
            accessibility?.addTouchExplorationStateChangeListener(readerChanged)
        }
        // Also checked for the two manual voice toggles and after asynchronous initialization.
        if (accessibility?.isTouchExplorationEnabled == true) { stop(); return }
        audio = app.getSystemService(AudioManager::class.java)
        cues.queue(text)
        if (ready) { speak(); return }
        if (tts != null) return
        tts = TextToSpeech(app) { status ->
            main.post {
                val engine = tts ?: return@post
                if (status != TextToSpeech.SUCCESS) { shutdown(); return@post }
                engine.setAudioAttributes(attributes)
                engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(id: String?) = Unit
                    override fun onDone(id: String?) = finished(id)
                    override fun onError(id: String?) = finished(id)
                    override fun onStop(id: String?, interrupted: Boolean) = finished(id)
                })
                ready = true
                speak()
            }
        }
    }

    private fun speak() {
        val engine = tts ?: return
        val cue = cues.start(accessibility?.isTouchExplorationEnabled == true) ?: return
        if (focus == null) {
            val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                .setAudioAttributes(attributes)
                .setOnAudioFocusChangeListener({ change -> if (change < 0) stop() }, main)
                .build()
            if (audio?.requestAudioFocus(request) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) { stop(); return }
            focus = request
        }
        engine.language = L10n.locale
        if (engine.speak(cue.text, TextToSpeech.QUEUE_FLUSH, null, cue.id) != TextToSpeech.SUCCESS) stop()
    }

    private fun finished(id: String?) {
        main.post { if (id != null && id == cues.active?.id) release() }
    }

    private fun release() {
        cues.stop()
        focus?.let { audio?.abandonAudioFocusRequest(it) }
        focus = null
        accessibility?.removeTouchExplorationStateChangeListener(readerChanged)
        accessibility = null
    }

    fun stop() { release(); tts?.stop() }
    fun shutdown() { stop(); tts?.shutdown(); tts = null; ready = false }
}
