package com.beszel.beszel_pro

import android.app.Activity
import android.app.AlertDialog
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Bundle
import android.view.Gravity
import android.widget.Button
import android.widget.Switch
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast

/** Settings of a dashboard widget: which blocks, in which order, which links and which buttons. */
class DashConfigActivity : Activity() {

    private var appWidgetId = AppWidgetManager.INVALID_APPWIDGET_ID

    /** All block ids; the order here is the order on the widget (the ticked ones). */
    private val order = ArrayList<String>()
    private val enabled = HashSet<String>()
    private var linksSource = "starred"
    private val shortcuts = ArrayList<String>()

    private lateinit var listBox: LinearLayout
    private lateinit var linksButton: Button
    private lateinit var shortcutsButton: Button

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

        // Widget ids are reused by Android: a brand new widget starts with a dark background.
        if (!DashPrefs.isConfigured(this, appWidgetId)) WidgetBg.set(this, appWidgetId, WidgetBg.DEFAULT)
        val current = DashPrefs.blocks(this, appWidgetId)
        order.addAll(current)
        for (b in DashPrefs.ALL) if (!order.contains(b)) order.add(b)
        enabled.addAll(current)
        linksSource = DashPrefs.linksSource(this, appWidgetId)
        shortcuts.addAll(DashPrefs.shortcuts(this, appWidgetId))

        val density = resources.displayMetrics.density
        val pad = (24 * density).toInt()
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad * 2, pad, pad)
        }
        root.addView(TextView(this).apply {
            text = "Haven dashboard"
            textSize = 22f
        })

        val bgBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        WidgetBg.addSlider(this, bgBox, appWidgetId) { redraw() }
        root.addView(bgBox)

        root.addView(TextView(this).apply {
            text = "Vink aan wat je wilt zien. Met de pijltjes bepaal je de volgorde."
            textSize = 14f
            setPadding(0, pad / 2, 0, pad / 3)
        })

        listBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        root.addView(listBox)

        linksButton = Button(this).apply {
            setOnClickListener { chooseLinks() }
        }
        shortcutsButton = Button(this).apply {
            setOnClickListener { chooseShortcuts() }
        }
        root.addView(linksButton)
        root.addView(shortcutsButton)

        root.addView(Button(this).apply {
            text = "Klaar"
            setOnClickListener { save() }
        })

        renderList()
        updateButtons()
        setContentView(ScrollView(this).apply { addView(root) })
    }

    private fun renderList() {
        listBox.removeAllViews()
        val density = resources.displayMetrics.density
        for ((i, key) in order.withIndex()) {
            val row = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
            }
            val box = Switch(this).apply {
                text = DashPrefs.NAMES[key] ?: key
                textSize = 16f
                isChecked = enabled.contains(key)
                setOnCheckedChangeListener { _, checked ->
                    if (checked) enabled.add(key) else enabled.remove(key)
                }
            }
            row.addView(box, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            row.addView(arrow("▲") { move(i, -1) })
            row.addView(arrow("▼") { move(i, 1) })
            listBox.addView(row)
        }
        listBox.setPadding(0, 0, 0, (8 * density).toInt())
    }

    private fun arrow(symbol: String, onTap: () -> Unit): TextView {
        val density = resources.displayMetrics.density
        return TextView(this).apply {
            text = symbol
            textSize = 20f
            gravity = Gravity.CENTER
            val p = (12 * density).toInt()
            setPadding(p, p / 2, p, p / 2)
            setOnClickListener { onTap() }
        }
    }

    private fun move(index: Int, delta: Int) {
        val target = index + delta
        if (target < 0 || target >= order.size) return
        val item = order.removeAt(index)
        order.add(target, item)
        renderList()
    }

    private fun updateButtons() {
        val label = when {
            linksSource == "starred" -> "Favoriete links"
            linksSource == "all" -> "Alle links"
            linksSource.startsWith("group:") -> "Groep " + linksSource.removePrefix("group:")
            else -> linksSource
        }
        linksButton.text = "Links: $label"
        val names = shortcuts.map { DashPrefs.SHORTCUT_NAMES[it] ?: it }
        shortcutsButton.text = "Snelknoppen: " + (if (names.isEmpty()) "geen" else names.joinToString(", "))
    }

    private fun chooseLinks() {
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
        AlertDialog.Builder(this)
            .setTitle("Welke links?")
            .setItems(labels.toTypedArray()) { _, which ->
                linksSource = keys[which]
                updateButtons()
            }
            .setNegativeButton("Annuleren", null)
            .show()
    }

    private fun chooseShortcuts() {
        val keys = DashPrefs.SHORTCUTS
        val labels = keys.map { DashPrefs.SHORTCUT_NAMES[it] ?: it }.toTypedArray()
        val checked = BooleanArray(keys.size) { shortcuts.contains(keys[it]) }
        AlertDialog.Builder(this)
            .setTitle("Snelknoppen (maximaal 4)")
            .setMultiChoiceItems(labels, checked) { _, which, isChecked -> checked[which] = isChecked }
            .setPositiveButton("Klaar") { _, _ ->
                shortcuts.clear()
                for (i in keys.indices) if (checked[i]) shortcuts.add(keys[i])
                if (shortcuts.size > 4) {
                    while (shortcuts.size > 4) shortcuts.removeAt(shortcuts.size - 1)
                    Toast.makeText(this, "Maximaal 4 knoppen, de rest is weggelaten.", Toast.LENGTH_SHORT).show()
                }
                updateButtons()
            }
            .setNegativeButton("Annuleren", null)
            .show()
    }

    private fun saveToPrefs(): Boolean {
        val chosen = order.filter { enabled.contains(it) }
        if (chosen.isEmpty()) {
            Toast.makeText(this, "Kies minstens één blok.", Toast.LENGTH_SHORT).show()
            return false
        }
        DashPrefs.save(this, appWidgetId, chosen, linksSource, shortcuts)
        return true
    }

    private fun redraw() {
        val ctx = applicationContext
        Thread {
            try {
                DashWidgetProvider().refreshNow(ctx)
            } catch (_: Throwable) {
            }
        }.start()
    }

    private fun save() {
        if (!saveToPrefs()) return
        setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId))
        // The system sends no update after a settings screen, so draw it here.
        redraw()
        finish()
    }
}
