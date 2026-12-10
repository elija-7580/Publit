// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

/**
 * The map's colours by kind of transport, and the stop symbols, as TransitGraph's own map page draws them
 * (`wwwroot/route-colors.js` and `wwwroot/map/map-layers.js`). The one place the station map's vehicle dots, stop
 * symbols and bike and scooter docks read their colours from (09.12.2026). Keys are the server's route type names
 * (`Tram`, `Train`, `Bus` …, the `RouteType` enum), compared without case. Colours are hex without '#', upper case.
 * No Android types here: the JVM tests read it directly.
 */
object MapPalette {

    /** A fill colour and the text colour that sits on it (4.5 : 1 on the server's palette). */
    data class Swatch(val fill: String, val text: String)

    private const val WHITE = "FFFFFF"
    private const val DARK = "111111"

    private val byType: Map<String, Swatch> = mapOf(
        "tram" to Swatch("3070A1", WHITE),
        "subway" to Swatch("D1234F", WHITE),
        "train" to Swatch("9A112F", WHITE),
        "bus" to Swatch("126400", WHITE),
        "ferry" to Swatch("640959", WHITE),
        "cabletram" to Swatch("2E2E2E", WHITE),
        "cablecar" to Swatch("2E2E2E", WHITE),
        "funicular" to Swatch("2E2E2E", WHITE),
        "trolleybus" to Swatch("3FA535", DARK),
        "monorail" to Swatch("F07C8C", DARK),
        "bicycle" to Swatch("00A878", DARK),
        "scooter" to Swatch("006B4F", WHITE),
        "airplane" to Swatch("C66804", DARK),
    )

    /** A route type the palette does not know. */
    val DEFAULT = Swatch("888888", DARK)

    /**
     * A vehicle whose kind is unknown: a grey-blue unlike the palette's default, so a gap in the data reads as
     * "unknown" rather than as one of the kinds. Its line number stays white, as on every vehicle dot.
     */
    val UNKNOWN_VEHICLE = Swatch("A8B0BC", WHITE)

    /** The colour of a route type; [DEFAULT] for one the palette does not know (or none). */
    fun swatch(routeType: String?): Swatch = byType[key(routeType)] ?: DEFAULT

    fun isKnown(routeType: String?): Boolean = key(routeType) in byType

    /** A live vehicle's dot: its route type's colour, [UNKNOWN_VEHICLE] when the type is unknown. */
    fun vehicle(routeType: String?): Swatch = byType[key(routeType)] ?: UNKNOWN_VEHICLE

    /** An aircraft: a smaller dot with no line number (the server's "Airplane", or "Air"). */
    fun isAir(routeType: String?): Boolean = key(routeType) in setOf("airplane", "air")

    private fun key(routeType: String?): String = routeType?.trim()?.lowercase().orEmpty()

    /**
     * The server's route type for one of the app's mode names, for a vehicle that came without one. The app's modes
     * lose a little (a cable tram is a "TRAM"), so the route type the answer gave always comes first.
     */
    fun routeTypeOfMode(mode: String): String? = when (mode) {
        "TRAM" -> "Tram"
        "CABLETRAM" -> "CableTram"
        "SUBWAY" -> "Subway"
        "BUS", "COACH", "FLEX" -> "Bus"
        "FERRY" -> "Ferry"
        "CABLE_CAR", "AERIAL_LIFT", "AREAL_LIFT" -> "CableCar"
        "FUNICULAR" -> "Funicular"
        "TROLLEYBUS" -> "Trolleybus"
        "MONORAIL" -> "Monorail"
        "AIRPLANE" -> "Airplane"
        "BIKE", "BICYCLE" -> "Bicycle"
        "SCOOTER" -> "Scooter"
        "RAIL", "SUBURBAN", "METRO", "HIGHSPEED_RAIL", "LONG_DISTANCE", "NIGHT_RAIL", "REGIONAL_FAST_RAIL", "REGIONAL_RAIL" -> "Train"
        else -> null
    }

    // --- Stops ----------------------------------------------------------------------------------------------------

    /**
     * The stop symbol families, in the order a stop with several shows them side by side: the server's ranking
     * (`RouteTypeRanking`: airplane, the train kinds, ferry, tram, trolleybus and bus). Each family is drawn in the
     * colour of [routeType].
     */
    enum class StopFamily(val id: String, val routeType: String) {
        PLANE("plane", "Airplane"),
        TRAIN("train", "Train"),
        /** Its own symbol since 10.12.2026 (the map page draws a funicular as a train). */
        FUNICULAR("funicular", "Funicular"),
        FERRY("ferry", "Ferry"),
        TRAM("tram", "Tram"),
        BUS("bus", "Bus");

        val swatch: Swatch get() = swatch(routeType)
    }

    /**
     * The family of a route type. Train covers subway, monorail and the cable kinds; a funicular is its own (10.12.2026); bus covers trolleybus.
     * Anything else (bicycle, scooter, an unknown type) is drawn as a bus stop, as on the map page.
     */
    fun family(routeType: String): StopFamily = when (key(routeType)) {
        "airplane", "air" -> StopFamily.PLANE
        "train", "subway", "cabletram", "cablecar", "monorail" -> StopFamily.TRAIN
        "funicular" -> StopFamily.FUNICULAR
        "ferry" -> StopFamily.FERRY
        "tram" -> StopFamily.TRAM
        else -> StopFamily.BUS
    }

    /**
     * A stop's symbols: one per family of its route types, ranked (a train and bus stop shows the train first). An
     * airport is a plane whatever its routes (it has none of its own). No route type at all is a bus stop.
     */
    fun stopFamilies(routeTypes: List<String>, airport: Boolean = false): List<StopFamily> {
        if (airport) return listOf(StopFamily.PLANE)
        val found = routeTypes.map(::family).toSet()
        return if (found.isEmpty()) listOf(StopFamily.BUS) else StopFamily.entries.filter { it in found }
    }

    /** The map image of a set of families: `stop-train`, `stop-train+bus`. */
    fun stopIconKey(families: List<StopFamily>): String = "stop-" + families.joinToString("+") { it.id }

    /** The families an image key names, in its order; empty for a key that is not a stop symbol. */
    fun familiesOfKey(key: String): List<StopFamily> {
        if (!key.startsWith("stop-")) return emptyList()
        val parts = key.removePrefix("stop-").split("+")
        val families = parts.mapNotNull { part -> StopFamily.entries.firstOrNull { it.id == part } }
        return if (families.size == parts.size) families else emptyList()
    }

    // --- Bike and scooter docks -----------------------------------------------------------------------------------

    /** A dock of standing or seated scooters (the GBFS form factor); every other dock is a bike dock. */
    fun isScooterDock(formFactor: String?): Boolean = key(formFactor) in setOf("scooter_standing", "scooter_seated")

    /** A dock's dot: the Scooter colour for scooters, the Bicycle colour for the rest. */
    fun dock(formFactor: String?): Swatch = if (isScooterDock(formFactor)) swatch("Scooter") else swatch("Bicycle")

    /** A free bike or scooter (not at a dock): any scooter form factor takes the Scooter colour, the rest the Bicycle one. */
    fun freeVehicle(formFactor: String?): Swatch = if (key(formFactor).startsWith("scooter")) swatch("Scooter") else swatch("Bicycle")
}
