package com.beszel.beszel_pro

import android.content.Context

/** Refresh interval for the widgets, chosen in the app (Settings > Widgets). */
object WidgetSettings {
    private const val DEFAULT_MIN = 5L

    fun intervalMs(context: Context): Long {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val minutes = try {
            prefs.getLong("flutter.widget_interval_min", DEFAULT_MIN)
        } catch (_: Throwable) {
            DEFAULT_MIN
        }
        val safe = if (minutes in 1..1440) minutes else DEFAULT_MIN
        return safe * 60 * 1000L
    }
}
