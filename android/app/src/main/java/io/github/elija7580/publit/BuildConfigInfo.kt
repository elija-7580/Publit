package io.github.elija7580.publit

/** App identity for requests: an identifying User-Agent with a contact, for the outside services that ask for one. */
object BuildConfigInfo {
    const val CONTACT = "https://github.com/elija-7580/Publit"
    @Volatile var version: String = "0.7.0"
    val userAgent: String get() = "Publit/$version (Android; +$CONTACT)"
}
