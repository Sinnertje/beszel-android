package com.beszel.beszel_pro

import android.app.Activity
import android.app.AlertDialog
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.ViewGroup
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.Switch
import android.widget.TextView
import android.widget.Toast

/** Settings of a dashboard widget: looks, which blocks, in which order, which links and which buttons. */
class DashConfigActivity : Activity() {

    private var appWidgetId = AppWidgetManager.INVALID_APPWIDGET_ID

    /** All block ids; the ticked ones come first, in the order they are shown on the widget. */
    private val order = ArrayList<String>()
    private val enabled = HashSet<String>()
    private var linksSource = "starred"
    private val shortcuts = ArrayList<String>()

    private var sizeIdx = 1
    private var cardsIdx = 2
    private var calm = true

    private lateinit var listBox: LinearLayout

    private val colBg = Color.parseColor("#0F0F12")
    private val colCard = Color.parseColor("#1A1A1F")
    private val colChip = Color.parseColor("#2A2A31")
    private val colText = Color.parseColor("#FFFFFF")
    private val colSub = Color.parseColor("#9AA4B2")
    private val colAccent = Color.parseColor("#3DDC84")

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()

    private fun rounded(color: Int, radiusDp: Int): GradientDrawable = GradientDrawable().apply {
        setColor(color)
        cornerRadius = dp(radiusDp).toFloat()
    }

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
        sizeIdx = DashPrefs.sizeIndex(this, appWidgetId)
        cardsIdx = DashPrefs.cardsIndex(this, appWidgetId)
        calm = DashPrefs.calm(this, appWidgetId)

        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(18), dp(40), dp(18), dp(16))
        }
        content.addView(TextView(this).apply {
            text = "Haven dashboard"
            textSize = 24f
            setTextColor(colText)
            setPadding(dp(4), 0, 0, dp(4))
        })
        content.addView(TextView(this).apply {
            text = "Wijzigingen zie je meteen op je beginscherm."
            textSize = 13f
            setTextColor(colSub)
            setPadding(dp(4), 0, 0, dp(8))
        })

        // --- Uiterlijk
        content.addView(sectionTitle("UITERLIJK"))
        val look = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = rounded(colCard, 16)
            setPadding(dp(14), dp(6), dp(14), dp(14))
        }
        look.addView(label("Tekstgrootte"))
        look.addView(segment(listOf("Klein", "Normaal", "Groot"), sizeIdx) {
            sizeIdx = it
            saveStyle()
        })
        look.addView(label("Blokken als kaartjes"))
        look.addView(segment(listOf("Uit", "Licht", "Donker"), cardsIdx) {
            cardsIdx = it
            saveStyle()
        })
        look.addView(label("Cijfers"))
        look.addView(segment(listOf("Altijd groen", "Alleen problemen"), if (calm) 1 else 0) {
            calm = it == 1
            saveStyle()
        })
        val bgBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        WidgetBg.addSlider(this, bgBox, appWidgetId) { redraw() }
        look.addView(bgBox)
        content.addView(look)

        // --- Blokken
        content.addView(sectionTitle("BLOKKEN"))
        listBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        content.addView(listBox)
        renderList()

        val bottom = LinearLayout(this).apply {
            setPadding(dp(18), dp(8), dp(18), dp(18))
        }
        bottom.addView(TextView(this).apply {
            text = "Klaar"
            textSize = 17f
            gravity = Gravity.CENTER
            setTextColor(Color.BLACK)
            background = rounded(colAccent, 14)
            setPadding(0, dp(15), 0, dp(15))
            setOnClickListener { save() }
        }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(colBg)
        }
        root.addView(
            ScrollView(this).apply { addView(content) },
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f)
        )
        root.addView(bottom)
        setContentView(root)
    }

    private fun sectionTitle(text: String): TextView = TextView(this).apply {
        this.text = text
        textSize = 12f
        setTextColor(colSub)
        setPadding(dp(4), dp(18), 0, dp(8))
    }

    private fun label(text: String): TextView = TextView(this).apply {
        this.text = text
        textSize = 15f
        setTextColor(colText)
        setPadding(0, dp(12), 0, dp(6))
    }

    private fun segment(options: List<String>, initial: Int, onPick: (Int) -> Unit): LinearLayout {
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            background = rounded(colChip, 12)
            setPadding(dp(3), dp(3), dp(3), dp(3))
        }
        val cells = ArrayList<TextView>()
        fun paint(selected: Int) {
            for ((i, t) in cells.withIndex()) {
                if (i == selected) {
                    t.background = rounded(colAccent, 10)
                    t.setTextColor(Color.BLACK)
                } else {
                    t.background = null
                    t.setTextColor(colText)
                }
            }
        }
        for ((i, name) in options.withIndex()) {
            val t = TextView(this).apply {
                text = name
                textSize = 14f
                gravity = Gravity.CENTER
                setPadding(0, dp(10), 0, dp(10))
                setOnClickListener {
                    paint(i)
                    onPick(i)
                }
            }
            cells.add(t)
            box.addView(t, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        }
        paint(initial)
        return box
    }

    private fun saveStyle() {
        DashPrefs.saveStyle(this, appWidgetId, sizeIdx, cardsIdx, calm)
        redraw()
    }

    private fun describe(key: String): String = when (key) {
        "servers" -> "Alle servers met CPU, RAM en schijf"
        "attention" -> "Wat aandacht nodig heeft"
        "links" -> "Links: " + linksLabel() + "  ›"
        "temp" -> "Temperaturen, de warmste bovenaan"
        "backups" -> "Wanneer de laatste backups waren"
        "kuma" -> "Uptime Kuma: wat rood is"
        "network" -> "Totale bandbreedte van alle servers"
        "shortcuts" -> "Knoppen: " + shortcutsLabel() + "  ›"
        else -> ""
    }

    private fun linksLabel(): String = when {
        linksSource == "starred" -> "favoriete links"
        linksSource == "all" -> "alle links"
        linksSource.startsWith("group:") -> "groep " + linksSource.removePrefix("group:")
        else -> linksSource
    }

    private fun shortcutsLabel(): String {
        val names = shortcuts.map { DashPrefs.SHORTCUT_NAMES[it] ?: it }
        return if (names.isEmpty()) "geen" else names.joinToString(", ")
    }

    private fun renderList() {
        listBox.removeAllViews()
        val onCount = order.count { enabled.contains(it) }
        for ((i, key) in order.withIndex()) {
            if (i == onCount && i < order.size) {
                listBox.addView(TextView(this).apply {
                    text = "UIT"
                    textSize = 12f
                    setTextColor(colSub)
                    setPadding(dp(4), dp(14), 0, dp(8))
                })
            }
            listBox.addView(blockRow(key, i, i < onCount, onCount))
        }
    }

    private fun blockRow(key: String, index: Int, on: Boolean, onCount: Int): LinearLayout {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = rounded(colCard, 14)
            setPadding(dp(14), dp(10), dp(8), dp(10))
            alpha = if (on) 1f else 0.65f
        }
        val lp = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
        lp.bottomMargin = dp(8)
        row.layoutParams = lp

        val texts = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        texts.addView(TextView(this).apply {
            text = DashPrefs.NAMES[key] ?: key
            textSize = 16f
            setTextColor(colText)
        })
        val sub = TextView(this).apply {
            text = describe(key)
            textSize = 12f
            setTextColor(if (key == "links" || key == "shortcuts") colAccent else colSub)
            setPadding(0, dp(2), 0, 0)
        }
        if (key == "links") texts.setOnClickListener { chooseLinks() }
        if (key == "shortcuts") texts.setOnClickListener { chooseShortcuts() }
        texts.addView(sub)
        row.addView(texts, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))

        if (on) {
            row.addView(arrow("▲", index > 0) { move(index, -1) })
            row.addView(arrow("▼", index < onCount - 1) { move(index, 1) })
        }
        val sw = Switch(this).apply {
            isChecked = on
            if (Build.VERSION.SDK_INT >= 23) {
                val states = arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf())
                thumbTintList = ColorStateList(
                    states, intArrayOf(colAccent, Color.parseColor("#B0B0B8"))
                )
                trackTintList = ColorStateList(
                    states, intArrayOf(Color.parseColor("#663DDC84"), Color.parseColor("#3A3A42"))
                )
            }
            setOnCheckedChangeListener { _, checked -> toggle(key, checked) }
        }
        val slp = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT)
        slp.leftMargin = dp(6)
        row.addView(sw, slp)
        return row
    }

    private fun toggle(key: String, checked: Boolean) {
        order.remove(key)
        val onCount = order.count { enabled.contains(it) }
        if (checked) {
            enabled.add(key)
            order.add(onCount, key)
        } else {
            enabled.remove(key)
            order.add(key)
        }
        renderList()
    }

    private fun arrow(symbol: String, active: Boolean, onTap: () -> Unit): TextView = TextView(this).apply {
        text = symbol
        textSize = 18f
        gravity = Gravity.CENTER
        setTextColor(if (active) colText else Color.parseColor("#44444C"))
        setPadding(dp(12), dp(8), dp(12), dp(8))
        if (active) setOnClickListener { onTap() }
    }

    private fun move(index: Int, delta: Int) {
        val target = index + delta
        if (target < 0 || target >= order.size) return
        val item = order.removeAt(index)
        order.add(target, item)
        renderList()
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
                renderList()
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
                renderList()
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
        DashPrefs.saveStyle(this, appWidgetId, sizeIdx, cardsIdx, calm)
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
