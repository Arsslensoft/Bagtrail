package com.arsslensoft.bagtrail

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.TimeZone

/** Reads snapshots as `board.dart` writes them (copied from its output), and steps through each state. */
class BoardSnapshotTest {
    private val full = "{\"v\":1,\"state\":\"today\",\"private\":false,\"departure\":1791895200000,\"scheduledDeparture\":1791892800000,\"arrival\":1791905400000,\"url\":\"bagtrail://trip/trip-1?homeWidget\",\"tripId\":\"trip-1\",\"name\":\"Paris\",\"flight\":\"TU724\",\"from\":\"TUN\",\"to\":\"CDG\",\"fromCity\":\"Tunis\",\"toCity\":\"Paris\",\"gate\":\"K32\",\"terminal\":\"2E\",\"bags\":0,\"bagsPacked\":0}"
    private val private = "{\"v\":1,\"state\":\"today\",\"private\":true,\"departure\":1791895200000,\"arrival\":1791905400000,\"url\":\"bagtrail://trips?homeWidget\"}"

    // A flight that landed an hour ago, a connection four hours away and the flight back a week later.
    private val layover = "{\"v\":1,\"state\":\"landed\",\"private\":false,\"departure\":1791856800000,\"arrival\":1791867600000,\"url\":\"bagtrail://trip/trip-1?homeWidget\",\"tripId\":\"trip-1\",\"name\":\"Paris\",\"flight\":\"TU724\",\"from\":\"TUN\",\"to\":\"CDG\",\"fromCity\":\"Tunis\",\"toCity\":\"Paris\",\"bags\":0,\"bagsPacked\":0,\"next\":[{\"v\":1,\"state\":\"today\",\"private\":false,\"departure\":1791885600000,\"arrival\":1791896400000,\"url\":\"bagtrail://trip/trip-2?homeWidget\",\"tripId\":\"trip-2\",\"name\":\"Paris\",\"flight\":\"TU724\",\"from\":\"TUN\",\"to\":\"CDG\",\"fromCity\":\"Tunis\",\"toCity\":\"Paris\",\"bags\":0,\"bagsPacked\":0},{\"v\":1,\"state\":\"upcoming\",\"private\":false,\"departure\":1792483200000,\"arrival\":1792490400000,\"url\":\"bagtrail://trip/trip-3?homeWidget\",\"tripId\":\"trip-3\",\"name\":\"Paris\",\"flight\":\"TU724\",\"from\":\"TUN\",\"to\":\"CDG\",\"fromCity\":\"Tunis\",\"toCity\":\"Paris\",\"bags\":0,\"bagsPacked\":0}]}"

    @Test
    fun readsTheFullSnapshot() {
        val s = BoardSnapshot.parse(full)!!
        assertEquals(listOf("TU724", "TUN", "CDG", "Tunis", "Paris"), listOf(s.flight, s.from, s.to, s.fromCity, s.toCity))
        assertTrue(s.isDelayed)
        assertEquals("T2E · Gate K32", s.gateLine)
        assertEquals("bagtrail://trip/trip-1?homeWidget", s.url)
    }

    @Test
    fun movesThroughTheStates() {
        val s = BoardSnapshot.parse(full)!!
        val hour = 3_600_000L
        assertEquals(BoardState.UPCOMING, s.state(s.departure - 25 * hour))
        assertEquals(BoardState.TODAY, s.state(s.departure - 24 * hour))
        assertEquals(BoardState.BOARDING, s.state(s.departure - 3 * hour))
        assertEquals(BoardState.IN_FLIGHT, s.state(s.departure))
        assertEquals(BoardState.LANDED, s.state(s.arrival!!))
        assertNull(s.state(s.arrival!! + 2 * hour))
    }

    @Test
    fun readsTheFlightsAfterIt() {
        val s = BoardSnapshot.parse(layover)!!
        assertEquals(listOf("bagtrail://trip/trip-1?homeWidget", "bagtrail://trip/trip-2?homeWidget", "bagtrail://trip/trip-3?homeWidget"), (listOf(s) + s.next).map { it.url })
        assertTrue(s.next.all { it.next.isEmpty() })
        assertTrue(BoardSnapshot.parse(full)!!.next.isEmpty())
    }

    @Test
    fun movesOnToTheNextFlightOnceOneLeavesTheBoard() {
        val s = BoardSnapshot.parse(layover)!!
        val (connection, back) = s.next
        val hour = 3_600_000L
        val landed = s.arrival!!
        assertEquals(s, s.shown(landed + hour))
        assertEquals(connection, s.shown(landed + 2 * hour))
        assertEquals(BoardState.BOARDING, connection.state(landed + 2 * hour))
        val connectionLanded = connection.arrival!!
        assertEquals(back, s.shown(connectionLanded + 2 * hour))
        assertEquals(BoardState.UPCOMING, back.state(connectionLanded + 2 * hour))
        assertNull(s.shown(back.arrival!! + 2 * hour))
    }

    @Test
    fun keepsOnlyTheCountdownWhenPrivate() {
        val s = BoardSnapshot.parse(private)!!
        assertTrue(s.isPrivate)
        assertEquals(listOf<String?>(null, null, null, null), listOf(s.flight, s.from, s.gate, s.seat))
        assertNull(s.gateLine)
    }

    // The flight back from Tokyo at 10:30 Tokyo time, 01:30 UTC, landing in Paris.
    private val zoned = "{\"v\":1,\"state\":\"upcoming\",\"private\":false,\"departure\":1793583000000,\"arrival\":1793629800000,\"url\":\"bagtrail://trip/trip-1?homeWidget\",\"tripId\":\"trip-1\",\"name\":\"Home\",\"from\":\"NRT\",\"to\":\"CDG\",\"bags\":0,\"bagsPacked\":0,\"departureZone\":\"Asia/Tokyo\",\"arrivalZone\":\"Europe/Paris\"}"

    @Test
    fun tellsTheDepartureOnTheClocksOfItsZone() {
        val s = BoardSnapshot.parse(zoned)!!
        val paris = TimeZone.getTimeZone("Europe/Paris")
        assertEquals(listOf("Asia/Tokyo", "Europe/Paris"), listOf(s.departureZone, s.arrivalZone))
        assertEquals("Asia/Tokyo", s.departureTimeZone(paris).id)
        assertEquals("UTC+9", BoardSnapshot.zoneHint(s.departureTimeZone(paris), s.departure, paris))
        assertNull(BoardSnapshot.zoneHint(s.departureTimeZone(paris), s.departure, TimeZone.getTimeZone("Asia/Tokyo")))
    }

    @Test
    fun tellsAFlightWithoutAZoneOnThePhonesClock() {
        val paris = TimeZone.getTimeZone("Europe/Paris")
        val old = BoardSnapshot.parse(full)!!
        assertNull(old.departureZone)
        assertEquals(paris, old.departureTimeZone(paris))
        // A zone this phone doesn't know, as a newer database might name, goes by the phone's too.
        val unknown = BoardSnapshot.parse(zoned.replace("Asia/Tokyo", "Mars/Olympus_Mons"))!!
        assertEquals(paris, unknown.departureTimeZone(paris))
        assertNull(BoardSnapshot.zoneHint(unknown.departureTimeZone(paris), unknown.departure, paris))
    }

    @Test
    fun writesTheOffsetAsTheAppDoes() {
        val at = 1793583000000L
        val paris = TimeZone.getTimeZone("Europe/Paris")
        assertEquals("UTC+5:30", BoardSnapshot.zoneHint(TimeZone.getTimeZone("Asia/Kolkata"), at, paris))
        assertEquals("UTC-3:30", BoardSnapshot.zoneHint(TimeZone.getTimeZone("America/St_Johns"), at, paris))
        assertEquals("UTC", BoardSnapshot.zoneHint(TimeZone.getTimeZone("UTC"), at, paris))
    }

    @Test
    fun isNullWithoutASnapshot() {
        assertNull(BoardSnapshot.parse(null))
        assertNull(BoardSnapshot.parse(""))
        assertNull(BoardSnapshot.parse("not json"))
    }
}
