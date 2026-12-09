// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import android.app.Activity
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import androidx.core.content.ContextCompat
import androidx.credentials.CredentialManager
import androidx.credentials.CredentialManagerCallback
import androidx.credentials.GetCredentialRequest
import androidx.credentials.GetCredentialResponse
import androidx.credentials.CustomCredential
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialException
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import io.github.elija7580.publit.BuildConfig
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import java.io.IOException
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/** Who is signed in to the Sherlane account on this phone. */
sealed class AuthState {
    object SignedOut : AuthState()
    data class SignedIn(val email: String?) : AuthState()
}

/**
 * The Sherlane account (P6): email and password, Google (Credential Manager), Apple (the web flow through the server's
 * `auth/external/apple/callback`), set and change password, delete the account. Port of the MAUI `AuthService`.
 *
 * Tokens are kept sealed in the Keystore. A refresh is single-flight behind [lock]; a refresh the server refuses (401)
 * signs the phone out. A refresh that cannot reach the server keeps the tokens and fails the call.
 */
object SherlaneAuth {
    private const val PREFS = "publit-sherlane"
    private const val KEY_ACCESS = "sherlaneAccess"
    private const val KEY_REFRESH = "sherlaneRefresh"
    private const val KEY_EMAIL = "sherlaneEmail"
    private const val APPLE_SCHEME = "publit-auth"
    private const val APPLE_HOST = "apple"

    private val _state = MutableStateFlow<AuthState>(AuthState.SignedOut)
    val state: StateFlow<AuthState> = _state.asStateFlow()

    private val lock = Mutex()
    private var prefs: SharedPreferences? = null
    @Volatile private var accessToken: String? = null
    @Volatile private var refreshToken: String? = null
    private var pendingApple: CompletableDeferred<Uri?>? = null

    @Serializable private data class LoginBody(val email: String, val password: String)
    @Serializable private data class RefreshBody(val refreshToken: String)
    @Serializable private data class GoogleBody(val idToken: String)
    @Serializable private data class AppleBody(
        val idToken: String,
        val authorizationCode: String,
        val rawNonce: String,
        val givenName: String? = null,
        val familyName: String? = null,
    )
    @Serializable private data class RegisterBody(val email: String, val password: String, val fullName: String)
    @Serializable private data class ChangePasswordBody(val currentPassword: String, val newPassword: String)
    @Serializable private data class SetPasswordBody(val newPassword: String)
    @Serializable private data class DeleteBody(val password: String? = null)
    @Serializable private data class UserDto(val email: String? = null)
    @Serializable private data class SignInDto(val user: UserDto? = null, val accessToken: String = "", val refreshToken: String = "")
    @Serializable private data class RefreshDto(val accessToken: String = "", val refreshToken: String = "")

    /** Once, at launch, with the app session: restores a signed-in account from the sealed store. */
    fun init(context: Context) {
        val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        prefs = p
        accessToken = p.getString(KEY_ACCESS, null)?.let { SessionCipher.open(it) }
        refreshToken = p.getString(KEY_REFRESH, null)?.let { SessionCipher.open(it) }
        _state.value = if (refreshToken != null) AuthState.SignedIn(p.getString(KEY_EMAIL, null)) else AuthState.SignedOut
        if (refreshToken == null && p.contains(KEY_REFRESH)) clearStored()
    }

    /** The access token for a call, or null when no one is signed in. */
    suspend fun accessTokenOrNull(): String? = accessToken

    /** Email and password. Keeps the phone signed in (the server's remember-me). */
    suspend fun login(email: String, password: String) {
        val reply = signIn("auth/login", mapOf("rememberMe" to "true"), encodeJson(LoginBody(email, password)))
        adopt(reply)
    }

    /** A new account: email, password and the rider's full name ("First Last"). */
    suspend fun register(email: String, password: String, fullName: String) {
        // The server answers {"message":"USER_REGISTERED"} with no session: the rider then signs in, as in the MAUI app.
        apiCall(AppConfig.apiBaseUrl, "POST", "auth/register", emptyMap(), emptyMap(), encodeJson(RegisterBody(email, password, fullName)))
    }

    /** Google (Credential Manager shows the account sheet). Throws when Google is not set up in this build. */
    suspend fun signInWithGoogle(activity: Activity) {
        val idToken = googleIdToken(activity)
        adopt(signIn("auth/external/google", mapOf("rememberMe" to "true"), encodeJson(GoogleBody(idToken))))
    }

    /**
     * The Google ID token from Credential Manager, for the server's audience (the web client id in this build). A closed
     * sheet is [SignInCancelled]; no client id in this build, or a sheet that fails, is a Google [AppProblem].
     */
    internal suspend fun googleIdToken(activity: Activity): String {
        val clientId = BuildConfig.GOOGLE_SERVER_CLIENT_ID.trim()
        if (clientId.isEmpty()) throw AppProblem("GOOGLE_SIGNIN_NOT_CONFIGURED")
        // This build carries no Google Play Services (Publit#226): the Google sheet comes from the system's Credential
        // Manager, which Android has from version 14. An older phone is told so instead of a failed sheet.
        if (android.os.Build.VERSION.SDK_INT < 34) throw AppProblem("GOOGLE_SIGNIN_NEEDS_ANDROID_14")
        val option = GetSignInWithGoogleOption.Builder(clientId).build()
        val request = GetCredentialRequest.Builder().addCredentialOption(option).build()
        val response = try {
            getCredential(activity, request)
        } catch (e: GetCredentialCancellationException) {
            throw SignInCancelled()
        } catch (e: GetCredentialException) {
            throw AppProblem("GOOGLE_TOKEN_INVALID").apply { initCause(e) }
        }
        val credential = response.credential
        if (credential !is CustomCredential || credential.type != GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) {
            throw AppProblem("GOOGLE_TOKEN_INVALID")
        }
        return GoogleIdTokenCredential.createFrom(credential.data).idToken
    }

    /**
     * Sign in with Apple through the browser: Apple posts its answer to the server's callback, which redirects to
     * `publit-auth://apple`, and [handleReturn] completes this call. The state and the nonce are checked on return.
     */
    suspend fun signInWithApple(context: Context) {
        val servicesId = BuildConfig.APPLE_SERVICES_ID.trim()
        if (servicesId.isEmpty()) throw AppProblem("APPLE_SIGNIN_NOT_CONFIGURED")
        val rawNonce = randomBase64Url(32)
        val state = randomBase64Url(16)
        val redirect = AppConfig.apiBaseUrl.trimEnd('/') + "/auth/external/apple/callback"
        val url = "https://appleid.apple.com/auth/authorize?" + listOf(
            "client_id" to servicesId,
            "redirect_uri" to redirect,
            "response_type" to "code id_token",
            "response_mode" to "form_post",
            "scope" to "name email",
            "state" to state,
            "nonce" to sha256Hex(rawNonce),
        ).joinToString("&") { (k, v) -> java.net.URLEncoder.encode(k, "UTF-8") + "=" + java.net.URLEncoder.encode(v, "UTF-8") }

        val back = openAndAwait(context, url) ?: throw SignInCancelled()
        // An answer that was not asked for, or Apple's own error, is a failed Apple sign-in; closing Apple's page is not.
        if (param(back, "state") != state) throw AppProblem("APPLE_TOKEN_INVALID")
        param(back, "error")?.let { throw if (it == "user_cancelled_authorize") SignInCancelled() else AppProblem("APPLE_TOKEN_INVALID") }
        val idToken = param(back, "id_token")?.takeIf { it.isNotBlank() } ?: throw AppProblem("APPLE_TOKEN_INVALID")
        val code = param(back, "code") ?: ""
        adopt(signIn("auth/external/apple", emptyMap(), encodeJson(AppleBody(idToken, code, rawNonce))))
    }

    /** Called by the activity for a `publit-auth://` link. True when it was the way back from Apple. */
    fun handleReturn(uri: Uri): Boolean {
        if (uri.scheme != APPLE_SCHEME || uri.host != APPLE_HOST) return false
        pendingApple?.complete(uri)
        return true
    }

    /** The person came back without finishing in the browser. */
    fun cancelAppleSignIn() {
        pendingApple?.complete(null)
    }

    /** Signs out: the refresh token is revoked on the server on a best effort, and the phone forgets the account. */
    suspend fun logout() {
        val refresh = refreshToken
        if (refresh != null) {
            runCatching { apiCall(AppConfig.apiBaseUrl, "POST", "auth/logout", emptyMap(), emptyMap(), encodeJson(RefreshBody(refresh))) }
        }
        forget()
    }

    /** Deletes the account on the server. A password account gives its password; a Google-only account is not handled yet. */
    suspend fun deleteAccount(password: String?) {
        SherlaneClient.post<DeleteBody, Unit>("auth/delete-account", DeleteBody(password?.ifEmpty { null }))
        forget()
    }

    suspend fun changePassword(currentPassword: String, newPassword: String) {
        SherlaneClient.post<ChangePasswordBody, Unit>("auth/change-password", ChangePasswordBody(currentPassword, newPassword))
    }

    /** For an account made by Google or Apple, which has no password yet. */
    suspend fun setPassword(newPassword: String) {
        SherlaneClient.post<SetPasswordBody, Unit>("auth/set-password", SetPasswordBody(newPassword))
    }

    /**
     * Asked by [SherlaneClient] after a 401. If the token already changed, the new one is used; otherwise the refresh
     * token is spent once. True when a fresh access token is ready. A refusal signs out; a network failure does not.
     */
    internal suspend fun refreshAfterRejection(rejected: String?): Boolean = lock.withLock {
        val current = accessToken
        if (current != null && current != rejected) return@withLock true
        val refresh = refreshToken ?: return@withLock false
        try {
            val reply = decodeJson<RefreshDto>(
                apiCall(AppConfig.apiBaseUrl, "POST", "auth/refresh", emptyMap(), emptyMap(), encodeJson(RefreshBody(refresh)))
            )
            if (reply.accessToken.isEmpty() || reply.refreshToken.isEmpty()) return@withLock false
            store(reply.accessToken, reply.refreshToken, prefs?.getString(KEY_EMAIL, null))
            true
        } catch (e: ApiProblem) {
            if (e.status == 401 || e.status == 403) forget()
            false
        } catch (e: IOException) {
            false
        }
    }

    // Helpers

    private suspend fun signIn(path: String, query: Map<String, String>, json: String): SignInDto =
        decodeJson(apiCall(AppConfig.apiBaseUrl, "POST", path, query, emptyMap(), json))

    private fun adopt(reply: SignInDto) {
        if (reply.accessToken.isEmpty() || reply.refreshToken.isEmpty()) throw ApiProblem(503, "SERVER_UNAVAILABLE", "The server sent no session.")
        val email = reply.user?.email
        store(reply.accessToken, reply.refreshToken, email)
    }

    private fun store(access: String, refresh: String, email: String?) {
        accessToken = access
        refreshToken = refresh
        prefs?.edit()?.apply {
            SessionCipher.seal(access)?.let { putString(KEY_ACCESS, it) }
            SessionCipher.seal(refresh)?.let { putString(KEY_REFRESH, it) }
            if (email != null) putString(KEY_EMAIL, email)
        }?.apply()
        _state.value = AuthState.SignedIn(email ?: prefs?.getString(KEY_EMAIL, null))
    }

    /** Forgets the account on this phone. Not locked: callers may hold [lock] (see [refreshAfterRejection]). */
    private fun forget() {
        accessToken = null
        refreshToken = null
        clearStored()
        _state.value = AuthState.SignedOut
    }

    private fun clearStored() {
        prefs?.edit()?.remove(KEY_ACCESS)?.remove(KEY_REFRESH)?.remove(KEY_EMAIL)?.apply()
    }

    /** The Credential Manager call as a suspend function (the callback form, which every androidx.credentials version has). */
    private suspend fun getCredential(activity: Activity, request: GetCredentialRequest): GetCredentialResponse =
        suspendCancellableCoroutine { cont ->
            val signal = android.os.CancellationSignal()
            CredentialManager.create(activity).getCredentialAsync(
                activity,
                request,
                signal,
                ContextCompat.getMainExecutor(activity),
                object : CredentialManagerCallback<GetCredentialResponse, GetCredentialException> {
                    override fun onResult(result: GetCredentialResponse) {
                        cont.resume(result)
                    }

                    override fun onError(e: GetCredentialException) {
                        cont.resumeWithException(e)
                    }
                },
            )
            cont.invokeOnCancellation { signal.cancel() }
        }

    /** Opens the browser and waits for [handleReturn]. Null when the person came back without finishing. */
    private suspend fun openAndAwait(context: Context, url: String): Uri? {
        pendingApple?.complete(null)
        val deferred = CompletableDeferred<Uri?>()
        pendingApple = deferred
        try {
            context.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, Uri.parse(url))
                .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK))
            return deferred.await()
        } catch (e: android.content.ActivityNotFoundException) {
            throw AppProblem("APPLE_TOKEN_INVALID").apply { initCause(e) }
        } finally {
            if (pendingApple === deferred) pendingApple = null
        }
    }

    /** A value from the callback: the query, else the fragment (Apple's form post may come either way). */
    private fun param(uri: Uri, name: String): String? =
        uri.getQueryParameter(name) ?: uri.encodedFragment?.let { Uri.parse("?$it").getQueryParameter(name) }

    private fun randomBase64Url(bytes: Int): String {
        val b = ByteArray(bytes).also { SecureRandom().nextBytes(it) }
        return Base64.getUrlEncoder().withoutPadding().encodeToString(b)
    }

    /** Lowercase hex SHA-256 of the raw nonce, the form Apple puts into the identity token (see the server's AppleSignInRequest). */
    private fun sha256Hex(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.toByteArray()).joinToString("") { "%02x".format(it) }
}
