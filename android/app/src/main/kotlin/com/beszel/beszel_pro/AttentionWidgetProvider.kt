package com.beszel.beszel_pro

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.view.View
import android.widget.RemoteViews
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Widget "Haven let op": how many things need attention, with the first few. */
class AttentionWidgetProvider : HubWidgetProvider() {

    override val refreshAction: String = ACTION_REFRESH

    override fun refresh(context: Context): Boolean {
        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(ComponentName(context, AttentionWidgetProvider::class.java))
        if (ids.isEmpty()) return true

        val views = RemoteViews(context.packageName, R.layout.widget_attention)
        val lineIds = intArrayOf(R.id.att_l0, R.id.att_l1, R.id.att_l2)
        var fresh = true
        try {
            val result = AttentionData.compute(context)
            fresh = result.staleSince == null
            val lines = result.lines
            val worst = lines.maxOfOrNull { it.level } ?: 0

            views.setTextViewText(R.id.att_count, if (lines.isEmpty()) "✓" else "${lines.size}")
            views.setTextColor(
                R.id.att_count,
                when (worst) {
                    2 -> WidgetDraw.COLOR_BAD
                    1 -> WidgetDraw.COLOR_WARN
                    else -> WidgetDraw.COLOR_OK
                }
            )
            views.setTextViewText(
                R.id.att_status,
                if (lines.isEmpty()) "Alles in orde" else if (lines.size == 1) "ding om te bekijken" else "dingen om te bekijken"
            )
            for ((i, id) in lineIds.withIndex()) {
                val line = lines.getOrNull(i)
                if (line == null) {
                    views.setViewVisibility(id, View.GONE)
                } else {
                    views.setViewVisibility(id, View.VISIBLE)
                    val more = if (i == lineIds.size - 1 && lines.size > lineIds.size) "  +${lines.size - lineIds.size}" else ""
                    views.setTextViewText(id, line.text + more)
                    views.setTextColor(id, if (line.level >= 2) WidgetDraw.COLOR_BAD else WidgetDraw.COLOR_WARN)
                }
            }
            val time = SimpleDateFormat("HH:mm", Locale.getDefault())
            if (result.staleSince != null) {
                views.setTextViewText(R.id.att_updated, "bijgewerkt " + time.format(Date(result.staleSince)))
                views.setTextColor(R.id.att_updated, WidgetDraw.COLOR_WARN)
            } else {
                views.setTextViewText(R.id.att_updated, time.format(Date()))
                views.setTextColor(R.id.att_updated, WidgetDraw.COLOR_TEXT)
            }
            views.setViewVisibility(R.id.att_message, View.GONE)
            views.setViewVisibility(R.id.att_body, View.VISIBLE)
        } catch (e: HubApi.HubException) {
            fresh = false
            views.setViewVisibility(R.id.att_body, View.GONE)
            views.setViewVisibility(R.id.att_message, View.VISIBLE)
            views.setTextViewText(R.id.att_message, e.message ?: "Fout")
            views.setTextViewText(R.id.att_updated, "")
        }

        views.setOnClickPendingIntent(R.id.att_header, refreshIntent(context))
        openAppIntent(context)?.let {
            views.setOnClickPendingIntent(R.id.att_body, it)
            views.setOnClickPendingIntent(R.id.att_message, it)
        }
        for (id in ids) {
            WidgetBg.apply(context, views, R.id.att_bg, id)
            manager.updateAppWidget(id, views)
        }
        return fresh
    }

    companion object {
        const val ACTION_REFRESH = "nl.ourhaven.monitor.ATTENTION_REFRESH"
    }
}
