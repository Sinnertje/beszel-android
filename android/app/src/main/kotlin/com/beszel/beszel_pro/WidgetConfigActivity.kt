package com.beszel.beszel_pro

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.SeekBar
import android.widget.TextView

/** Small settings screen for the widget: how see-through the background is. */
class WidgetConfigActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val appWidgetId = intent?.extras?.getInt(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        setResult(RESULT_CANCELED, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId))

        val prefs = getSharedPreferences(ServerWidgetProvider.PREFS_NAME, Context.MODE_PRIVATE)
        val start = prefs.getInt(ServerWidgetProvider.KEY_OPACITY, ServerWidgetProvider.DEFAULT_OPACITY)

        val pad = (20 * resources.displayMetrics.density).toInt()
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad, pad, pad)
        }

        val title = TextView(this).apply {
            text = "Achtergrond van de widget"
            textSize = 18f
        }
        val label = TextView(this).apply {
            textSize = 15f
            setPadding(0, pad / 2, 0, 0)
        }
        val hint = TextView(this).apply {
            text = "Links is doorzichtig, rechts is donker."
            textSize = 12f
        }
        val seek = SeekBar(this).apply {
            max = 100
            progress = start
            setPadding(pad / 2, pad / 2, pad / 2, pad / 2)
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
            // Redraw the widget(s) straight away so the change is visible behind this window.
            sendBroadcast(
                Intent(this, ServerWidgetProvider::class.java).setAction(ServerWidgetProvider.ACTION_REFRESH)
            )
        }

        seek.setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
            override fun onProgressChanged(bar: SeekBar?, progress: Int, fromUser: Boolean) = describe(progress)
            override fun onStartTrackingTouch(bar: SeekBar?) {}
            override fun onStopTrackingTouch(bar: SeekBar?) = saveOpacity(seek.progress)
        })

        save.setOnClickListener {
            saveOpacity(seek.progress)
            setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId))
            finish()
        }

        root.addView(title)
        root.addView(label)
        root.addView(seek)
        root.addView(hint)
        root.addView(save, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply { gravity = Gravity.END; topMargin = pad / 2 })
        setContentView(root)
    }
}
