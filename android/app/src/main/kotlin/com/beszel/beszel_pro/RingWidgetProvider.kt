package com.beszel.beszel_pro

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.view.View
import android.widget.RemoteViews
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Widget for one server (chosen when placing it): CPU, RAM, disk and temperature as rings. */
class RingWidgetProvider : HubWidgetProvider() {

    override val refreshAction: String = ACTION_REFRESH

    override fun refresh(context: Context): Boolean {
        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(ComponentName(context, RingWidgetProvider::class.java))
        if (ids.isEmpty()) return true

        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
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
        val time = SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date())

        for (id in ids) {
            val views = RemoteViews(context.packageName, R.layout.widget_ring)
            val serverId = prefs.getString(KEY_SERVER + id, null)
            val savedName = prefs.getString(KEY_NAME + id, null)
            val sys = if (serverId == null) null else systems?.firstOrNull { it.id == serverId }

            views.setTextViewText(R.id.ring_name, savedName ?: "Server")
            if (serverId == null) {
                showMessage(views, "Houd de widget ingedrukt en kies een server")
            } else if (error != null) {
                showMessage(views, error)
            } else if (sys == null) {
                showMessage(views, "Server niet gevonden")
            } else {
                val live = sys.status == "up"
                views.setTextViewText(R.id.ring_name, sys.name)
                val staleText = if (staleSince == null) null else
                    "bijgewerkt " + SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(staleSince))
                views.setTextViewText(
                    R.id.ring_status,
                    if (staleText != null) "● $staleText" else when (sys.status) {
                        "up" -> "● Up  $time"
                        "down" -> "● Offline"
                        "paused" -> "● Paused"
                        else -> "● ${sys.status}"
                    }
                )
                views.setTextColor(
                    R.id.ring_status,
                    if (staleText != null) WidgetDraw.COLOR_WARN else when (sys.status) {
                        "up" -> WidgetDraw.COLOR_OK
                        "down" -> WidgetDraw.COLOR_BAD
                        else -> WidgetDraw.COLOR_MUTED
                    }
                )
                val rings = ArrayList<WidgetDraw.Ring>()
                rings.add(ring("CPU", sys.cpu, live, WidgetDraw.usageColor(sys.cpu)) { "${it.toInt()}%" })
                rings.add(ring("RAM", sys.mem, live, WidgetDraw.usageColor(sys.mem)) { "${it.toInt()}%" })
                rings.add(ring("Disk", sys.disk, live, WidgetDraw.usageColor(sys.disk)) { "${it.toInt()}%" })
                if (sys.temp != null) {
                    rings.add(ring("Temp", sys.temp, live, WidgetDraw.tempColor(sys.temp)) { "${it.toInt()}°" })
                }
                views.setImageViewBitmap(R.id.ring_img, WidgetDraw.rings(rings))
                views.setViewVisibility(R.id.ring_img, View.VISIBLE)
                views.setViewVisibility(R.id.ring_message, View.GONE)
            }

            views.setOnClickPendingIntent(R.id.ring_header, refreshIntent(context))
            openAppIntent(context)?.let {
                views.setOnClickPendingIntent(R.id.ring_img, it)
                views.setOnClickPendingIntent(R.id.ring_message, it)
            }
            WidgetBg.apply(context, views, R.id.ring_bg, id)
            manager.updateAppWidget(id, views)
        }
        return error == null && staleSince == null
    }

    private fun ring(
        label: String,
        value: Double?,
        live: Boolean,
        color: Int,
        text: (Double) -> String,
    ): WidgetDraw.Ring {
        if (!live || value == null) return WidgetDraw.Ring(label, null, "–", WidgetDraw.COLOR_MUTED)
        return WidgetDraw.Ring(label, value, text(value), color)
    }

    private fun showMessage(views: RemoteViews, message: String) {
        views.setViewVisibility(R.id.ring_img, View.GONE)
        views.setViewVisibility(R.id.ring_message, View.VISIBLE)
        views.setTextViewText(R.id.ring_message, message)
        views.setTextViewText(R.id.ring_status, "")
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        val edit = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
        for (id in appWidgetIds) {
            edit.remove(KEY_SERVER + id)
            edit.remove(KEY_NAME + id)
        }
        edit.apply()
    }

    companion object {
        const val ACTION_REFRESH = "nl.ourhaven.monitor.RING_REFRESH"
        const val PREFS = "haven_ring_widget_prefs"
        const val KEY_SERVER = "server_"
        const val KEY_NAME = "name_"
    }
}
