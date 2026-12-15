package com.beszel.beszel_pro

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Bundle
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView

/** Settings screen for widgets without their own choices: only the background. */
class WidgetBgConfigActivity : Activity() {

    private var appWidgetId = AppWidgetManager.INVALID_APPWIDGET_ID

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        appWidgetId = intent?.extras?.getInt(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        // OK from the start: the widget is kept even if the user backs out.
        setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId))
        if (appWidgetId == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finish()
            return
        }

        val density = resources.displayMetrics.density
        val pad = (24 * density).toInt()
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad * 2, pad, pad)
        }
        root.addView(TextView(this).apply {
            text = "Achtergrond van de widget"
            textSize = 22f
        })
        WidgetBg.addSlider(this, root, appWidgetId) { redraw() }
        root.addView(TextView(this).apply {
            text = "Links is doorzichtig, rechts is donker."
            textSize = 13f
            setPadding(0, pad / 2, 0, pad)
        })
        root.addView(
            Button(this).apply {
                text = "Klaar"
                setOnClickListener { finish() }
            },
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        )
        setContentView(root)
    }

    override fun finish() {
        redraw()
        super.finish()
    }

    /** Asks the provider of this widget to draw again. */
    private fun redraw() {
        try {
            val info = AppWidgetManager.getInstance(this).getAppWidgetInfo(appWidgetId) ?: return
            sendBroadcast(
                Intent(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
                    .setComponent(info.provider)
                    .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, intArrayOf(appWidgetId))
            )
        } catch (_: Throwable) {
        }
    }
}
