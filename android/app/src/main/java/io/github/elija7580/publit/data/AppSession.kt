// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import android.content.Context
import android.content.SharedPreferences
import android.util.Log
import com.google.android.play.core.integrity.IntegrityManagerFactory
import com.google.android.play.core.integrity.IntegrityTokenRequest
import io.github.elija7580.publit.BuildConfig
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.tasks.await
import kotlinx.serialization.Serializable
import java.util.UUID

/**
 * The app session (P3): proof that this is the app, from Play Integrity, for every call to the map (`X-App-Session`) and
 * for the map's web ticket. Port of the MAUI `AppSessionService`.
 *
 * Flow: `GET app/session/nonce`, a Play Integrity token that carries that nonce, `POST app/session` (the server checks
 * the token and answers a 24-hour session). The session is kept sealed in the Keystore and renewed five minutes before
 * it ends. Play Integrity is the classic API: the server checks the nonce in the verdict (`requestDetails.nonce`), and
 * the standard API's request hash is not checked there.
 *
 * A session that is refused or missing gives an [ApiProblem] or an IOException, never a guessed token.
 */
object AppSession {
    private const val TAG = "AppSession"
    private const val PREFS = "publit-sherlane"
    private const val KEY_TOKEN = "appSession"
    private const val KEY_EXPIRES = "appSessionExpires"
    private const val KEY_INSTALL = "installId"
    private const val RENEW_BEFORE_MS = 5 * 60_000L

    private val lock = Mutex()
    private var appContext: Context? = null
    private var prefs: SharedPreferences? = null

    @Volatile private var token: String? = null
    @Volatile private var expiresAtMs: Long = 0L

    @Serializable private data class NonceDto(val nonce: String = "")
    @Serializable private data class SessionRequest(
        val platform: String,
        val installId: String,
        val nonce: String,
        val integrityToken: String? = null,
    )
    @Serializable private data class SessionDto(val accessToken: String = "", val expiresInSeconds: Int = 0)
    @Serializable private data class TicketDto(val ticket: String = "")

    /** Once, at launch: where the sealed session is kept. Until then nothing is sent. */
    fun init(context: Context) {
        appContext = context.applicationContext
        val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        prefs = p
        if (token == null) {
            val sealed = p.getString(KEY_TOKEN, null)
            val opened = sealed?.let { SessionCipher.open(it) }
            if (opened != null) {
                token = opened
                expiresAtMs = p.getLong(KEY_EXPIRES, 0L)
            } else if (sealed != null) {
                p.edit().remove(KEY_TOKEN).remove(KEY_EXPIRES).apply()
            }
        }
    }

    /** A session that is good for at least the next five minutes; a new one is made when needed. */
    suspend fun token(): String = lock.withLock {
        val current = token
        if (current != null && System.currentTimeMillis() < expiresAtMs - RENEW_BEFORE_MS) return@withLock current
        createSession()
    }

    /** Drops the session (after the server refused it). The next [token] makes a new one. */
    suspend fun invalidate() {
        lock.withLock {
            token = null
            expiresAtMs = 0L
            prefs?.edit()?.remove(KEY_TOKEN)?.remove(KEY_EXPIRES)?.apply()
        }
    }

    /** A one-use, sixty-second ticket for the map's web view (`app/session/web?ticket=…` sets the `gt_app` cookie). */
    suspend fun webTicket(): String = retryOnAppSessionRefusal(
        session = { token() },
        invalidate = { invalidate() },
        call = { session ->
            val bytes = apiCall(AppConfig.mapBaseUrl, "POST", "app/session/web-ticket", emptyMap(),
                mapOf(HEADER to session), null)
            decodeJson<TicketDto>(bytes).ticket.ifEmpty { throw ApiProblem(503, "SERVER_UNAVAILABLE", "No web ticket.") }
        },
    )

    /** Called with [lock] held. */
    private suspend fun createSession(): String {
        val context = appContext ?: throw IllegalStateException("AppSession.init was not called")
        val nonceBytes = apiCall(AppConfig.mapBaseUrl, "GET", "app/session/nonce", emptyMap(), emptyMap(), null)
        val nonce = decodeJson<NonceDto>(nonceBytes).nonce.ifEmpty { throw ApiProblem(503, "SERVER_UNAVAILABLE", "No nonce.") }
        val integrity = playIntegrityToken(context, nonce)
        val body = encodeJson(SessionRequest("android", installId(context), nonce, integrity))
        val reply = decodeJson<SessionDto>(
            apiCall(AppConfig.mapBaseUrl, "POST", "app/session", emptyMap(), emptyMap(), body)
        )
        if (reply.accessToken.isEmpty() || reply.expiresInSeconds <= 0) {
            throw ApiProblem(503, "SERVER_UNAVAILABLE", "The server sent no usable session.")
        }
        val expires = System.currentTimeMillis() + reply.expiresInSeconds * 1000L
        token = reply.accessToken
        expiresAtMs = expires
        prefs?.edit()
            ?.putString(KEY_TOKEN, SessionCipher.seal(reply.accessToken))
            ?.putLong(KEY_EXPIRES, expires)
            ?.apply()
        return reply.accessToken
    }

    /**
     * The Play Integrity token for [nonce], or null when Play cannot give one (not installed from Play, no Play services).
     * Null is sent as it is: the server decides what a session without a verdict may do.
     */
    private suspend fun playIntegrityToken(context: Context, nonce: String): String? = try {
        val manager = IntegrityManagerFactory.create(context)
        val builder = IntegrityTokenRequest.builder().setNonce(nonce)
        if (BuildConfig.PLAY_CLOUD_PROJECT_NUMBER != 0L) builder.setCloudProjectNumber(BuildConfig.PLAY_CLOUD_PROJECT_NUMBER)
        manager.requestIntegrityToken(builder.build()).await().token().takeIf { it.isNotBlank() }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        Log.w(TAG, "Play Integrity gave no token (${e.javaClass.simpleName})")
        null
    }

    /** A random id for this install (8 to 64 characters, the server's rule). Only a hash of it is logged there. */
    private fun installId(context: Context): String {
        val p = prefs ?: context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        p.getString(KEY_INSTALL, null)?.let { return it }
        val fresh = UUID.randomUUID().toString()
        p.edit().putString(KEY_INSTALL, fresh).apply()
        return fresh
    }

    private const val HEADER = "X-App-Session"
}
