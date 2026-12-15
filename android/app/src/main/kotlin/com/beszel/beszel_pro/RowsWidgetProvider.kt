package com.beszel.beszel_pro

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.view.View
import android.widget.RemoteViews
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

data class WidgetRow(val name: String, val value: String, val color: Int)

/** Base for list widgets: a title and up to six rows with a name and a coloured value. */
abstract class RowsWidgetProvider : HubWidgetProvider() {

    protected abstract val title: String
    protected abstract val emptyMessage: String
    protected abstract fun rowsFor(context: Context, systems: List<HubApi.Sys>): List<WidgetRow>

    private val nameIds = intArrayOf(
        R.id.row0_name, R.id.row1_name, R.id.row2_name, R.id.row3_name, R.id.row4_name, R.id.row5_name
    )
    private val valueIds = intArrayOf(
        R.id.row0_value, R.id.row1_value, R.id.row2_value, R.id.row3_value, R.id.row4_value, R.id.row5_value
    )
    private val rowIds = intArrayOf(
        R.id.row0, R.id.row1, R.id.row2, R.id.row3, R.id.row4, R.id.row5
    )

    override fun refresh(context: Context): Boolean {
        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(ComponentName(context, javaClass))
        if (ids.isEmpty()) return true

        var systems: List<HubApi.Sys>? = null
        var staleSince: Long? = null
        var error: String? = null
        try {
            val result = HubApi.systemsCached(context)
            systems = result.first
            staleSince = result.second
        } catch (e: HubApi.HubException) {
            error = e.message ?: "Fout"
        }
        val rows = if (systems != null) rowsFor(context, systems).take(nameIds.size) else emptyList()
        val clock = SimpleDateFormat("HH:mm", Locale.getDefault())

        for (id in ids) {
            val views = RemoteViews(context.packageName, R.layout.widget_rows)
            views.setTextViewText(R.id.rows_title, title)
            if (error != null || rows.isEmpty()) {
                views.setViewVisibility(R.id.rows_message, View.VISIBLE)
                views.setTextViewText(R.id.rows_message, error ?: emptyMessage)
                views.setTextViewText(R.id.rows_status, "")
                for (r in rowIds) views.setViewVisibility(r, View.GONE)
            } else {
                views.setViewVisibility(R.id.rows_message, View.GONE)
                if (staleSince != null) {
                    views.setTextViewText(R.id.rows_status, "bijgewerkt " + clock.format(Date(staleSince)))
                    views.setTextColor(R.id.rows_status, WidgetDraw.COLOR_WARN)
                } else {
                    views.setTextViewText(R.id.rows_status, "● " + clock.format(Date()))
                    views.setTextColor(R.id.rows_status, WidgetDraw.COLOR_OK)
                }
                for (i in rowIds.indices) {
                    if (i < rows.size) {
                        views.setViewVisibility(rowIds[i], View.VISIBLE)
                        views.setTextViewText(nameIds[i], rows[i].name)
                        views.setTextViewText(valueIds[i], rows[i].value)
                        views.setTextColor(valueIds[i], rows[i].color)
                    } else {
                        views.setViewVisibility(rowIds[i], View.GONE)
                    }
                }
            }
            views.setOnClickPendingIntent(R.id.rows_header, refreshIntent(context))
            openAppIntent(context)?.let {
                views.setOnClickPendingIntent(R.id.rows_body, it)
            }
            WidgetBg.apply(context, views, R.id.rows_bg, id)
            manager.updateAppWidget(id, views)
        }
        return error == null && staleSince == null
    }
}

/** Temperatures of the servers that report one, hottest first. */
class TempWidgetProvider : RowsWidgetProvider() {
    override val refreshAction: String = "nl.ourhaven.monitor.TEMP_REFRESH"
    override val title: String = "Temperatuur"
    override val emptyMessage: String = "Geen temperatuurgegevens"

    override fun rowsFor(context: Context, systems: List<HubApi.Sys>): List<WidgetRow> =
        systems
            .filter { it.status == "up" && it.temp != null }
            .sortedByDescending { it.temp ?: 0.0 }
            .map { WidgetRow(it.name, "${(it.temp ?: 0.0).toInt()}°C", WidgetDraw.tempColor(it.temp)) }
}

/** The servers marked with a star in the app: CPU, RAM and disk in one line. */
class FavoritesWidgetProvider : RowsWidgetProvider() {
    override val refreshAction: String = "nl.ourhaven.monitor.FAVORITES_REFRESH"
    override val title: String = "Favorieten (CPU · RAM · schijf)"
    override val emptyMessage: String = "Geen favorieten. Tik in de app op de ster bij een server."

    override fun rowsFor(context: Context, systems: List<HubApi.Sys>): List<WidgetRow> {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val csv = try {
            prefs.getString("flutter.favorite_ids_csv", "") ?: ""
        } catch (_: Throwable) {
            ""
        }
        val wanted = csv.split(",").filter { it.isNotEmpty() }.toSet()
        if (wanted.isEmpty()) return emptyList()
        return systems.filter { it.id in wanted }.map {
            if (it.status != "up") {
                val text = if (it.status == "down") "offline" else it.status
                val color = if (it.status == "down") WidgetDraw.COLOR_BAD else WidgetDraw.COLOR_MUTED
                WidgetRow(it.name, text, color)
            } else {
                val cpu = it.cpu ?: 0.0
                val mem = it.mem ?: 0.0
                val disk = it.disk ?: 0.0
                WidgetRow(
                    it.name,
                    "${cpu.toInt()}% · ${mem.toInt()}% · ${disk.toInt()}%",
                    WidgetDraw.usageColor(maxOf(cpu, mem, disk)),
                )
            }
        }
    }
}
