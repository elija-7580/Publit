package io.github.elija7580.publit.data

import java.text.NumberFormat
import java.util.Currency

/** An amount in its own currency, in the app's language (the Sherlane prices). */
object Fares {
    fun format(amount: Double, currency: String): String = runCatching {
        NumberFormat.getCurrencyInstance(io.github.elija7580.publit.core.L10n.locale).apply { this.currency = Currency.getInstance(currency) }.format(amount)
    }.getOrDefault("$amount $currency")
}
