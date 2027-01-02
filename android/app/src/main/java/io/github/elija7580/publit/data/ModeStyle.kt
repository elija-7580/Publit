package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.L10n

object ModeStyle {
    private val streetModes = setOf("WALK", "BIKE", "RENTAL", "CAR", "HGV", "CAR_PARKING", "CAR_DROPOFF")

    fun isTransit(mode: String) = mode !in streetModes

    /**
     * The symbol for a mode (ModeStyle.symbol on iOS), decided per mode and not per filter group: a walk is not
     * a train and a flight is not a mountain. "METRO" is what MOTIS called S-Bahn before API v5 (kSuburban).
     */
    fun symbol(mode: String): ModeSymbol = when (mode) {
        "WALK" -> ModeSymbol.WALK
        "BIKE", "RENTAL" -> ModeSymbol.BIKE
        "CAR", "CAR_PARKING", "CAR_DROPOFF", "ODM", "RIDE_SHARING", "HGV" -> ModeSymbol.CAR
        "BUS", "COACH", "FLEX" -> ModeSymbol.BUS
        "TRAM" -> ModeSymbol.TRAM
        "SUBWAY" -> ModeSymbol.SUBWAY
        "SUBURBAN", "METRO" -> ModeSymbol.SUBURBAN
        "FERRY" -> ModeSymbol.FERRY
        "AIRPLANE" -> ModeSymbol.AIRPLANE
        "FUNICULAR", "AERIAL_LIFT", "AREAL_LIFT", "CABLE_CAR" -> ModeSymbol.CABLE_CAR
        "OTHER" -> ModeSymbol.OTHER
        else -> ModeSymbol.TRAIN
    }

    fun label(mode: String): String = when (mode) {
        "WALK" -> L10n.t("Walk")
        "BIKE" -> L10n.t("Bike")
        "RENTAL" -> L10n.t("Rental")
        "CAR" -> L10n.t("Car")
        "BUS" -> L10n.t("Bus")
        "COACH" -> L10n.t("Coach")
        "TRAM" -> L10n.t("Tram")
        "SUBWAY" -> L10n.t("Metro")
        "FERRY" -> L10n.t("Ferry")
        "AIRPLANE" -> L10n.t("Flight")
        "SUBURBAN", "METRO" -> L10n.t("S-Bahn")
        "HIGHSPEED_RAIL" -> L10n.t("High-speed")
        "NIGHT_RAIL" -> L10n.t("Night train")
        "FUNICULAR" -> L10n.t("Funicular")
        "AERIAL_LIFT", "AREAL_LIFT", "CABLE_CAR" -> L10n.t("Cable car")
        else -> L10n.t("Train")
    }

    /**
     * How a stretch without a line is covered (ModeStyle.streetMove on iOS). Its sentence follows from this:
     * every such stretch used to say "Walk to …", also under the symbol of a bicycle or a car (Publit#308).
     * Android's legs carry no hired vehicle, so the mode alone decides: a RENTAL stretch is ridden.
     */
    enum class StreetMove { WALK, CYCLE, DRIVE, RIDE }

    fun streetMove(mode: String): StreetMove = when (mode) {
        "BIKE" -> StreetMove.CYCLE
        "CAR", "CAR_PARKING", "CAR_DROPOFF", "HGV" -> StreetMove.DRIVE
        "RENTAL" -> StreetMove.RIDE
        else -> StreetMove.WALK
    }

    /** "Walk to Karlsplatz", "Cycle to Karlsplatz", "Drive to Karlsplatz", "Ride to Karlsplatz". */
    fun goTo(target: String, mode: String): String = when (streetMove(mode)) {
        StreetMove.WALK -> L10n.f("Walk to %@", target)
        StreetMove.CYCLE -> L10n.f("Cycle to %@", target)
        StreetMove.DRIVE -> L10n.f("Drive to %@", target)
        StreetMove.RIDE -> L10n.f("Ride to %@", target)
    }

    /** The stretch with how long it takes: "Walk 5 min", otherwise the vehicle, "Bike 12 min", "Car 4 min". */
    fun streetText(mode: String, duration: String): String =
        if (streetMove(mode) == StreetMove.WALK) L10n.f("Walk %@", duration) else "${label(mode)} $duration"

    /** The way a route without a ride is covered: its longest stretch (iOS TripStatus.streetText, CalendarText). */
    fun mainWay(it: Itinerary): String = it.legs.maxByOrNull { l -> l.duration }?.mode ?: "WALK"

    /** How far a train goes, from its category ("Intercity", "IC 3037", "ICE 615", "Sprinter"), for its colour when the feed has none (wish #40). */
    enum class RailTier { HIGH_SPEED, INTERCITY, NIGHT, REGIONAL }

    private val highSpeedCodes = setOf("ICE", "ECE", "RJ", "RJX", "TGV", "INOUI", "OUIGO", "FR", "FA", "AVE", "EST", "ES", "THA", "EUROSTAR", "RAILJET", "FRECCIAROSSA")
    private val intercityCodes = setOf("IC", "ICD", "INTERCITY", "EC", "IR", "IRE", "INTERREGIO", "WB", "FLX", "FB", "ALVIA", "SC", "EX", "ICN", "ICL", "EIC", "TLK")
    private val nightCodes = setOf("NJ", "EN", "NIGHTJET", "EURONIGHT")
    private val railModes = setOf("HIGHSPEED_RAIL", "LONG_DISTANCE", "REGIONAL_RAIL", "REGIONAL_FAST_RAIL", "NIGHT_RAIL", "RAIL")

    /** The tier of a train from its mode and names; null off the rails and for S-Bahn (iOS `ModeStyle.railTier`). */
    fun railTier(s: RouteStyled): RailTier? {
        when (s.mode) {
            "HIGHSPEED_RAIL" -> return RailTier.HIGH_SPEED
            "NIGHT_RAIL" -> return RailTier.NIGHT
        }
        if (s.mode !in railModes) return null
        for (value in listOf(s.routeShortName, s.displayName)) {
            val v = TransitLabels.clean(value) ?: continue
            val word = v.takeWhile { it.isLetter() }.uppercase()
            if (word in highSpeedCodes) return RailTier.HIGH_SPEED
            if (word in nightCodes) return RailTier.NIGHT
            if (word in intercityCodes) return RailTier.INTERCITY
        }
        return if (s.mode == "LONG_DISTANCE") RailTier.INTERCITY else RailTier.REGIONAL
    }

    /** The colour for a line without its own: by train tier on the rails, else by mode. */
    fun fallbackHex(s: RouteStyled): String =
        TrainBrand.hex(s.mode, s.lineName, s.routeId, s.brandTripId, s.brandAgency, s.brandPoint) ?: tierHex(s)

    private fun tierHex(s: RouteStyled): String = when (railTier(s)) {
        RailTier.HIGH_SPEED -> "9E1B32"
        RailTier.INTERCITY -> "1D3F8F"
        RailTier.NIGHT -> "33308C"
        RailTier.REGIONAL -> "17707F"
        null -> defaultHex(s.mode)
    }

    /** Fallback line colour when the feed has none. */
    fun defaultHex(mode: String): String = when (mode) {
        "BUS", "COACH", "FLEX" -> "2973CC"
        "TRAM" -> "CC2633"
        "SUBWAY" -> "5940B3"
        "FERRY" -> "0D8CA6"
        "SUBURBAN", "METRO" -> "1A8C4D"
        "HIGHSPEED_RAIL" -> "9E1B32"
        // Intercity blue (wish #40): long-distance trains are no longer the high-speed red.
        "LONG_DISTANCE" -> "1D3F8F"
        "NIGHT_RAIL" -> "33308C"
        "FUNICULAR", "AERIAL_LIFT", "AREAL_LIFT", "CABLE_CAR" -> "A15C0F"
        "AIRPLANE" -> "1F6FA8"
        "ODM", "RIDE_SHARING" -> "7A3DB8"
        "WALK", "BIKE", "RENTAL", "CAR", "CAR_PARKING", "CAR_DROPOFF", "HGV" -> "8E8E93"
        // Regional and other rail: teal, not orange, which stands for delays (wish #40).
        else -> "17707F"
    }
}

/** What a mode looks like as an icon; the UI turns it into a Material icon (`modeIcon`). */
enum class ModeSymbol { WALK, BIKE, CAR, BUS, TRAM, SUBWAY, SUBURBAN, FERRY, AIRPLANE, CABLE_CAR, TRAIN, OTHER }

/**
 * The word for where a vehicle leaves from (iOS `PlatformWord`, tester feedback 12.12.2026: "Steig → Gleis?").
 * In German a train, S-Bahn or U-Bahn leaves from a "Gleis", a bus or tram from a "Steig". The catalog's texts use
 * the general word ("Platform", German "Steig"); for a ride on rails it is swapped for the rail word
 * ("Platform (train)", German "Gleis"). Where a language has one word for both, nothing changes.
 */
object PlatformWord {
    fun isRail(mode: String?): Boolean =
        mode != null && ("RAIL" in mode || mode in setOf("SUBURBAN", "SUBWAY", "METRO", "LONG_DISTANCE"))

    /** A finished text about a platform, in the words of the ride's kind. */
    fun fit(text: String, mode: String?): String =
        if (!isRail(mode)) text else swap(text, io.github.elija7580.publit.core.L10n.t("Platform"), io.github.elija7580.publit.core.L10n.t("Platform (train)"))

    /**
     * A catalog text with arguments: the word is swapped in the text itself, before line, stop and direction
     * names are filled in, so a train towards "Steigerwald" keeps its name (iOS `PlatformWord.f`).
     */
    fun f(mode: String?, key: String, vararg args: Any): String = io.github.elija7580.publit.core.L10n.filled(fit(io.github.elija7580.publit.core.L10n.t(key), mode), *args)

    /** Only for texts without names in them (catalog texts before their arguments are filled in). */
    fun swap(text: String, general: String, rail: String): String =
        if (general == rail || general.isEmpty() || rail.isEmpty() || rail == "Platform (train)") text else text.replace(general, rail)

    /** "Platform 5" ("Gleis 5", "Steig 5"). */
    fun long(track: String, mode: String?): String = f(mode, "Platform %@", track)
    /** "Pl. 5". */
    fun short(track: String, mode: String?): String = f(mode, "Pl. %@", track)
}

/** A headsign is the vehicle's advertised direction, not the passenger's stop. */
object TransitLabels {
    fun clean(value: String?): String? = value?.trim()?.takeIf { it.isNotEmpty() }
    fun identity(value: String): String = value.uppercase().filter { it.isLetterOrDigit() }

    /**
     * The same platform in two spellings. One source names the sections a train stops at ("9 D-G"), another only
     * the platform ("9"); two different sections ("9 A-C", "9 D-G") stay different.
     */
    fun samePlatform(a: String, b: String): Boolean {
        if (identity(a) == identity(b)) return true
        val (x, xNamed) = sections(a)
        val (y, yNamed) = sections(b)
        return x == y && xNamed != yNamed
    }

    /** "9 D-G" → platform "9" with its sections named; "9", "1a" and "9 Süd" have none. */
    private fun sections(value: String): Pair<String, Boolean> {
        val words = value.uppercase().split(Regex("\\s+")).filter { it.isNotEmpty() }
        val named = words.size > 1 && words[0].all { it.isDigit() } && words.drop(1).joinToString("").all { it in 'A'..'I' || it == '-' }
        return if (named) words[0] to true else identity(value) to false
    }

    /*
     * Austrian regional trains (ÖBB feed in Transitous): the feed puts the train number in the short name
     * ("REX 2855", "R 6050"), which changes with every run, while people and the ÖBB app know the line
     * ("REX 4" Krems – Wien, "R 44" Krems – St. Pölten). The line is in the route ID: "…Data-2026_2-RW4-j26-…"
     * = category 2 (REX), line 4; "_3-R44-" = R 44; "_4-CJ5-" = CJX 5. Only REX, R and CJX are renamed;
     * S-Bahn already carries its line, long-distance trains are known by their number (RJX 769).
     */
    private val austrianRailRoute = Regex("(?:_|\\|)([234])-([A-Z]{1,3})(\\d{1,3})(?:-|$)")
    private val trainNumber = Regex("^(REX|R|CJX)\\s*\\d{3,}$")

    private fun austrianRail(routeId: String?): MatchResult? {
        val id = routeId ?: return null
        if (!id.contains("Railway-Current-Reference-Data") && !id.startsWith(AT_RAIL)) return null
        return austrianRailRoute.find(id)
    }

    /** "REX 4" for an ÖBB train labelled "REX 2855" on line RW4; null when the label is already a line. */
    fun railLine(routeId: String?, shortName: String?): String? {
        val m = austrianRail(routeId) ?: return null
        val product = trainNumber.matchEntire(clean(shortName) ?: return null)?.groupValues?.get(1) ?: return null
        return product + " " + m.groupValues[3]
    }

    /** One key per Austrian rail line instead of one per train (the feed has a route per train). */
    fun lineKey(routeId: String?): String? {
        val m = austrianRail(routeId) ?: return routeId
        return AT_RAIL + m.groupValues[1] + "-" + m.groupValues[2] + m.groupValues[3]
    }

    private const val AT_RAIL = "at-rail|"
}

/**
 * Transport modes as people choose them ("no buses", "only trains").
 *
 * `apiModes` goes to MOTIS as `mode`/`transitModes`, where some names are umbrellas: "RAIL" also lets S-Bahn and
 * U-Bahn through, and "METRO" means S-Bahn (old name of SUBURBAN). With them "Train only" brought S-Bahn and
 * metro rides, and "Metro only" S-Bahn rides. Each group therefore lists only the exact classes it stands for.
 */
enum class ModeGroup(val apiModes: List<String>) {
    TRAIN(listOf("HIGHSPEED_RAIL", "LONG_DISTANCE", "NIGHT_RAIL", "REGIONAL_FAST_RAIL", "REGIONAL_RAIL")),
    SUBURBAN(listOf("SUBURBAN")),
    SUBWAY(listOf("SUBWAY")),
    TRAM(listOf("TRAM")),
    BUS(listOf("BUS", "COACH")),
    FERRY(listOf("FERRY")),
    OTHER(listOf("AIRPLANE", "FUNICULAR", "AERIAL_LIFT", "CABLE_CAR", "ODM", "RIDE_SHARING", "OTHER"));

    /** Stored value, the same as iOS ("train", "bus"). */
    val raw: String get() = name.lowercase()

    val title: String
        get() = when (this) {
            TRAIN -> L10n.t("Train")
            SUBURBAN -> L10n.t("S-Bahn")
            SUBWAY -> L10n.t("Metro")
            TRAM -> L10n.t("Tram")
            BUS -> L10n.t("Bus")
            FERRY -> L10n.t("Ferry")
            OTHER -> L10n.t("Other")
        }

    /** Representative mode for colours. */
    val mode: String get() = if (this == TRAIN) "RAIL" else apiModes[0]

    /** Chip icon (ModeGroup.symbol on iOS): "Other" shows a cable car, not the plane its first mode is. */
    val symbol: ModeSymbol
        get() = when (this) {
            TRAIN -> ModeSymbol.TRAIN
            SUBURBAN -> ModeSymbol.SUBURBAN
            SUBWAY -> ModeSymbol.SUBWAY
            TRAM -> ModeSymbol.TRAM
            BUS -> ModeSymbol.BUS
            FERRY -> ModeSymbol.FERRY
            OTHER -> ModeSymbol.CABLE_CAR
        }

    companion object {
        fun of(mode: String): ModeGroup = when (mode) {
            "SUBURBAN", "METRO" -> SUBURBAN
            "SUBWAY" -> SUBWAY
            "TRAM" -> TRAM
            "BUS", "COACH", "FLEX" -> BUS
            "FERRY" -> FERRY
            "AIRPLANE", "FUNICULAR", "AERIAL_LIFT", "AREAL_LIFT", "CABLE_CAR", "ODM", "OTHER", "RIDE_SHARING" -> OTHER
            else -> TRAIN
        }

        /** Groups present in some modes, in fixed order. */
        fun present(modes: Iterable<String>): List<ModeGroup> {
            val found = modes.filter(ModeStyle::isTransit).map(::of).toSet()
            return entries.filter { it in found }
        }

        fun fromRaw(raw: String): ModeGroup? = entries.firstOrNull { it.raw == raw }
    }
}

/** Which modes to show. Empty means all: a new mode in a feed is never hidden by accident. */
data class ModeFilter(val included: Set<ModeGroup> = emptySet()) {
    val isActive: Boolean get() = included.isNotEmpty() && included.size != ModeGroup.entries.size

    fun allows(mode: String): Boolean = !isActive || !ModeStyle.isTransit(mode) || ModeGroup.of(mode) in included
    fun allows(group: ModeGroup): Boolean = !isActive || group in included

    /** Comma list for the API, null when nothing is filtered. */
    val apiValue: String?
        get() = if (!isActive) null else ModeGroup.entries.filter { it in included }.flatMap { it.apiModes }.joinToString(",")

    /** Chip behaviour: from "all" a tap shows only that group; then add/remove; none left = all. */
    fun toggleOnly(group: ModeGroup): ModeFilter {
        if (!isActive) return ModeFilter(setOf(group))
        val next = if (group in included) included - group else included + group
        return ModeFilter(next).let { if (!it.isActive) ModeFilter() else it }
    }

    val summary: String?
        get() {
            if (!isActive) return null
            val on = ModeGroup.entries.filter { it in included }
            val off = ModeGroup.entries.filter { it !in included }
            if (off.size < on.size) return io.github.elija7580.publit.core.L10n.f("Without %@", off.joinToString(", ") { it.title })
            return on.joinToString(", ") { it.title }
        }

    /** Stored as "train,bus", like @AppStorage on iOS. */
    val storageValue: String get() = ModeGroup.entries.filter { it in included }.joinToString(",") { it.raw }

    companion object {
        fun fromStorage(value: String) = ModeFilter(value.split(',').mapNotNull { ModeGroup.fromRaw(it.trim()) }.toSet())
    }
}

/**
 * The colours riders know trains by, for feeds that give none (iOS `TrainBrand`): the Austrian rail feed has no
 * colours at all, so the S-Bahn Wien was drawn in the German S-Bahn green and the Railjet in a generic red
 * (Dec 2026). Operators' own sign and map colours; a colour in the feed always wins.
 */
object TrainBrand {
    /** ÖBB S-Bahn sign blue, as on Apple's transit map of Vienna. */
    const val AUSTRIAN_S_BAHN = "0067B3"
    /** S45 (Vorortelinie): light green on the Vienna network maps. */
    const val VIENNA_S45 = "6CB33F"
    /** ÖBB red: Railjet and Railjet Xpress. */
    const val OEBB_RED = "E2002A"
    /** ÖBB Nightjet blue. */
    const val NIGHTJET = "1B2A5B"
    /** DB S-Bahn green. */
    const val GERMAN_S_BAHN = "008D4F"

    private val trainModes = setOf("HIGHSPEED_RAIL", "LONG_DISTANCE", "REGIONAL_RAIL", "REGIONAL_FAST_RAIL", "NIGHT_RAIL", "RAIL", "SUBURBAN", "METRO")

    /** "S45", "S 7", "S2A". */
    fun isSLine(compact: String): Boolean {
        if (!compact.startsWith("S") || compact.length !in 2..5) return false
        val rest = compact.substring(1)
        if (!rest[0].isDigit()) return false
        return rest.withIndex().all { (i, c) -> c.isDigit() || (c.isLetter() && i == rest.lastIndex) }
    }

    /** Country of a train from its feed, as MOTIS names it in route and trip IDs ("at-Railway-…", "…_de-DELFI_…"). */
    fun country(routeId: String?, tripId: String?): String? {
        for (id in listOfNotNull(routeId, tripId)) for (part in id.split("_")) {
            val p = part.split("-", limit = 2)
            if (p.size == 2 && p[0].length == 2 && p[0].all { it in 'a'..'z' }) return p[0]
        }
        return null
    }

    fun isOebb(agency: String?): Boolean {
        val w = java.text.Normalizer.normalize(agency ?: "", java.text.Normalizer.Form.NFD).replace(Regex("\\p{M}"), "")
            .lowercase().split(Regex("[^a-z0-9]+")).filter { it.isNotEmpty() }
        return "oebb" in w || "obb" in w || ("osterreichische" in w && "bundesbahnen" in w)
    }

    /**
     * Vienna U-Bahn, as on the Wiener Linien network map (iOS `TrainBrand.viennaUBahn`). The Austrian feed
     * carried these until the 2027 timetable; since 12.12.2026 it has no line colours at all.
     */
    val VIENNA_U_BAHN = mapOf("U1" to "E3000F", "U2" to "A862A4", "U3" to "EF7C00", "U4" to "319F49", "U5" to "008F95", "U6" to "9D6830")

    /**
     * Wiener Linien tram red and bus blue, and the Badner Bahn (Wiener Lokalbahnen), from the route colours in
     * Wiener Linien's own open timetable (wienerlinien.at/ogd_realtime, CC BY 4.0, read 12.12.2026). Night buses
     * ("N25") have no colour there and keep the usual fallback (iOS `TrainBrand.networks`).
     */
    const val VIENNA_TRAM = "C00808"
    const val VIENNA_BUS = "0A295D"

    /** One row per city network (#434, iOS `TrainBrand.Network`): operator, area, modes, colour per line. A new city is a row,
     *  taken only from an official source. Lines without an operator name (live map) count inside the area only, stricter. */
    class Network(val operatorWords: List<String>, val minLat: Double, val minLon: Double, val maxLat: Double, val maxLon: Double,
                  val modes: Set<String>, val hex: (String) -> String?, val hexWithoutOperator: (String) -> String?) {
        /** One colour for all lines of a mode. */
        constructor(operatorWords: List<String>, minLat: Double, minLon: Double, maxLat: Double, maxLon: Double, mode: String, hex: String,
                    line: (String) -> Boolean, lineWithoutOperator: (String) -> Boolean) :
            this(operatorWords, minLat, minLon, maxLat, maxLon, setOf(mode), { l -> hex.takeIf { line(l) } }, { l -> hex.takeIf { lineWithoutOperator(l) } })

        /** A colour per line; a line not in `colors` keeps the usual fallback. */
        constructor(operatorWords: List<String>, minLat: Double, minLon: Double, maxLat: Double, maxLon: Double, modes: Set<String>, colors: Map<String, String>) :
            this(operatorWords, minLat, minLon, maxLat, maxLon, modes, { l -> colors[key(l)] }, { l -> colors[key(l)] })

        fun contains(p: io.github.elija7580.publit.core.LatLon) = p.lat in minLat..maxLat && p.lon in minLon..maxLon

        private companion object { fun key(line: String) = line.uppercase().replace(" ", "") }
    }

    /** LINZ AG LINIEN: badge fills of their own "Verkehrslinienplan" from January 2027 (day and night map, vector PDF in sRGB,
     *  linzag.at, read 02.01.2027; iOS `linzLines`). */
    val LINZ_LINES = mapOf(
        "1" to "E52F75", "2" to "CC80B0", "3" to "A5027D", "4" to "C1004C", "50" to "008035", "N82" to "C77DB5",
        "N84" to "C40453", "11" to "EE7F00", "12" to "008C43", "17" to "EE7F00", "18" to "0087C9", "19" to "ED87B2",
        "25" to "C9920B", "26" to "0087C9", "27" to "AFC551", "33" to "D09DA4", "33A" to "D09DA4", "38" to "EE7F00",
        "41" to "CD071E", "43" to "5EC5ED", "45" to "CD071E", "46" to "5EC5ED", "N83" to "0095DA", "70" to "944B24",
        "71" to "944B24", "72" to "944B24", "73" to "944B24", "77" to "944B24", "101" to "E0B229", "102" to "56AB27",
        "103" to "56AB27", "104" to "E0B229", "105" to "56AB27", "106" to "56AB27", "107" to "E0B229", "108" to "E0B229",
        "150" to "E0B229", "191" to "56AB27", "192" to "E0B229", "194" to "56AB27",
    )

    /** IVB and Stubaitalbahn: RGB values of IVB's own line overview from 13.12.2026 (ivb.at, read 02.01.2027; iOS `innsbruckLines`). */
    val INNSBRUCK_LINES = mapOf(
        "1" to "EDACAF", "2" to "CA455F", "2A" to "CA455F", "3" to "D26F7A", "5" to "8C4A5C", "6" to "0B6D38",
        "STB" to "640016", "HBB" to "EE88BA", "A" to "0073A2", "C" to "89CEEA", "D" to "F8A500", "F" to "8B13AB", "FX" to "8B13AB",
        "J" to "B457B4", "K" to "DBB3E5", "M" to "DB8A48", "R" to "EE6700", "T" to "7FC700", "W" to "00A759",
        "N1" to "004572", "N2" to "004572", "N3" to "004572", "N7" to "004572", "N8" to "004572",
    )

    /** Klagenfurt Mobil: line signs on KMG's own timetable page (klagenfurtmobil.at, read 02.01.2027; iOS `klagenfurtLines`). */
    val KLAGENFURT_LINES = mapOf(
        "A" to "1D724A", "B" to "89C1CA", "C" to "E6331C", "1" to "A8A8A7", "2" to "F18702", "3" to "81412B",
        "4" to "96B522", "5" to "8B559D", "6" to "034486", "7" to "BC6364", "8" to "CFB01A", "9" to "766F35",
        "10" to "016589", "20" to "3491AC", "66" to "5B4300",
    )

    /** Vienna's city buses are "13A", "59B"; regional buses of other operators there are numbers ("200"). */
    private fun isViennaCityBus(line: String): Boolean {
        val u = line.uppercase().replace(" ", "")
        return u.length in 2..3 && u.last().isLetter() && u.dropLast(1).all { it.isDigit() }
    }

    private fun isBadnerBahn(line: String): Boolean { val u = line.uppercase(); return u == "WLB" || "BADNER" in u }

    val networks: List<Network> by lazy { listOf(
        Network(listOf("wiener linien"), 48.10, 16.17, 48.33, 16.58, "TRAM", VIENNA_TRAM, { !isBadnerBahn(it) }, { !isBadnerBahn(it) }),
        Network(listOf("wiener linien"), 48.10, 16.17, 48.33, 16.58, "BUS", VIENNA_BUS, { !it.uppercase().startsWith("N") }, ::isViennaCityBus),
        Network(listOf("wiener lokalbahnen"), 47.98, 16.17, 48.33, 16.58, "TRAM", VIENNA_BUS, { true }, ::isBadnerBahn),
        Network(listOf("linz linien"), 48.20, 14.17, 48.37, 14.40, setOf("TRAM", "BUS"), LINZ_LINES),
        // With the Stubaitalbahn down to Fulpmes.
        Network(listOf("ivb und stubaitalbahn"), 47.14, 11.30, 47.30, 11.47, setOf("TRAM", "BUS", "FUNICULAR"), INNSBRUCK_LINES),
        Network(listOf("klagenfurt mobil"), 46.56, 14.22, 46.68, 14.40, setOf("BUS"), KLAGENFURT_LINES),
        // Graz: its feed has line colours again. Salzburg: official maps only as CMYK print files without a profile, no screen colour stated.
    ) }

    /** A city network's colour: by its operator, or, where the data names none (the live map), by an Austrian line in its area. */
    fun cityNetwork(mode: String, line: String, agency: String?, country: String? = null, at: io.github.elija7580.publit.core.LatLon? = null): String? {
        val a = (agency ?: "").lowercase()
        for (n in networks) {
            if (mode !in n.modes) continue
            if (a.isNotEmpty()) { if (n.operatorWords.any { it in a }) n.hex(line)?.let { return it } }
            else if (country == "at" && at != null && n.contains(at)) n.hexWithoutOperator(line)?.let { return it }
        }
        return null
    }

    /** Null: no brand colour known, the usual fallback by train tier or mode applies. */
    fun hex(mode: String, line: String, routeId: String?, tripId: String?, agency: String?, at: io.github.elija7580.publit.core.LatLon? = null): String? {
        if (mode == "SUBWAY") return if (country(routeId, tripId) == "at") VIENNA_U_BAHN[line.uppercase().replace(" ", "")] else null
        cityNetwork(mode, line, agency, if (at == null) null else country(routeId, tripId), at)?.let { return it }
        if (mode !in trainModes) return null
        val country = country(routeId, tripId)
        val compact = line.uppercase().replace(" ", "")
        val isS = mode == "SUBURBAN" || mode == "METRO" || isSLine(compact)
        if (country == "at" || isOebb(agency)) {
            if (isS) return if (compact == "S45") VIENNA_S45 else AUSTRIAN_S_BAHN
            val word = compact.takeWhile { it.isLetter() }
            if (word == "RJ" || word == "RJX") return OEBB_RED
            if (word == "NJ" || word == "EN" || mode == "NIGHT_RAIL") return NIGHTJET
            return null
        }
        if (country == "de" && isS) return GERMAN_S_BAHN
        return null
    }
}
