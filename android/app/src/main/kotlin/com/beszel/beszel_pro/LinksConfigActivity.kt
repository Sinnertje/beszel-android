package com.beszel.beszel_pro

import android.app.Activity
import android.app.AlertDialog
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.widget.ArrayAdapter
import android.widget.LinearLayout
import android.widget.ListView
import android.widget.TextView

/** Lets the user choose what a links widget shows (a group or the starred links) and its look. */
class LinksConfigActivity : Activity() {

    private var appWidgetId = AppWidgetManager.INVALID_APPWIDGET_ID

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        appWidgetId = intent?.extras?.getInt(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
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
            text = "Wat moet de widget tonen?"
            textSize = 22f
        }
        // Background slider (saved straight away).
        val bgBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        WidgetBg.addSlider(this, bgBox, appWidgetId) {
            LinksWidgetProvider.draw(this, AppWidgetManager.getInstance(this), appWidgetId)
        }
        val info = TextView(this).apply {
            textSize = 14f
            setPadding(0, pad / 2, 0, pad / 2)
        }
        val list = ListView(this)
        root.addView(title)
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

        val groups = LinksData.read(this).first
        val labels = ArrayList<String>()
        val keys = ArrayList<String>()
        labels.add("Favoriete links (met ster)")
        keys.add("starred")
        labels.add("Alle links")
        keys.add("all")
        for (g in groups) {
            labels.add("Groep: $g")
            keys.add("group:$g")
        }
        info.text = if (groups.isEmpty()) {
            "Open eerst de Links-pagina in de app, daarna kun je hier een groep kiezen."
        } else {
            "Tik op een keuze"
        }
        list.adapter = ArrayAdapter(this, android.R.layout.simple_list_item_1, labels)
        list.setOnItemClickListener { _, _, position, _ -> askStyle(keys[position]) }
    }

    private fun askStyle(sourceKey: String) {
        AlertDialog.Builder(this)
            .setTitle("Uiterlijk")
            .setItems(arrayOf("Logo en naam", "Alleen logo's")) { _, which ->
                askStatus(sourceKey, if (which == 0) "full" else "icons")
            }
            .setNegativeButton("Annuleren", null)
            .show()
    }

    private fun askStatus(sourceKey: String, style: String) {
        AlertDialog.Builder(this)
            .setTitle("Status-bolletje bij elk logo?")
            .setMessage("Groen = bereikbaar, rood = niet bereikbaar, grijs = onbekend (bijvoorbeeld een thuisadres terwijl je onderweg bent). Wordt ongeveer elke 30 minuten ververst.")
            .setPositiveButton("Ja") { _, _ -> save(sourceKey, style, true) }
            .setNeutralButton("Nee") { _, _ -> save(sourceKey, style, false) }
            .setNegativeButton("Annuleren", null)
            .show()
    }

    private fun save(source: String, style: String, status: Boolean) {
        getSharedPreferences(LinksWidgetProvider.PREFS, Context.MODE_PRIVATE).edit()
            .putString(LinksWidgetProvider.KEY_SOURCE + appWidgetId, source)
            .putString(LinksWidgetProvider.KEY_STYLE + appWidgetId, style)
            .putBoolean(LinksWidgetProvider.KEY_STATUS + appWidgetId, status)
            .apply()
        setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId))
        // The system sends no update after a settings screen, so draw it here.
        LinksWidgetProvider.draw(this, AppWidgetManager.getInstance(this), appWidgetId)
        if (status) {
            val ctx = applicationContext
            val wid = appWidgetId
            Thread {
                LinksWidgetProvider.refreshStatus(ctx, listOf(wid))
                LinksWidgetProvider.draw(ctx, AppWidgetManager.getInstance(ctx), wid)
            }.start()
        }
        finish()
    }
}
