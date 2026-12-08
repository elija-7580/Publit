// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import android.app.Activity
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.ContextCompat
import androidx.credentials.CredentialManager
import androidx.credentials.CredentialManagerCallback
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.GetCredentialResponse
import androidx.credentials.exceptions.GetCredentialException
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import io.github.elija7580.publit.BuildConfig
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiProblem
import io.github.elija7580.publit.data.SherlaneClient
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.serialization.Serializable
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/** `TravellerType` of the server. Kept by name, as the server reads it. */
@Serializable
enum class TravellerType { Adult, Child, Infant, Senior, Youth }

/** `UserResponse`: the signed-in account and which sign-ins are linked to it. */
@Serializable
data class ProfileDto(
    val id: String = "",
    val email: String = "",
    val fullName: String? = null,
    val hasPassword: Boolean = false,
    val hasGoogle: Boolean = false,
    val hasApple: Boolean = false,
)

/** `SavedTravellerResponse`. [bornOn] is the server's calendar date (yyyy-MM-dd) or null. */
@Serializable
data class SavedTravellerDto(
    val id: Int = 0,
    val givenName: String = "",
    val familyName: String = "",
    val bornOn: String? = null,
    val type: TravellerType = TravellerType.Adult,
)

/** `CreateSavedTravellerRequest` (a PUT sends the same body and replaces the whole traveller). */
@Serializable
data class TravellerBody(
    val givenName: String,
    val familyName: String,
    val bornOn: String? = null,
    val type: TravellerType,
)

@Serializable
private data class UpdateProfileBody(val fullName: String? = null, val email: String? = null)

@Serializable
private data class GoogleIdBody(val idToken: String)

/**
 * The account's profile and saved travellers (Sherlane `profile`, `profile/travellers`), and the Google link. [current] is
 * the profile last read; the header and the rows of Profile read it. Calls carry the bearer token through [SherlaneClient].
 */
object ProfileApi {
    var current: ProfileDto? by mutableStateOf<ProfileDto?>(null)
        private set

    /** Reads the profile and keeps it as [current]. */
    suspend fun refresh(): ProfileDto {
        val p = SherlaneClient.get<ProfileDto>("profile")
        current = p
        return p
    }

    /** Forgets the profile (sign-out). */
    fun clear() {
        current = null
    }

    /** Saves the full name and email, then reads the profile again so the header shows what the server kept. */
    suspend fun save(fullName: String?, email: String?) {
        SherlaneClient.put<UpdateProfileBody, Unit>("profile", UpdateProfileBody(fullName, email))
        refresh()
    }

    suspend fun travellers(): List<SavedTravellerDto> = SherlaneClient.get<List<SavedTravellerDto>>("profile/travellers")

    suspend fun addTraveller(body: TravellerBody): SavedTravellerDto =
        SherlaneClient.post<TravellerBody, SavedTravellerDto>("profile/travellers", body)

    suspend fun updateTraveller(id: Int, body: TravellerBody): SavedTravellerDto =
        SherlaneClient.put<TravellerBody, SavedTravellerDto>("profile/travellers/$id", body)

    suspend fun deleteTraveller(id: Int) {
        SherlaneClient.delete<Unit>("profile/travellers/$id")
    }

    /** Links the Google account the person picks (`auth/external/google/link`). */
    suspend fun linkGoogle(activity: Activity) {
        val idToken = googleIdToken(activity)
        SherlaneClient.post<GoogleIdBody, Unit>("auth/external/google/link", GoogleIdBody(idToken))
        refresh()
    }

    /** Removes the Google link (`DELETE auth/external/google`). */
    suspend fun unlinkGoogle() {
        SherlaneClient.delete<Unit>("auth/external/google")
        refresh()
    }

    /** Removes the Apple link (`DELETE auth/external/apple`). */
    suspend fun unlinkApple() {
        SherlaneClient.delete<Unit>("auth/external/apple")
        refresh()
    }

    /** The Google ID token from Credential Manager, for the server's audience (the web client id in this build). */
    private suspend fun googleIdToken(activity: Activity): String {
        val clientId = BuildConfig.GOOGLE_SERVER_CLIENT_ID.trim()
        check(clientId.isNotEmpty()) { "Google sign-in is not configured in this build" }
        val option = GetSignInWithGoogleOption.Builder(clientId).build()
        val request = GetCredentialRequest.Builder().addCredentialOption(option).build()
        val response: GetCredentialResponse = suspendCancellableCoroutine { cont ->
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
        val credential = response.credential
        if (credential !is CustomCredential || credential.type != GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) {
            throw IllegalStateException("Unexpected Google credential")
        }
        return GoogleIdTokenCredential.createFrom(credential.data).idToken
    }
}

/** The text a rider sees for a failed account call: the server's title, else its code, else a plain line. */
fun profileProblemText(e: Throwable): String = when (e) {
    is ApiProblem -> e.title ?: e.code ?: L10n.t("The account could not be reached.")
    else -> e.message ?: L10n.t("The account could not be reached.")
}
