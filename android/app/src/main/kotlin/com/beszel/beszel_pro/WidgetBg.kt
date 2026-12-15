package com.beszel.beszel_pro

import android.content.Context
import android.widget.LinearLayout
import android.widget.SeekBar
import android.widget.TextView
import android.widget.RemoteViews

/** Background see-through setting per widget (0 = see-through, 100 = solid). */
object WidgetBg {
    private const val PREFS = "haven_widget_bg"
    const val DEFAULT = 100

    fun get(context: Context, id: Int): Int =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getInt("bg_$id", DEFAULT).coerceIn(0, 100)

    fun set(context: Context, id: Int, value: Int) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putInt("bg_$id", value).apply()
    }

    fun apply(context: Context, views: RemoteViews, bgViewId: Int, id: Int) {
        views.setInt(bgViewId, "setImageAlpha", get(context, id) * 255 / 100)
    }

    fun describe(value: Int): String = when (value) {
        0 -> "Achtergrond: volledig doorzichtig"
        100 -> "Achtergrond: volledig donker"
        else -> "Achtergrond: $value% donker"
    }

    /** Adds a label and a slider to [root]; saves on release and calls [onChanged]. */
    fun addSlider(context: Context, root: LinearLayout, id: Int, onChanged: () -> Unit) {
        val density = context.resources.displayMetrics.density
        val start = get(context, id)
        val label = TextView(context).apply {
            text = describe(start)
            textSize = 16f
            setPadding(0, (12 * density).toInt(), 0, (4 * density).toInt())
        }
        val seek = SeekBar(context).apply {
            max = 100
            progress = start
        }
        seek.setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
            override fun onProgressChanged(bar: SeekBar?, progress: Int, fromUser: Boolean) {
                label.text = describe(progress)
            }
            override fun onStartTrackingTouch(bar: SeekBar?) {}
            override fun onStopTrackingTouch(bar: SeekBar?) {
                set(context, id, seek.progress)
                onChanged()
            }
        })
        root.addView(label)
        root.addView(seek)
    }
}
