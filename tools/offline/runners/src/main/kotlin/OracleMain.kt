// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import io.github.elija7580.publit.offline.OfflinePack
import io.github.elija7580.publit.offline.OfflineRouter
import java.io.File
import java.util.Base64
import kotlinx.serialization.json.add
import kotlinx.serialization.json.addJsonArray
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray

fun main(args: Array<String>) {
    require(args.size == 1 || (args.size == 2 && args[1] in listOf("--list", "--full-list")))
    val pack = OfflinePack.open(File(args[0]))
    pack.check()
    val router = OfflineRouter(pack)

    // Compare exact stop IDs, excluding the children of a parent station.
    fun access(field: String): List<OfflineRouter.Access> {
        val id = Base64.getDecoder().decode(field).decodeToString(throwOnInvalidSequence = true)
        require(id.isNotEmpty())
        return pack.stops(id).filter { pack.string(pack.stopId[it]) == id }.map { OfflineRouter.Access(it, 0, 0.0) }
    }

    fun ride(r: OfflineRouter.Ride) = buildJsonObject {
        val line = pack.patternRoute[r.pattern]
        put("day", r.day)
        put("short", pack.string(pack.routeShort[line]))
        put("long", pack.string(pack.routeLong[line]))
        put("name", pack.string(pack.tripName[r.trip]))
        putJsonArray("calls") {
            for (position in r.board..r.alight) addJsonArray {
                val i = pack.patternStops[r.pattern] + position
                val at = r.copy(board = position, alight = position)
                add(pack.string(pack.stopId[pack.callStop[i]]))
                add(router.arrival(at))
                add(router.departure(at))
                add(pack.callFlags[i])
            }
        }
    }

    System.`in`.bufferedReader().forEachLine { row ->
        val fields = row.split('\t')
        require(fields.size == 6 && fields[3] in listOf("0", "1"))
        val time = fields[2].toLong()
        val change = fields[4].toInt()
        val limit = fields[5].toInt()
        require(change >= 0 && limit >= 0)
        val start = System.nanoTime()
        val query = OfflineRouter.Query(access(fields[0]), access(fields[1]), time,
            arriveBy = fields[3] == "1", maxTransfers = limit, minTransfer = change)
        val hits = if (args.size == 2) router.list(query, patience = if (args[1] == "--list") 3000L else 3600000L).journeys else router.search(query)
        val ms = (System.nanoTime() - start) / 1e6
        println(buildJsonObject {
            put("ms", ms)
            put("missing_stops", query.from.isEmpty() || query.to.isEmpty())
            putJsonArray("journeys") {
                for (j in hits) addJsonObject {
                    put("departure", j.departure)
                    put("arrival", j.arrival)
                    putJsonArray("rides") { for (r in j.rides) add(ride(r)) }
                }
            }
        })
    }
}
