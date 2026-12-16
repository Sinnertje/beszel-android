package com.beszel.beszel_pro

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.net.Uri
import android.os.Build
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File

/** Reads the links the Flutter app keeps in SharedPreferences (`links_v2`). */
object LinksData {
    data class Link(
        val name: String,
        val url: String,
        val logo: String?,
        val group: String,
        val starred: Boolean,
    )

    fun read(context: Context): Pair<List<String>, List<Link>> {
        val groups = ArrayList<String>()
        val links = ArrayList<Link>()
        try {
            val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val raw = prefs.getString("flutter.links_v2", null) ?: return Pair(groups, links)
            val obj = JSONObject(raw)
            val ga = obj.optJSONArray("groups")
            if (ga != null) {
                for (i in 0 until ga.length()) groups.add(ga.getString(i))
            }
            val ia = obj.optJSONArray("items")
            if (ia != null) {
                for (i in 0 until ia.length()) {
                    val o = ia.getJSONObject(i)
                    links.add(
                        Link(
                            name = o.optString("name"),
                            url = o.optString("url"),
                            logo = if (o.isNull("logo")) null else o.getString("logo"),
                            group = o.optString("group"),
                            starred = o.optBoolean("starred", false),
                        )
                    )
                }
            }
        } catch (_: Throwable) {
        }
        return Pair(groups, links)
    }
}

/** Home-screen widget with shortcuts: the links of one group, or the starred links. */
class LinksWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) draw(context, appWidgetManager, id)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: android.os.Bundle?,
    ) {
        draw(context, appWidgetManager, appWidgetId)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        val edit = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
        for (id in appWidgetIds) {
            edit.remove(KEY_SOURCE + id)
            edit.remove(KEY_STYLE + id)
        }
        edit.apply()
    }

    companion object {
        const val PREFS = "haven_links_widget_prefs"
        const val KEY_SOURCE = "source_"
        const val KEY_STYLE = "style_"
        private const val CELLS_PER_ROW = 6
        private const val MAX_ROWS = 5

        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, LinksWidgetProvider::class.java))
            for (id in ids) draw(context, manager, id)
        }

        fun draw(context: Context, manager: AppWidgetManager, id: Int) {
            try {
                drawInner(context, manager, id)
            } catch (_: Throwable) {
                // Never crash the widget process.
            }
        }

        private fun drawInner(context: Context, manager: AppWidgetManager, id: Int) {
            val views = RemoteViews(context.packageName, R.layout.widget_links)
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val source = prefs.getString(KEY_SOURCE + id, "starred") ?: "starred"
            val icons = (prefs.getString(KEY_STYLE + id, "full") ?: "full") == "icons"
            val isGroup = source.startsWith("group:")
            val groupName = source.removePrefix("group:")

            val all = LinksData.read(context).second
            val isAll = source == "all"
            val chosen = when {
                isAll -> all
                isGroup -> all.filter { it.group == groupName }
                else -> all.filter { it.starred }
            }
            

            val columns = if (icons) CELLS_PER_ROW else 4
            val options = manager.getAppWidgetOptions(id)
            val minHeight = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 110)
            val available = minHeight - 30
            val rowsAllowed = ((available + 6) / 40).coerceIn(1, MAX_ROWS)
            val capacity = rowsAllowed * columns
            val shown = chosen.take(capacity)
            val baseTitle = if (isAll) "Alle links" else if (isGroup) groupName else "Favoriete links"
            views.setTextViewText(
                R.id.links_title,
                if (chosen.size > shown.size) "$baseTitle · ${shown.size}/${chosen.size} (maak de widget groter)" else baseTitle
            )
            val rowsUsed = if (shown.isEmpty()) 0 else (shown.size + columns - 1) / columns

            if (shown.isEmpty()) {
                views.setViewVisibility(R.id.links_message, View.VISIBLE)
                views.setTextViewText(
                    R.id.links_message,
                    if (isGroup) "Deze groep is leeg." else "Geen favorieten. Zet in de app een ster bij een link."
                )
            } else {
                views.setViewVisibility(R.id.links_message, View.GONE)
            }

            val res = context.resources
            val pkg = context.packageName

            // Bigger logos and room for two-line names when the widget is taller.
            val rowH = if (rowsUsed == 0) 40f else available.toFloat() / rowsUsed
            val twoLines = !icons && rowH >= 74f
            val textH = if (icons) 0f else (if (twoLines) 30f else 15f)
            val iconDp = (rowH - textH - 6f).coerceIn(28f, 56f)
            val textSp = if (iconDp >= 40f) 12f else 10f
            for (r in 0 until MAX_ROWS) {
                val rowId = res.getIdentifier("lrow$r", "id", pkg)
                views.setViewVisibility(rowId, if (r < rowsUsed) View.VISIBLE else View.GONE)
                for (c in 0 until CELLS_PER_ROW) {
                    val idx = r * CELLS_PER_ROW + c
                    val cell = res.getIdentifier("cell$idx", "id", pkg)
                    val img = res.getIdentifier("img$idx", "id", pkg)
                    val txt = res.getIdentifier("txt$idx", "id", pkg)
                    if (c >= columns) {
                        views.setViewVisibility(cell, View.GONE)
                        continue
                    }
                    val itemIndex = r * columns + c
                    if (r >= rowsUsed || itemIndex >= shown.size) {
                        views.setViewVisibility(cell, View.INVISIBLE)
                        continue
                    }
                    val link = shown[itemIndex]
                    views.setViewVisibility(cell, View.VISIBLE)
                    views.setImageViewBitmap(img, logoBitmap(context, link))
                    views.setTextViewText(txt, link.name)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        views.setViewLayoutWidth(img, iconDp, TypedValue.COMPLEX_UNIT_DIP)
                        views.setViewLayoutHeight(img, iconDp, TypedValue.COMPLEX_UNIT_DIP)
                    }
                    views.setTextViewTextSize(txt, TypedValue.COMPLEX_UNIT_SP, textSp)
                    views.setInt(txt, "setMaxLines", if (twoLines) 2 else 1)
                    views.setViewVisibility(txt, if (icons) View.GONE else View.VISIBLE)
                    views.setOnClickPendingIntent(cell, openUrl(context, id * 100 + idx, link.url))
                }
            }

            val launch = context.packageManager.getLaunchIntentForPackage(pkg)
            if (launch != null) {
                views.setOnClickPendingIntent(
                    R.id.links_title,
                    PendingIntent.getActivity(
                        context, id * 100 + 99, launch,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                    )
                )
            }
            WidgetBg.apply(context, views, R.id.links_bg, id)
            manager.updateAppWidget(id, views)
        }

        private fun openUrl(context: Context, requestCode: Int, url: String): PendingIntent {
            val u = url.trim()
            val full = if (u.contains("://")) u else "https://$u"
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(full)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            return PendingIntent.getActivity(
                context, requestCode, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        /** The logo of a link: a bundled one, one the user added, or a letter in a circle. */
        private fun logoBitmap(context: Context, link: LinksData.Link): Bitmap {
            val size = 144
            var loaded: Bitmap? = null
            try {
                val logo = link.logo
                if (logo != null) {
                    val stream = if (logo.startsWith("file:")) {
                        val dir = File(context.getDir("flutter", Context.MODE_PRIVATE), "link_icons")
                        File(dir, logo.removePrefix("file:")).inputStream()
                    } else {
                        context.assets.open("flutter_assets/assets/link_icons/$logo.png")
                    }
                    stream.use { loaded = BitmapFactory.decodeStream(it) }
                }
            } catch (_: Throwable) {
            }
            val bmp = loaded ?: return letterBitmap(link.name, size)
            val scale = size.toFloat() / maxOf(bmp.width, bmp.height)
            if (scale >= 1f) return bmp
            return Bitmap.createScaledBitmap(
                bmp,
                (bmp.width * scale).toInt().coerceAtLeast(1),
                (bmp.height * scale).toInt().coerceAtLeast(1),
                true
            )
        }

        private fun letterBitmap(name: String, size: Int): Bitmap {
            val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            val circle = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#26262B") }
            canvas.drawCircle(size / 2f, size / 2f, size / 2f, circle)
            val text = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.WHITE
                textAlign = Paint.Align.CENTER
                textSize = size * 0.5f
                isFakeBoldText = true
            }
            val letter = name.trim().take(1).uppercase().ifEmpty { "?" }
            val y = size / 2f - (text.descent() + text.ascent()) / 2f
            canvas.drawText(letter, size / 2f, y, text)
            return bitmap
        }
    }
}
