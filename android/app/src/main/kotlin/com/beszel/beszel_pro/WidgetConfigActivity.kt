package com.beszel.beszel_pro

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.SeekBar
import android.widget.TextView

/**
 * Small settings screen for the widget: how see-through the background is.
 * Leaving the screen in any way (Klaar, back, swipe) keeps the widget with the current setting.
 */
class WidgetConfigActivity : Activity() {

    private var appWidgetId = AppWidgetManager.INVALID_APPWIDGET_ID

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        appWidgetId = intent?.extras?.getInt(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        // OK from the start: the widget is added even if the user simply backs out.
        setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId))

        val prefs = getSharedPreferences(ServerWidgetProvider.PREFS_NAME, Context.MODE_PRIVATE)
        val start = prefs.getInt(ServerWidgetProvider.KEY_OPACITY, ServerWidgetProvider.DEFAULT_OPACITY)

        val density = resources.displayMetrics.density
        val pad = (24 * density).toInt()
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad * 2, pad, pad)
        }

        val title = TextView(this).apply {
            text = "Achtergrond van de widget"
            textSize = 22f
        }
        val label = TextView(this).apply {
            textSize = 16f
            setPadding(0, pad, 0, pad / 2)
        }
        val seek = SeekBar(this).apply {
            max = 100
            progress = start
        }
        val hint = TextView(this).apply {
            text = "Links is doorzichtig, rechts is donker."
            textSize = 13f
            setPadding(0, pad / 2, 0, pad)
        }
        val save = Button(this).apply { text = "Klaar" }

        fun describe(value: Int) {
            label.text = when (value) {
                0 -> "Volledig doorzichtig"
                100 -> "Volledig donker"
                else -> "$value% donker"
            }
        }
        describe(start)

        fun saveOpacity(value: Int) {
            prefs.edit().putInt(ServerWidgetProvider.KEY_OPACITY, value).apply()
            // Redraw the widget(s) straight away so the change is visible.
            sendBroadcast(
                Intent(this, ServerWidgetProvider::class.java).setAction(ServerWidgetProvider.ACTION_REFRESH)
            )
        }

        seek.setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
            override fun onProgressChanged(bar: SeekBar?, progress: Int, fromUser: Boolean) = describe(progress)
            override fun onStartTrackingTouch(bar: SeekBar?) {}
            override fun onStopTrackingTouch(bar: SeekBar?) = saveOpacity(seek.progress)
        })

        save.setOnClickListener { finish() }

        root.addView(title)
        root.addView(label)
        root.addView(seek)
        root.addView(hint)
        root.addView(
            save,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        )

        val scroll = ScrollView(this).apply { addView(root) }
        setContentView(scroll)
    }

    override fun finish() {
        // First draw for a newly added widget (the system does not send one when a settings screen is used).
        sendBroadcast(
            Intent(this, ServerWidgetProvider::class.java).setAction(ServerWidgetProvider.ACTION_REFRESH)
        )
        super.finish()
    }
}
