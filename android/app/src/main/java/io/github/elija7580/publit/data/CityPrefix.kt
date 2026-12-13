// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

/**
 * The town in front of every stop name of a trip, left out where the whole trip stays there (iOS CityPrefix):
 * Austrian feeds name stops "Wien Kagran", "Wien Alte Donau", and inside Vienna the "Wien" on every line said
 * nothing (feedback 2026-12-12). A trip between towns keeps the full names, and a name that would be left as
 * only "Hbf" or "Bahnhof" keeps its town.
 */
object CityPrefix {
    val generic = setOf("hbf", "hauptbahnhof", "bahnhof", "bf", "bhf", "station", "centrale", "centraal",
        "central", "gare", "nord", "süd", "ost", "west", "mitte", "zentrum", "ort")
    /** First words of two-word towns that are no town alone ("Bad Vöslau" and "Bad Ischl" share no town). */
    val leadWords = setOf("bad", "sankt", "san", "santa", "santo", "saint", "sainte", "neu", "groß", "klein", "markt", "maria")

    /** The town all names start with, at most two words ("Wien", "Bad Vöslau"); null where they share none. */
    fun common(names: List<String>): String? {
        val all = names.filter { it.isNotEmpty() }.distinct()
        if (all.size < 2) return null
        val words = all.first().split(" ").filter { it.isNotEmpty() }
        var best: String? = null
        for (count in 1..minOf(2, maxOf(1, words.size - 1))) {
            val prefix = words.take(count).joinToString(" ").removeSuffix(",")
            // "St." alone is not a town; very short words are not either.
            if (prefix.length < 3 || prefix.endsWith(".") || prefix.lowercase() in leadWords) continue
            if (!all.all { starts(it, prefix) }) break
            best = prefix
        }
        return best
    }

    /**
     * The town most stops around you share (wish 74, Wiesbaden: every stop on the board started "Wiesbaden …"
     * and the part that tells them apart came last; iOS CityPrefix.dominant). At least two stops and more than
     * half of them must start with it; stops in another town keep their full names.
     */
    fun dominant(names: List<String>): String? {
        val all = names.filter { it.isNotEmpty() }.distinct()
        if (all.size < 2) return null
        common(all)?.let { return it }
        var best: String? = null
        var bestCount = 0
        val tried = HashSet<String>()
        for (name in all) {
            val words = name.split(" ").filter { it.isNotEmpty() }
            for (count in 1..minOf(2, maxOf(1, words.size - 1))) {
                val prefix = words.take(count).joinToString(" ").removeSuffix(",")
                if (prefix.length < 3 || prefix.endsWith(".") || prefix.lowercase() in leadWords || !tried.add(prefix)) continue
                val n = all.count { starts(it, prefix) }
                if (n >= 2 && n * 2 > all.size && (n > bestCount || (n == bestCount && prefix.length > (best?.length ?: 0)))) {
                    best = prefix; bestCount = n
                }
            }
        }
        return best
    }

    /** The stops of a trip's rides (walks start and end at addresses, which do not count). */
    fun common(it: Itinerary): String? = common(it.legs.filter { l -> l.isTransit }.flatMap { l -> l.allStops.map { p -> p.name } })

    /** "Wien Kagran" → "Kagran" with "Wien"; the name itself where it does not start with it or too little is left. */
    fun short(name: String, prefix: String?): String {
        if (prefix == null || !starts(name, prefix)) return name
        val rest = name.substring(prefix.length).trimStart(' ', ',')
        if (rest.length < 3 || rest.lowercase() in generic) return name
        return rest
    }

    private fun starts(name: String, prefix: String): Boolean =
        name.length > prefix.length && name.startsWith(prefix) && (name[prefix.length] == ' ' || name[prefix.length] == ',')
}
