package com.beszel.beszel_pro

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.view.View
import android.widget.RemoteViews
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Wide widget: how many servers are online, average CPU/RAM and the CPU of the last hour. */
class SummaryWidgetProvider : HubWidgetProvider() {

    override val refreshAction: String = ACTION_REFRESH

    override fun refresh(context: Context): Boolean {
        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(ComponentName(context, SummaryWidgetProvider::class.java))
        if (ids.isEmpty()) return true

        val views = RemoteViews(context.packageName, R.layout.widget_summary)
        var fresh = true
        try {
            val (systems, staleSince) = HubApi.systemsCached(context)
            fresh = staleSince == null
            val up = systems.filter { it.status == "up" }
            val down = systems.count { it.status == "down" }
            val paused = systems.count { it.status == "paused" }
            val avgCpu = up.mapNotNull { it.cpu }.let { if (it.isEmpty()) null else it.average() }
            val avgRam = up.mapNotNull { it.mem }.let { if (it.isEmpty()) null else it.average() }

            views.setTextViewText(R.id.sum_online, "${up.size}")
            views.setTextViewText(R.id.sum_offline, "$down")
            views.setTextColor(R.id.sum_offline, if (down > 0) WidgetDraw.COLOR_BAD else WidgetDraw.COLOR_MUTED)
            views.setTextViewText(R.id.sum_paused, "$paused")
            views.setTextViewText(R.id.sum_cpu, avgCpu?.let { "${it.toInt()}%" } ?: "–")
            views.setTextColor(R.id.sum_cpu, WidgetDraw.usageColor(avgCpu))
            views.setTextViewText(R.id.sum_ram, avgRam?.let { "${it.toInt()}%" } ?: "–")
            views.setTextColor(R.id.sum_ram, WidgetDraw.usageColor(avgRam))
            if (staleSince != null) {
                views.setTextViewText(
                    R.id.sum_updated,
                    "bijgewerkt " + SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(staleSince))
                )
                views.setTextColor(R.id.sum_updated, WidgetDraw.COLOR_WARN)
            } else {
                views.setTextViewText(
                    R.id.sum_updated,
                    SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date())
                )
                views.setTextColor(R.id.sum_updated, WidgetDraw.COLOR_TEXT)
            }
            views.setViewVisibility(R.id.sum_message, View.GONE)
            views.setViewVisibility(R.id.sum_body, View.VISIBLE)

            val history = HubApi.cpuHistoryCached(
                context,
                systems.filter { it.status != "paused" }.map { it.id }
            )
            views.setImageViewBitmap(
                R.id.sum_graph,
                WidgetDraw.lineChart(history, 640, 160, WidgetDraw.COLOR_BLUE, 10.0)
            )
            val peak = history.maxOrNull()
            views.setTextViewText(
                R.id.sum_graph_label,
                if (peak == null) "CPU laatste uur" else "CPU laatste uur · max ${peak.toInt()}%"
            )
        } catch (e: HubApi.HubException) {
            fresh = false
            views.setViewVisibility(R.id.sum_body, View.GONE)
            views.setViewVisibility(R.id.sum_message, View.VISIBLE)
            views.setTextViewText(R.id.sum_message, e.message ?: "Fout")
            views.setTextViewText(R.id.sum_updated, "")
        }

        views.setOnClickPendingIntent(R.id.sum_header, refreshIntent(context))
        openAppIntent(context)?.let {
            views.setOnClickPendingIntent(R.id.sum_body, it)
            views.setOnClickPendingIntent(R.id.sum_message, it)
        }
        for (id in ids) {
            WidgetBg.apply(context, views, R.id.sum_bg, id)
            manager.updateAppWidget(id, views)
        }
        return fresh
    }

    companion object {
        const val ACTION_REFRESH = "nl.ourhaven.monitor.SUMMARY_REFRESH"
    }
}
