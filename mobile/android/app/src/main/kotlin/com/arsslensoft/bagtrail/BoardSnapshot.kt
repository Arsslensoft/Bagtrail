package com.arsslensoft.bagtrail

import org.json.JSONArray
import org.json.JSONObject
import java.util.TimeZone

/** Where the flight stands, as `BoardState` in `board.dart`. */
enum class BoardState { UPCOMING, TODAY, BOARDING, IN_FLIGHT, LANDED }

/**
 * The next flight, as the app wrote it (`BoardSnapshot.toJson` in `board.dart`), read from
 * home_widget's `SharedPreferences`, with the flights after it in [next]. Times are milliseconds
 * since the epoch, told on the clocks of [departureZone] and [arrivalZone].
 */
data class BoardSnapshot(
    val isPrivate: Boolean,
    val departure: Long,
    val scheduledDeparture: Long?,
    val arrival: Long?,
    val url: String?,
    val flight: String?,
    val from: String?,
    val to: String?,
    val fromCity: String?,
    val toCity: String?,
    val gate: String?,
    val terminal: String?,
    val seat: String?,
    val bags: Int,
    val bagsPacked: Int,
    /**
     * The IANA zones the trip keeps for the departure, delay and all, and the arrival, like
     * `Asia/Tokyo`. Null for a trip that keeps none, from an app before trips kept zones, and on a
     * private board.
     */
    val departureZone: String? = null,
    val arrivalZone: String? = null,
    val next: List<BoardSnapshot> = emptyList(),
) {
    val isDelayed get() = scheduledDeparture != null

    /**
     * The clocks the departure, delay and all, reads on: the trip's zone, or the phone's ([phone])
     * for a trip that keeps none (or one this phone doesn't know), as before trips kept zones.
     */
    fun departureTimeZone(phone: TimeZone = TimeZone.getDefault()): TimeZone = zoneNamed(departureZone) ?: phone

    /** `T2E · Gate K32`, or null before either is known. */
    val gateLine: String?
        get() = listOfNotNull(terminal?.let { "T$it" }, gate?.let { "Gate $it" }).joinToString(" · ").ifEmpty { null }

    /** Where the flight stands at [now], or null once it has left the board: `boardState` in `board.dart`. */
    fun state(now: Long): BoardState? {
        if (departure > now) {
            val left = departure - now
            return when {
                left <= BOARDING_LEAD -> BoardState.BOARDING
                left <= TODAY_LEAD -> BoardState.TODAY
                else -> BoardState.UPCOMING
            }
        }
        if (arrival == null || arrival <= departure) return null
        if (arrival > now) return BoardState.IN_FLIGHT
        return if (now - arrival < LANDED_HOLD) BoardState.LANDED else null
    }

    /**
     * The flight the board shows at [now] among this one and [next], as `boardSnapshot` in
     * `board.dart` picks it: the one in the air, else the next one boarding, else one that just
     * landed, else the next to depart. Null when none is on the board then.
     */
    fun shown(now: Long): BoardSnapshot? {
        val onBoard = (listOf(this) + next)
            .mapNotNull { flight -> flight.state(now)?.let { flight to it } }
            .sortedBy { it.first.departure }
        val chosen = onBoard.firstOrNull { it.second == BoardState.IN_FLIGHT }
            ?: onBoard.firstOrNull { it.second == BoardState.BOARDING }
            ?: onBoard.firstOrNull { it.second == BoardState.LANDED }
            ?: onBoard.firstOrNull()
        return chosen?.first
    }

    companion object {
        /** `boardDataKey` in `board_sync.dart`. */
        const val KEY = "departure_board"

        // The leads `board.dart` uses.
        const val TODAY_LEAD = 24 * 3_600_000L
        const val BOARDING_LEAD = 3 * 3_600_000L
        const val LANDED_HOLD = 2 * 3_600_000L

        /** The zone named [id], or null without one or for one this phone doesn't know, which `getTimeZone` answers with GMT. */
        fun zoneNamed(id: String?): TimeZone? = id?.let(TimeZone::getTimeZone)?.takeIf { it.id == id }

        /**
         * `UTC+9` when the clocks of [zone] read [at] differently from the phone's, as
         * `flightZoneHint` in `trip_time.dart` writes it; null when they read the same.
         */
        fun zoneHint(zone: TimeZone, at: Long, phone: TimeZone = TimeZone.getDefault()): String? {
            val offset = zone.getOffset(at)
            if (offset == phone.getOffset(at)) return null
            val minutes = Math.abs(offset) / 60_000
            if (minutes == 0) return "UTC"
            val rest = if (minutes % 60 == 0) "" else ":%02d".format(minutes % 60)
            return "UTC${if (offset < 0) "-" else "+"}${minutes / 60}$rest"
        }

        /** The snapshot in [json], or null when there is none or it can't be read. */
        fun parse(json: String?): BoardSnapshot? {
            if (json.isNullOrEmpty()) return null
            return try {
                read(JSONObject(json))
            } catch (_: Exception) {
                null
            }
        }

        private fun read(o: JSONObject): BoardSnapshot {
            fun text(key: String) = if (o.has(key) && !o.isNull(key)) o.getString(key) else null
            fun time(key: String) = if (o.has(key) && !o.isNull(key)) o.getLong(key) else null
            // The flights after this one; a snapshot from before they were written has none.
            val next = o.optJSONArray("next") ?: JSONArray()
            return BoardSnapshot(
                isPrivate = o.optBoolean("private"),
                departure = o.getLong("departure"),
                scheduledDeparture = time("scheduledDeparture"),
                arrival = time("arrival"),
                url = text("url"),
                flight = text("flight"),
                from = text("from"),
                to = text("to"),
                fromCity = text("fromCity"),
                toCity = text("toCity"),
                gate = text("gate"),
                terminal = text("terminal"),
                seat = text("seat"),
                bags = o.optInt("bags"),
                bagsPacked = o.optInt("bagsPacked"),
                departureZone = text("departureZone"),
                arrivalZone = text("arrivalZone"),
                next = (0 until next.length()).map { read(next.getJSONObject(it)) },
            )
        }
    }
}
