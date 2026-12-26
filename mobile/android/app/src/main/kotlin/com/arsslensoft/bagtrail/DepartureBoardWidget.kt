package com.arsslensoft.bagtrail

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import java.text.DateFormat
import java.util.Date

/**
 * The departure board on the home screen: the next flight's route on still flip tiles, and a
 * chronometer counting down to departure, or to landing in flight, without updates. The app
 * updates it whenever the trips change (`board_sync.dart`), and its `updatePeriodMillis` moves it
 * from one state to the next while the app is closed, and on to the next flight the app wrote
 * once one has left the board.
 */
class DepartureBoardWidget : HomeWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        val board = BoardSnapshot.parse(widgetData.getString(BoardSnapshot.KEY, null))
        val now = System.currentTimeMillis()
        val snapshot = board?.shown(now) ?: board
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, views(context, snapshot, now))
        }
    }

    private fun views(context: Context, snapshot: BoardSnapshot?, now: Long): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.departure_board_widget)
        val state = snapshot?.state(now)
        val link = snapshot?.url?.let(Uri::parse) ?: Uri.parse("bagtrail://trips?homeWidget")
        views.setOnClickPendingIntent(R.id.board_root, HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, link))

        if (snapshot == null || state == null) {
            views.setViewVisibility(R.id.board_route, View.GONE)
            views.setViewVisibility(R.id.board_countdown, View.GONE)
            views.setViewVisibility(R.id.board_when, View.VISIBLE)
            views.setTextViewText(R.id.board_headline, context.getString(R.string.board_empty))
            views.setTextViewText(R.id.board_when, "— —")
            views.setTextViewText(R.id.board_details, context.getString(R.string.board_empty_hint))
            return views
        }

        val showRoute = !snapshot.isPrivate && snapshot.from != null && snapshot.to != null
        views.setViewVisibility(R.id.board_route, if (showRoute) View.VISIBLE else View.GONE)
        if (showRoute) {
            tiles(views, snapshot.from!!, listOf(R.id.board_from_1, R.id.board_from_2, R.id.board_from_3))
            tiles(views, snapshot.to!!, listOf(R.id.board_to_1, R.id.board_to_2, R.id.board_to_3))
            views.setTextViewText(R.id.board_from_city, snapshot.fromCity ?: "")
            views.setTextViewText(R.id.board_to_city, snapshot.toCity ?: "")
        }

        views.setTextViewText(R.id.board_headline, headline(context, snapshot, state))
        val target = when (state) {
            BoardState.TODAY, BoardState.BOARDING -> snapshot.departure
            BoardState.IN_FLIGHT -> snapshot.arrival
            else -> null
        }
        if (target != null) {
            // The chronometer counts down to its base, on the elapsed-time clock.
            views.setChronometer(R.id.board_countdown, SystemClock.elapsedRealtime() + (target - now), null, true)
            views.setChronometerCountDown(R.id.board_countdown, true)
            views.setViewVisibility(R.id.board_countdown, View.VISIBLE)
            views.setViewVisibility(R.id.board_when, View.GONE)
        } else {
            views.setViewVisibility(R.id.board_countdown, View.GONE)
            views.setViewVisibility(R.id.board_when, View.VISIBLE)
            views.setTextViewText(
                R.id.board_when,
                if (state == BoardState.LANDED) (snapshot.to ?: context.getString(R.string.board_landed)) else departs(snapshot),
            )
        }

        val details = if (snapshot.isPrivate) {
            ""
        } else {
            listOfNotNull(
                snapshot.flight,
                snapshot.gateLine,
                snapshot.seat?.let { "Seat $it" },
                if (snapshot.bags > 0) "${snapshot.bagsPacked}/${snapshot.bags} bags packed" else null,
            ).joinToString(" · ")
        }
        views.setTextViewText(R.id.board_details, details)
        return views
    }

    /**
     * When the flight leaves, on the clocks of its zone, with the zone where the phone's clock reads
     * differently: `Oct 13, 2026, 1:00 PM UTC+1`.
     */
    private fun departs(snapshot: BoardSnapshot): String {
        val zone = snapshot.departureTimeZone()
        val format = DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT).apply { timeZone = zone }
        return listOfNotNull(format.format(Date(snapshot.departure)), BoardSnapshot.zoneHint(zone, snapshot.departure)).joinToString(" ")
    }

    private fun tiles(views: RemoteViews, code: String, ids: List<Int>) {
        ids.forEachIndexed { i, id -> views.setTextViewText(id, code.getOrNull(i)?.toString() ?: "") }
    }

    private fun headline(context: Context, snapshot: BoardSnapshot, state: BoardState): String = context.getString(
        when (state) {
            BoardState.UPCOMING -> if (snapshot.isPrivate) R.string.board_next_private else R.string.board_next
            BoardState.TODAY -> if (snapshot.isDelayed) R.string.board_delayed else R.string.board_departs
            BoardState.BOARDING -> if (snapshot.isDelayed) R.string.board_delayed_airport else R.string.board_airport
            BoardState.IN_FLIGHT -> R.string.board_in_flight
            BoardState.LANDED -> R.string.board_landed
        },
    )
}
