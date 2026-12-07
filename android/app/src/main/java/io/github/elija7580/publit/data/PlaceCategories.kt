package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.L10n

/** "Find nearby" on the map (PlaceCategory on iOS): one tap shows every restaurant, pharmacy or charger in view. */
enum class PlaceCategory(val word: String, val colorHex: String, private val titleKey: String, val filters: List<String>) {
    RESTAURANT("restaurant", "FF9500", "Restaurants", listOf("[\"amenity\"=\"restaurant\"]")),
    CAFE("cafe", "A2845E", "Cafés", listOf("[\"amenity\"=\"cafe\"]")),
    BAKERY("bakery", "FF9500", "Bakeries", listOf("[\"shop\"=\"bakery\"]")),
    SUPERMARKET("foodmarket", "E6A700", "Supermarkets", listOf("[\"shop\"=\"supermarket\"]")),
    STORE("store", "E6A700", "Shops", listOf("[\"shop\"][\"shop\"!~\"^(supermarket|bakery|vacant)$\"][\"name\"]")),
    PHARMACY("pharmacy", "FF3B30", "Pharmacies", listOf("[\"amenity\"=\"pharmacy\"]")),
    HOSPITAL("hospital", "FF3B30", "Hospitals", listOf("[\"amenity\"=\"hospital\"]")),
    HOTEL("hotel", "AF52DE", "Hotels", listOf("[\"tourism\"=\"hotel\"]")),
    ATM("atm", "30B05A", "ATMs", listOf("[\"amenity\"=\"atm\"]", "[\"amenity\"=\"bank\"][\"atm\"=\"yes\"]")),
    PARKING("parking", "0A84FF", "Parking", listOf("[\"amenity\"=\"parking\"][\"access\"!~\"^(private|no)$\"]")),
    EV_CHARGER("evcharger", "34C759", "EV chargers", listOf("[\"amenity\"=\"charging_station\"]")),
    GAS_STATION("gasstation", "0A84FF", "Petrol stations", listOf("[\"amenity\"=\"fuel\"]")),
    RESTROOM("restroom", "8E8E93", "Toilets", listOf("[\"amenity\"=\"toilets\"]")),
    MUSEUM("museum", "FF2D55", "Museums", listOf("[\"tourism\"=\"museum\"]")),
    PARK("park", "34C759", "Parks", listOf("[\"leisure\"=\"park\"][\"name\"]")),
    NIGHTLIFE("nightlife", "AF52DE", "Bars", listOf("[\"amenity\"~\"^(bar|pub|nightclub)$\"]"));

    val title: String get() = L10n.t(titleKey)

    companion object {
        /** Typed words that mean a category ("Apotheken", "pharmacies"), so they find all of them around. */
        fun matching(text: String): PlaceCategory? {
            val t = text.trim().lowercase()
            if (t.length < 3) return null
            return entries.firstOrNull { c -> val ti = c.title.lowercase(); ti == t || c.word == t || (ti.startsWith(t) && t.length >= 5) }
        }
    }
}
