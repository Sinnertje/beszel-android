package com.beszel.beszel_pro

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.widget.ArrayAdapter
import android.widget.LinearLayout
import android.widget.ListView
import android.widget.TextView

/** Lets the user pick which server a ring widget shows. */
class RingConfigActivity : Activity() {

    private var appWidgetId = AppWidgetManager.INVALID_APPWIDGET_ID

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        appWidgetId = intent?.extras?.getInt(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        // Cancelled until a server is picked, so backing out does not add an empty widget.
        setResult(RESULT_CANCELED)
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
        val title = TextView(this).apply {
            text = "Kies een server"
            textSize = 22f
        }
        val info = TextView(this).apply {
            text = "Servers laden..."
            textSize = 14f
            setPadding(0, pad / 2, 0, pad / 2)
        }
        val list = ListView(this)
        root.addView(title)
        val bgBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        WidgetBg.addSlider(this, bgBox, appWidgetId) {
            sendBroadcast(
                Intent(this, RingWidgetProvider::class.java).setAction(RingWidgetProvider.ACTION_REFRESH)
            )
        }
        root.addView(bgBox)
        root.addView(info)
        root.addView(
            list,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.MATCH_PARENT
            )
        )
        setContentView(root)

        Thread {
            try {
                val systems = HubApi.systems(applicationContext)
                runOnUiThread {
                    if (systems.isEmpty()) {
                        info.text = "Geen servers gevonden"
                        return@runOnUiThread
                    }
                    info.text = "Tik op de server voor deze widget"
                    list.adapter = ArrayAdapter(
                        this,
                        android.R.layout.simple_list_item_1,
                        systems.map { it.name }
                    )
                    list.setOnItemClickListener { _, _, position, _ ->
                        choose(systems[position])
                    }
                }
            } catch (e: HubApi.HubException) {
                runOnUiThread { info.text = e.message ?: "Fout" }
            } catch (_: Exception) {
                runOnUiThread { info.text = "Servers laden is mislukt" }
            }
        }.start()
    }

    private fun choose(sys: HubApi.Sys) {
        getSharedPreferences(RingWidgetProvider.PREFS, Context.MODE_PRIVATE).edit()
            .putString(RingWidgetProvider.KEY_SERVER + appWidgetId, sys.id)
            .putString(RingWidgetProvider.KEY_NAME + appWidgetId, sys.name)
            .apply()
        setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId))
        // First draw (the system sends none when a settings screen is used).
        sendBroadcast(
            Intent(this, RingWidgetProvider::class.java).setAction(RingWidgetProvider.ACTION_REFRESH)
        )
        finish()
    }
}
