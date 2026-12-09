package io.github.elija7580.publit.data

/**
 * Supporting Publit (Support on iOS, same product IDs): monthly support first, one-time tips below.
 * Nothing is unlocked; prices come from Google Play.
 */
object Support {
    const val PREFIX = "io.github.elija7580.publit.support"
    val monthlyCents = listOf(150, 300, 500, 1000, 2000, 5000)
    val oneTimeCents = listOf(300, 500, 1000, 2000, 5000)
    const val SUGGESTED_MONTHLY_CENTS = 300

    fun monthlyId(cents: Int) = "$PREFIX.monthly.$cents"
    fun oneTimeId(cents: Int) = "$PREFIX.tip.$cents"
    val monthlyIds get() = monthlyCents.map(::monthlyId)
    val oneTimeIds get() = oneTimeCents.map(::oneTimeId)

    enum class Kind { MONTHLY, ONE_TIME }

    fun parse(id: String): Pair<Kind, Int>? {
        if (!id.startsWith("$PREFIX.")) return null
        val parts = id.removePrefix("$PREFIX.").split(".")
        val cents = parts.getOrNull(1)?.toIntOrNull() ?: return null
        if (parts.size != 2) return null
        return when {
            parts[0] == "monthly" && cents in monthlyCents -> Kind.MONTHLY to cents
            parts[0] == "tip" && cents in oneTimeCents -> Kind.ONE_TIME to cents
            else -> null
        }
    }

    fun <T> sorted(items: List<T>, id: (T) -> String, kind: Kind): List<T> =
        items.mapNotNull { item -> parse(id(item))?.takeIf { it.first == kind }?.let { item to it.second } }.sortedBy { it.second }.map { it.first }
}
