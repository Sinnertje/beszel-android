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

    override fun refresh(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(ComponentName(context, SummaryWidgetProvider::class.java))
        if (ids.isEmpty()) return

        val views = RemoteViews(context.packageName, R.layout.widget_summary)
        try {
            val systems = HubApi.systems(context)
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
            views.setTextViewText(
                R.id.sum_updated,
                SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date())
            )
            views.setViewVisibility(R.id.sum_message, View.GONE)
            views.setViewVisibility(R.id.sum_body, View.VISIBLE)

            val history = try {
                HubApi.cpuHistory(context, systems.filter { it.status != "paused" }.map { it.id })
            } catch (_: Exception) {
                emptyList()
            }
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
        manager.updateAppWidget(ids, views)
    }

    companion object {
        const val ACTION_REFRESH = "nl.ourhaven.monitor.SUMMARY_REFRESH"
    }
}
