package io.github.elija7580.publit.tickets

/** A logo Publit can offer for a ticket's operator. */
data class LogoCandidate(val url: String, val title: String, val credit: String, val wikimedia: Boolean)

/**
 * Operator logos. Publit no longer asks Wikidata, Wikimedia Commons or a favicon service for them: the app calls no
 * outside server (owner's rule, 2026-12-07). No suggestions are made and no logo is downloaded; a logo the rider picks
 * from the device is kept as before.
 */
object OperatorLogos {
    suspend fun lookup(name: String, language: String): List<LogoCandidate> = emptyList()

    suspend fun download(url: String): ByteArray? = null
}
