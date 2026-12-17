package com.beszel.beszel_pro

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Settings of the dashboard widgets (what to show and in which order), one set per widget. */
object DashPrefs {
    const val PREFS = "haven_dash_prefs"
    val ALL = listOf("servers", "attention", "links", "temp", "backups", "kuma", "network", "shortcuts")
    val NAMES = mapOf(
        "servers" to "Servers",
        "attention" to "Let op",
        "links" to "Links",
        "temp" to "Temperatuur",
        "backups" to "Backups",
        "kuma" to "Monitoren (Uptime Kuma)",
        "network" to "Bandbreedte",
        "shortcuts" to "Snelknoppen",
    )
    val SHORTCUTS = listOf("vpn", "overview", "infra", "links", "terminal")
    val SHORTCUT_NAMES = mapOf(
        "vpn" to "VPN",
        "overview" to "Overzicht",
        "infra" to "Infra",
        "links" to "Links",
        "terminal" to "Terminal",
    )
    private const val DEFAULT_BLOCKS = "servers,attention,links"
    private const val DEFAULT_SHORTCUTS = "vpn,terminal,infra"

    private fun p(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun blocks(c: Context, id: Int): List<String> =
        (p(c).getString("blocks_$id", DEFAULT_BLOCKS) ?: DEFAULT_BLOCKS).split(",").filter { it in ALL }

    fun isConfigured(c: Context, id: Int): Boolean = p(c).contains("blocks_$id")

    fun linksSource(c: Context, id: Int): String = p(c).getString("links_$id", "starred") ?: "starred"

    fun shortcuts(c: Context, id: Int): List<String> =
        (p(c).getString("shortcuts_$id", DEFAULT_SHORTCUTS) ?: DEFAULT_SHORTCUTS)
            .split(",").filter { it in SHORTCUTS }.take(4)

    class Style(val scale: Float, val costF: Float, val cards: Int, val calm: Boolean)

    /** size 0/1/2 = small/normal/large, cards 0/1/2 = off/light/dark, calm = green numbers turn grey. */
    fun sizeIndex(c: Context, id: Int): Int = p(c).getInt("size_$id", 1).coerceIn(0, 2)
    fun cardsIndex(c: Context, id: Int): Int = p(c).getInt("cards_$id", 2).coerceIn(0, 2)
    fun calm(c: Context, id: Int): Boolean = p(c).getBoolean("calm_$id", true)

    fun style(c: Context, id: Int): Style {
        val size = sizeIndex(c, id)
        val scale = floatArrayOf(0.85f, 0.92f, 1.05f)[size]
        val costF = floatArrayOf(0.92f, 1.0f, 1.14f)[size]
        return Style(scale, costF, cardsIndex(c, id), calm(c, id))
    }

    fun saveStyle(c: Context, id: Int, size: Int, cards: Int, calm: Boolean) {
        p(c).edit().putInt("size_$id", size).putInt("cards_$id", cards).putBoolean("calm_$id", calm).apply()
    }

    fun save(c: Context, id: Int, blocks: List<String>, linksSource: String, shortcuts: List<String>) {
        p(c).edit()
            .putString("blocks_$id", blocks.joinToString(","))
            .putString("links_$id", linksSource)
            .putString("shortcuts_$id", shortcuts.take(4).joinToString(","))
            .apply()
    }

    fun remove(c: Context, ids: IntArray) {
        val e = p(c).edit()
        for (id in ids) {
            e.remove("blocks_$id")
            e.remove("links_$id")
            e.remove("shortcuts_$id")
            e.remove("size_$id")
            e.remove("cards_$id")
            e.remove("calm_$id")
        }
        e.apply()
    }
}

/** Reads the Uptime Kuma status page (same page the app uses for the Monitoren tab). */
object DashKuma {
    data class Result(val total: Int, val bad: List<String>)

    private fun getJson(url: String): JSONObject {
        val conn = URL(url).openConnection() as HttpURLConnection
        try {
            conn.connectTimeout = 5000
            conn.readTimeout = 6000
            if (conn.responseCode != 200) throw IllegalStateException("HTTP " + conn.responseCode)
            return JSONObject(conn.inputStream.bufferedReader().use { it.readText() })
        } finally {
            conn.disconnect()
        }
    }

    fun fetch(c: Context): Result? {
        val fp = c.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        var base = (fp.getString("flutter.kuma_url", "") ?: "").trim().trimEnd('/')
        if (base.isEmpty()) base = "http://192.168.178.62:3001"
        if (!base.contains("://")) base = "http://$base"
        val slug = (fp.getString("flutter.kuma_slug", "") ?: "").trim()
        if (slug.isEmpty()) return null
        val s = URLEncoder.encode(slug, "UTF-8")
        val page = getJson("$base/api/status-page/$s")
        val beats = getJson("$base/api/status-page/heartbeat/$s")
        val heartbeats = beats.optJSONObject("heartbeatList")
        var total = 0
        val bad = ArrayList<String>()
        val groups = page.optJSONArray("publicGroupList") ?: return Result(0, bad)
        for (gi in 0 until groups.length()) {
            val monitors = groups.getJSONObject(gi).optJSONArray("monitorList") ?: continue
            for (mi in 0 until monitors.length()) {
                val m = monitors.getJSONObject(mi)
                total++
                val list = heartbeats?.optJSONArray(m.optInt("id").toString())
                if (list != null && list.length() > 0) {
                    val status = list.getJSONObject(list.length() - 1).optInt("status", -1)
                    if (status != 1 && status != 3) bad.add(m.optString("name"))
                }
            }
        }
        return Result(total, bad)
    }
}

/** One widget that can show several blocks (servers, attention, links, ...) in a chosen order. */
class DashWidgetProvider : HubWidgetProvider() {

    override val refreshAction: String = ACTION_REFRESH

    override fun refresh(context: Context): Boolean {
        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(ComponentName(context, DashWidgetProvider::class.java))
        if (ids.isEmpty()) return true

        val wanted = HashSet<String>()
        for (id in ids) wanted.addAll(DashPrefs.blocks(context, id))

        var fresh = true
        var error: String? = null
        var systems: List<HubApi.Sys> = emptyList()
        var stale: Long? = null
        if (wanted.contains("servers") || wanted.contains("temp") || wanted.contains("network")) {
            try {
                val pair = HubApi.systemsCached(context)
                systems = pair.first
                stale = pair.second
                if (stale != null) fresh = false
            } catch (e: HubApi.HubException) {
                error = e.message ?: "Fout"
                fresh = false
            }
        }
        var attention: AttentionData.Result? = null
        if (wanted.contains("attention") && error == null) {
            try {
                val r = AttentionData.compute(context)
                attention = r
                if (r.staleSince != null) fresh = false
            } catch (e: HubApi.HubException) {
                error = e.message ?: "Fout"
                fresh = false
            } catch (_: Throwable) {
                fresh = false
            }
        }
        val backups = if (wanted.contains("backups")) readBackups(context) else emptyList()
        var kuma: DashKuma.Result? = null
        if (wanted.contains("kuma")) {
            kuma = try {
                DashKuma.fetch(context)
            } catch (_: Throwable) {
                null
            }
        }
        val data = Data(systems, stale, attention, backups, kuma, error)
        last = data
        for (id in ids) draw(context, manager, id, data)
        return fresh
    }

    /** For the settings screen: draw again with fresh data. */
    fun refreshNow(context: Context): Boolean = refresh(context)

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: android.os.Bundle?,
    ) {
        val d = last
        if (d != null) {
            draw(context, appWidgetManager, appWidgetId, d)
        } else {
            val app = context.applicationContext
            Thread {
                try {
                    refresh(app)
                } catch (_: Throwable) {
                }
            }.start()
        }
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        DashPrefs.remove(context, appWidgetIds)
    }

    data class BackupLine(val name: String, val hours: Double, val bad: Boolean, val note: String)

    class Data(
        val systems: List<HubApi.Sys>,
        val staleSince: Long?,
        val attention: AttentionData.Result?,
        val backups: List<BackupLine>,
        val kuma: DashKuma.Result?,
        val error: String?,
    )

    private class Plan(val type: String, var rows: Int, val minRows: Int, val maxRows: Int)

    private class Planned(val plans: List<Plan>, val leftover: Int)

    companion object {
        const val ACTION_REFRESH = "nl.ourhaven.monitor.DASH_REFRESH"

        @Volatile
        private var last: Data? = null

    private val SROW = intArrayOf(R.id.srow0, R.id.srow1, R.id.srow2, R.id.srow3, R.id.srow4, R.id.srow5, R.id.srow6, R.id.srow7, R.id.srow8, R.id.srow9)
    private val SDOT = intArrayOf(R.id.sdot0, R.id.sdot1, R.id.sdot2, R.id.sdot3, R.id.sdot4, R.id.sdot5, R.id.sdot6, R.id.sdot7, R.id.sdot8, R.id.sdot9)
    private val SNAME = intArrayOf(R.id.sname0, R.id.sname1, R.id.sname2, R.id.sname3, R.id.sname4, R.id.sname5, R.id.sname6, R.id.sname7, R.id.sname8, R.id.sname9)
    private val SCPU = intArrayOf(R.id.scpu0, R.id.scpu1, R.id.scpu2, R.id.scpu3, R.id.scpu4, R.id.scpu5, R.id.scpu6, R.id.scpu7, R.id.scpu8, R.id.scpu9)
    private val SMEM = intArrayOf(R.id.smem0, R.id.smem1, R.id.smem2, R.id.smem3, R.id.smem4, R.id.smem5, R.id.smem6, R.id.smem7, R.id.smem8, R.id.smem9)
    private val SDISK = intArrayOf(R.id.sdisk0, R.id.sdisk1, R.id.sdisk2, R.id.sdisk3, R.id.sdisk4, R.id.sdisk5, R.id.sdisk6, R.id.sdisk7, R.id.sdisk8, R.id.sdisk9)
    private val DAL = intArrayOf(R.id.dal0, R.id.dal1, R.id.dal2, R.id.dal3)
    private val DLROW = intArrayOf(R.id.dlrow0, R.id.dlrow1, R.id.dlrow2, R.id.dlrow3)
    private val DLCELL = intArrayOf(R.id.dlcell0, R.id.dlcell1, R.id.dlcell2, R.id.dlcell3, R.id.dlcell4, R.id.dlcell5, R.id.dlcell6, R.id.dlcell7, R.id.dlcell8, R.id.dlcell9, R.id.dlcell10, R.id.dlcell11, R.id.dlcell12, R.id.dlcell13, R.id.dlcell14, R.id.dlcell15)
    private val DLIMG = intArrayOf(R.id.dlimg0, R.id.dlimg1, R.id.dlimg2, R.id.dlimg3, R.id.dlimg4, R.id.dlimg5, R.id.dlimg6, R.id.dlimg7, R.id.dlimg8, R.id.dlimg9, R.id.dlimg10, R.id.dlimg11, R.id.dlimg12, R.id.dlimg13, R.id.dlimg14, R.id.dlimg15)
    private val DLTXT = intArrayOf(R.id.dltxt0, R.id.dltxt1, R.id.dltxt2, R.id.dltxt3, R.id.dltxt4, R.id.dltxt5, R.id.dltxt6, R.id.dltxt7, R.id.dltxt8, R.id.dltxt9, R.id.dltxt10, R.id.dltxt11, R.id.dltxt12, R.id.dltxt13, R.id.dltxt14, R.id.dltxt15)
    private val TROW = intArrayOf(R.id.tmprow0, R.id.tmprow1, R.id.tmprow2, R.id.tmprow3)
    private val TNAME = intArrayOf(R.id.tmpname0, R.id.tmpname1, R.id.tmpname2, R.id.tmpname3)
    private val TVAL = intArrayOf(R.id.tmpval0, R.id.tmpval1, R.id.tmpval2, R.id.tmpval3)
    private val BROW = intArrayOf(R.id.bakrow0, R.id.bakrow1, R.id.bakrow2, R.id.bakrow3)
    private val BNAME = intArrayOf(R.id.bakname0, R.id.bakname1, R.id.bakname2, R.id.bakname3)
    private val BVAL = intArrayOf(R.id.bakval0, R.id.bakval1, R.id.bakval2, R.id.bakval3)
    private val KNAME = intArrayOf(R.id.kname0, R.id.kname1, R.id.kname2)
    private val SC = intArrayOf(R.id.sc0, R.id.sc1, R.id.sc2, R.id.sc3)

        private fun readBackups(c: Context): List<BackupLine> {
            val out = ArrayList<BackupLine>()
            try {
                val raw = BackupCheck.status(c)
                if (raw.isEmpty()) return out
                val lines = JSONObject(raw).optJSONArray("lines") ?: return out
                for (i in 0 until lines.length()) {
                    val l = lines.getJSONObject(i)
                    out.add(
                        BackupLine(
                            l.optString("name"),
                            l.optDouble("hours", -1.0),
                            l.optBoolean("bad"),
                            l.optString("note"),
                        )
                    )
                }
            } catch (_: Throwable) {
            }
            return out
        }

        private fun favorites(c: Context): Set<String> = try {
            val fp = c.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            (fp.getString("flutter.favorite_ids_csv", "") ?: "").split(",").filter { it.isNotBlank() }.toSet()
        } catch (_: Throwable) {
            emptySet()
        }

        /** Problems first (offline, or something red), then favourites, then by name. */
        private fun sortedServers(c: Context, systems: List<HubApi.Sys>): List<HubApi.Sys> {
            val fav = favorites(c)
            fun rank(s: HubApi.Sys): Int {
                if (s.status == "down") return 0
                val red = (s.cpu ?: 0.0) >= 90 || (s.mem ?: 0.0) >= 90 || (s.disk ?: 0.0) >= 90
                return if (red) 1 else 2
            }
            return systems.sortedWith(
                compareBy<HubApi.Sys>({ rank(it) }, { if (fav.contains(it.id)) 0 else 1 }, { it.name.lowercase() })
            )
        }

        private fun chosenLinks(c: Context, id: Int): List<LinksData.Link> {
            val all = LinksData.read(c).second
            val source = DashPrefs.linksSource(c, id)
            return when {
                source == "all" -> all
                source.startsWith("group:") -> all.filter { it.group == source.removePrefix("group:") }
                else -> all.filter { it.starred }
            }
        }

        // Heights in dp (rough, used to decide how many rows fit).
        private fun cost(type: String, rows: Int, cf: Float): Int = when (type) {
            "servers" -> ((22 + 14 + 19 * rows) * cf).toInt() + 6
            "attention" -> ((20 + 16 * rows) * cf).toInt() + 6
            "links" -> 58 * rows + 6
            "temp", "backups" -> ((20 + 17 * rows) * cf).toInt() + 6
            "kuma" -> ((20 + 16 * rows) * cf).toInt() + 6
            "network" -> 26
            "shortcuts" -> 42
            else -> 0
        }

        private fun plan(c: Context, id: Int, blocks: List<String>, data: Data, availableDp: Int, st: DashPrefs.Style): Planned {
            val plans = ArrayList<Plan>()
            for (b in blocks) {
                val p = when (b) {
                    "servers" -> {
                        val n = data.systems.size.coerceAtMost(10)
                        Plan(b, if (n > 0) 1 else 0, if (n > 0) 1 else 0, n)
                    }
                    "attention" -> {
                        val n = (data.attention?.lines?.size ?: 0).coerceAtMost(4)
                        Plan(b, 0, 0, n)
                    }
                    "links" -> {
                        val k = chosenLinks(c, id).size
                        val rows = ((k + 3) / 4).coerceIn(1, 4)
                        Plan(b, 1, 1, rows)
                    }
                    "temp" -> {
                        val n = data.systems.count { it.temp != null }.coerceIn(1, 4)
                        Plan(b, 1, 1, n)
                    }
                    "backups" -> {
                        val n = data.backups.size.coerceIn(1, 4)
                        Plan(b, 1, 1, n)
                    }
                    "kuma" -> Plan(b, 0, 0, (data.kuma?.bad?.size ?: 0).coerceAtMost(3))
                    else -> Plan(b, 0, 0, 0)
                }
                plans.add(p)
            }
            fun total(): Int {
                var t = 0
                for (p in plans) t += cost(p.type, p.rows, st.costF)
                if (plans.size > 1) t += (if (st.cards > 0) 6 else 11) * (plans.size - 1)
                if (st.cards > 0) t += 16 * plans.size
                return t
            }
            // Too small for everything: drop blocks from the bottom.
            for (p in plans) p.rows = p.minRows
            while (plans.size > 1 && total() > availableDp) plans.removeAt(plans.size - 1)
            // Grow the blocks one row at a time, top to bottom, while there is room.
            var used = total()
            var grew = true
            while (grew) {
                grew = false
                for (p in plans) {
                    if (p.rows < p.maxRows) {
                        val delta = cost(p.type, p.rows + 1, st.costF) - cost(p.type, p.rows, st.costF)
                        if (used + delta <= availableDp) {
                            p.rows++
                            used += delta
                            grew = true
                        }
                    }
                }
            }
            return Planned(plans, (availableDp - used).coerceAtLeast(0))
        }

        private val SP = android.util.TypedValue.COMPLEX_UNIT_SP
        private val CALM = Color.parseColor("#AEB6C2")

        /** Calm mode: normal (green) numbers become grey; only orange and red stand out. */
        private fun calm(color: Int, st: DashPrefs.Style): Int =
            if (st.calm && color == WidgetDraw.COLOR_OK) CALM else color

        /** Vertical padding of a row: [base] dp plus half of the extra room on top and bottom. */
        private fun rowPad(context: Context, v: RemoteViews, id: Int, base: Int, ex: Int) {
            val d = context.resources.displayMetrics.density
            val px = ((base + ex / 2f) * d).toInt()
            v.setViewPadding(id, 0, px, 0, px)
        }

        private fun size(v: RemoteViews, id: Int, base: Float, st: DashPrefs.Style) {
            v.setTextViewTextSize(id, SP, base * st.scale)
        }

        private fun size(v: RemoteViews, ids: IntArray, base: Float, st: DashPrefs.Style) {
            for (i in ids) v.setTextViewTextSize(i, SP, base * st.scale)
        }

        fun draw(context: Context, manager: AppWidgetManager, id: Int, data: Data) {
            try {
                drawInner(context, manager, id, data)
            } catch (_: Throwable) {
                // Never crash the widget process.
            }
        }

        private fun appIntent(context: Context, code: Int, tab: String?, system: String?): PendingIntent {
            val intent = Intent(context, MainActivity::class.java)
                .setAction(Intent.ACTION_VIEW)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            if (tab != null) intent.putExtra("tab", tab)
            if (system != null) intent.putExtra("system", system)
            return PendingIntent.getActivity(
                context, code, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        private fun colored(text: String, color: Int): CharSequence {
            val sb = SpannableStringBuilder(text)
            sb.setSpan(ForegroundColorSpan(color), 0, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            return sb
        }

        private fun percent(v: Double?): String = if (v == null) "–" else "${v.toInt()}%"

        private fun formatRate(bytesPerSecond: Double): String {
            val nl = Locale("nl")
            return when {
                bytesPerSecond >= 1024.0 * 1024.0 -> String.format(nl, "%.1f MB/s", bytesPerSecond / (1024.0 * 1024.0))
                bytesPerSecond >= 1024.0 -> String.format(nl, "%.1f KB/s", bytesPerSecond / 1024.0)
                else -> String.format(nl, "%.0f B/s", bytesPerSecond)
            }
        }

        private fun formatAge(hours: Double): String = when {
            hours < 0 -> ""
            hours < 1 -> "zojuist"
            hours < 48 -> "${hours.toInt()} u geleden"
            else -> "${(hours / 24).toInt()} d geleden"
        }

        private fun drawInner(context: Context, manager: AppWidgetManager, id: Int, data: Data) {
            val pkg = context.packageName
            val views = RemoteViews(pkg, R.layout.widget_dash)
            views.removeAllViews(R.id.dash_container)
            WidgetBg.apply(context, views, R.id.dash_bg, id)

            val blocks = DashPrefs.blocks(context, id)
            val open = appIntent(context, id * 1000 + 999, null, null)

            if (data.error != null) {
                views.setViewVisibility(R.id.dash_message, View.VISIBLE)
                views.setTextViewText(R.id.dash_message, data.error)
                views.setOnClickPendingIntent(R.id.dash_message, open)
                manager.updateAppWidget(id, views)
                return
            }
            if (blocks.isEmpty()) {
                views.setViewVisibility(R.id.dash_message, View.VISIBLE)
                views.setTextViewText(R.id.dash_message, "Kies bij de instellingen van de widget welke blokken je wilt zien.")
                manager.updateAppWidget(id, views)
                return
            }
            views.setViewVisibility(R.id.dash_message, View.GONE)

            val options = manager.getAppWidgetOptions(id)
            val minHeight = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 250)
            val maxHeight = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, minHeight)
            val portrait = context.resources.configuration.orientation ==
                android.content.res.Configuration.ORIENTATION_PORTRAIT
            val available = (if (portrait && maxHeight > 0) maxHeight else minHeight) - 28
            val st = DashPrefs.style(context, id)
            val planned = plan(context, id, blocks, data, available, st)
            val plans = planned.plans
            val density = context.resources.displayMetrics.density
            val pad = if (st.cards > 0) (8 * density).toInt() else 0
            // Spare room: first spread over the rows (more air between rows, bigger logos), up to a limit per block.
            val caps = mapOf("servers" to 16, "links" to 50, "attention" to 8, "temp" to 8, "backups" to 8, "kuma" to 8)
            val extra = HashMap<String, Int>()
            var remaining = planned.leftover - 4
            val active = plans.filter { it.rows > 0 && caps.containsKey(it.type) }
            if (remaining > 0 && active.isNotEmpty()) {
                var pool = remaining
                for (round in 0 until 3) {
                    val units = active.filter { (extra[it.type] ?: 0) < caps[it.type]!! }.sumOf { it.rows }
                    if (units == 0 || pool <= 0) break
                    val per = pool / units
                    if (per <= 0) break
                    for (q in active) {
                        val cur = extra[q.type] ?: 0
                        val cap = caps[q.type]!!
                        if (cur < cap) {
                            val add = minOf(per, cap - cur)
                            extra[q.type] = cur + add
                            pool -= add * q.rows
                        }
                    }
                }
                remaining = pool
            }
            // What is still left goes to the links block (or the last block): its card grows, content centred.
            val fillIndex = if (st.cards > 0 && remaining >= 20) {
                val li = plans.indexOfFirst { it.type == "links" }
                if (li >= 0) li else plans.size - 1
            } else -1

            for ((index, p) in plans.withIndex()) {
                if (index > 0) {
                    views.addView(
                        R.id.dash_container,
                        RemoteViews(pkg, if (st.cards > 0) R.layout.blk_gap else R.layout.blk_divider)
                    )
                }
                val child = when (p.type) {
                    "servers" -> serversBlock(context, id, data, p.rows, st, extra[p.type] ?: 0)
                    "attention" -> attentionBlock(context, id, data, p.rows, st, extra[p.type] ?: 0)
                    "links" -> linksBlock(context, id, p.rows, st, extra[p.type] ?: 0)
                    "temp" -> tempBlock(context, data, p.rows, st, extra[p.type] ?: 0)
                    "backups" -> backupsBlock(context, data, p.rows, st, extra[p.type] ?: 0)
                    "kuma" -> kumaBlock(context, id, data, p.rows, st, extra[p.type] ?: 0)
                    "network" -> networkBlock(context, id, data, st)
                    "shortcuts" -> shortcutsBlock(context, id, st)
                    else -> null
                }
                if (child != null) {
                    val card = RemoteViews(pkg, if (index == fillIndex) R.layout.blk_card_fill else R.layout.blk_card)
                    card.setViewPadding(R.id.dash_card, pad, pad, pad, pad)
                    if (st.cards > 0) {
                        card.setInt(
                            R.id.dash_card,
                            "setBackgroundResource",
                            if (st.cards == 1) R.drawable.dash_card_light else R.drawable.dash_card_dark
                        )
                    }
                    card.addView(R.id.dash_card, child)
                    views.addView(R.id.dash_container, card)
                }
            }
            manager.updateAppWidget(id, views)
        }

        private fun serversBlock(context: Context, id: Int, data: Data, rows: Int, st: DashPrefs.Style, ex: Int): RemoteViews {
            val v = RemoteViews(context.packageName, R.layout.blk_servers)
            size(v, R.id.srv_title, 15f, st)
            size(v, R.id.srv_time, 12f, st)
            val all = data.systems
            val up = all.count { it.status == "up" }
            val countColor = when {
                all.any { it.status == "down" } -> WidgetDraw.COLOR_BAD
                up == all.size -> WidgetDraw.COLOR_OK
                else -> WidgetDraw.COLOR_WARN
            }
            val title = SpannableStringBuilder("Servers  ")
            val start = title.length
            title.append("$up/${all.size} online")
            title.setSpan(ForegroundColorSpan(countColor), start, title.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            v.setTextViewText(R.id.srv_title, title)
            val time = SimpleDateFormat("HH:mm", Locale.getDefault())
            if (data.staleSince != null) {
                v.setTextViewText(R.id.srv_time, "bijgewerkt " + time.format(Date(data.staleSince)))
                v.setTextColor(R.id.srv_time, WidgetDraw.COLOR_WARN)
            } else {
                v.setTextViewText(R.id.srv_time, time.format(Date()))
            }
            val sorted = sortedServers(context, all)
            for (i in 0 until 10) {
                if (i >= rows || i >= sorted.size) {
                    v.setViewVisibility(SROW[i], View.GONE)
                    continue
                }
                val s = sorted[i]
                v.setViewVisibility(SROW[i], View.VISIBLE)
                rowPad(context, v, SROW[i], 2, ex)
                val dot = when (s.status) {
                    "up" -> WidgetDraw.COLOR_OK
                    "down" -> WidgetDraw.COLOR_BAD
                    else -> WidgetDraw.COLOR_MUTED
                }
                v.setTextColor(SDOT[i], dot)
                size(v, SNAME[i], 13f, st)
                size(v, SCPU[i], 13f, st)
                size(v, SMEM[i], 13f, st)
                size(v, SDISK[i], 13f, st)
                v.setTextViewText(SNAME[i], s.name)
                val down = s.status == "down"
                v.setTextViewText(SCPU[i], if (down) "–" else percent(s.cpu))
                v.setTextViewText(SMEM[i], if (down) "–" else percent(s.mem))
                v.setTextViewText(SDISK[i], if (down) "–" else percent(s.disk))
                v.setTextColor(SCPU[i], if (down) WidgetDraw.COLOR_MUTED else calm(WidgetDraw.usageColor(s.cpu), st))
                v.setTextColor(SMEM[i], if (down) WidgetDraw.COLOR_MUTED else calm(WidgetDraw.usageColor(s.mem), st))
                v.setTextColor(SDISK[i], if (down) WidgetDraw.COLOR_MUTED else calm(WidgetDraw.usageColor(s.disk), st))
                v.setOnClickPendingIntent(SROW[i], appIntent(context, id * 1000 + 100 + i, null, s.id))
            }
            return v
        }

        private fun attentionBlock(context: Context, id: Int, data: Data, rows: Int, st: DashPrefs.Style, ex: Int): RemoteViews {
            val v = RemoteViews(context.packageName, R.layout.blk_attention)
            size(v, R.id.dat_title, 13f, st)
            size(v, R.id.dat_status, 13f, st)
            size(v, DAL, 12f, st)
            val lines = data.attention?.lines ?: emptyList()
            if (lines.isEmpty()) {
                v.setTextViewText(R.id.dat_status, colored("✓ Alles in orde", WidgetDraw.COLOR_OK))
            } else {
                val worst = lines.maxOf { it.level }
                v.setTextViewText(
                    R.id.dat_status,
                    colored("${lines.size} " + (if (lines.size == 1) "ding" else "dingen"), if (worst >= 2) WidgetDraw.COLOR_BAD else WidgetDraw.COLOR_WARN)
                )
            }
            for (i in 0 until 4) {
                val line = if (i < rows) lines.getOrNull(i) else null
                if (line == null) {
                    v.setViewVisibility(DAL[i], View.GONE)
                } else {
                    v.setViewVisibility(DAL[i], View.VISIBLE)
                    rowPad(context, v, DAL[i], 1, ex)
                    val more = if (i == rows - 1 && lines.size > rows) "  +${lines.size - rows}" else ""
                    v.setTextViewText(DAL[i], line.text + more)
                    v.setTextColor(DAL[i], if (line.level >= 2) WidgetDraw.COLOR_BAD else WidgetDraw.COLOR_WARN)
                }
            }
            v.setOnClickPendingIntent(R.id.att_block, appIntent(context, id * 1000 + 990, null, null))
            return v
        }

        private fun linksBlock(context: Context, id: Int, rows: Int, st: DashPrefs.Style, ex: Int): RemoteViews {
            val v = RemoteViews(context.packageName, R.layout.blk_links)
            size(v, DLTXT, 10f, st)
            val chosen = chosenLinks(context, id)
            val shown = chosen.take(rows * 4)
            if (chosen.isEmpty()) {
                v.setViewVisibility(R.id.dlmsg, View.VISIBLE)
                v.setTextViewText(R.id.dlmsg, "Geen links. Zet in de app een ster bij een link, of kies een groep.")
            } else {
                v.setViewVisibility(R.id.dlmsg, View.GONE)
            }
            val rowsUsed = if (shown.isEmpty()) 0 else (shown.size + 3) / 4
            val bigger = ex > 0 && android.os.Build.VERSION.SDK_INT >= 31
            val imgDp = minOf(72, 36 + (ex * 0.7f).toInt()).toFloat()
            for (r in 0 until 4) {
                v.setViewVisibility(DLROW[r], if (r < rowsUsed) View.VISIBLE else View.GONE)
                if (bigger && r < rowsUsed) {
                    v.setViewLayoutHeight(DLROW[r], (58 + ex).toFloat(), android.util.TypedValue.COMPLEX_UNIT_DIP)
                }
                for (c in 0 until 4) {
                    val i = r * 4 + c
                    if (i >= shown.size) {
                        v.setViewVisibility(DLCELL[i], View.INVISIBLE)
                        continue
                    }
                    val link = shown[i]
                    v.setViewVisibility(DLCELL[i], View.VISIBLE)
                    if (bigger) {
                        v.setViewLayoutWidth(DLIMG[i], imgDp, android.util.TypedValue.COMPLEX_UNIT_DIP)
                        v.setViewLayoutHeight(DLIMG[i], imgDp, android.util.TypedValue.COMPLEX_UNIT_DIP)
                    }
                    v.setImageViewBitmap(DLIMG[i], LinksWidgetProvider.logoBitmap(context, link))
                    v.setTextViewText(DLTXT[i], link.name)
                    v.setOnClickPendingIntent(DLCELL[i], LinksWidgetProvider.openUrl(context, id * 1000 + 200 + i, link.url))
                }
            }
            return v
        }

        private fun tempBlock(context: Context, data: Data, rows: Int, st: DashPrefs.Style, ex: Int): RemoteViews {
            val v = RemoteViews(context.packageName, R.layout.blk_temp)
            size(v, R.id.tmp_title, 13f, st)
            size(v, TNAME, 12f, st)
            size(v, TVAL, 12f, st)
            val list = data.systems.filter { it.temp != null && it.status != "down" }.sortedByDescending { it.temp }
            if (list.isEmpty()) {
                v.setTextViewText(R.id.tmp_title, "Temperatuur  –")
            }
            for (i in 0 until 4) {
                val s = if (i < rows) list.getOrNull(i) else null
                if (s == null) {
                    v.setViewVisibility(TROW[i], View.GONE)
                } else {
                    v.setViewVisibility(TROW[i], View.VISIBLE)
                    rowPad(context, v, TROW[i], 1, ex)
                    v.setTextViewText(TNAME[i], s.name)
                    v.setTextViewText(TVAL[i], "${s.temp!!.toInt()} °C")
                    v.setTextColor(TVAL[i], calm(WidgetDraw.tempColor(s.temp), st))
                }
            }
            return v
        }

        private fun backupsBlock(context: Context, data: Data, rows: Int, st: DashPrefs.Style, ex: Int): RemoteViews {
            val v = RemoteViews(context.packageName, R.layout.blk_backups)
            size(v, R.id.bak_title, 13f, st)
            size(v, BNAME, 12f, st)
            size(v, BVAL, 12f, st)
            val list = data.backups.sortedByDescending { it.bad }
            if (list.isEmpty()) {
                v.setTextViewText(R.id.bak_title, "Backups  geen gegevens")
            }
            for (i in 0 until 4) {
                val b = if (i < rows) list.getOrNull(i) else null
                if (b == null) {
                    v.setViewVisibility(BROW[i], View.GONE)
                } else {
                    v.setViewVisibility(BROW[i], View.VISIBLE)
                    rowPad(context, v, BROW[i], 1, ex)
                    v.setTextViewText(BNAME[i], b.name)
                    val text = if (b.hours >= 0) formatAge(b.hours) else b.note
                    v.setTextViewText(BVAL[i], text)
                    v.setTextColor(BVAL[i], if (b.bad) WidgetDraw.COLOR_BAD else calm(WidgetDraw.COLOR_OK, st))
                }
            }
            return v
        }

        private fun kumaBlock(context: Context, id: Int, data: Data, rows: Int, st: DashPrefs.Style, ex: Int): RemoteViews {
            val v = RemoteViews(context.packageName, R.layout.blk_kuma)
            size(v, R.id.kum_title, 13f, st)
            size(v, R.id.kum_summary, 13f, st)
            size(v, KNAME, 12f, st)
            val k = data.kuma
            if (k == null) {
                v.setTextViewText(R.id.kum_summary, colored("niet bereikbaar", WidgetDraw.COLOR_MUTED))
            } else if (k.bad.isEmpty()) {
                v.setTextViewText(R.id.kum_summary, colored("${k.total} van ${k.total} groen", WidgetDraw.COLOR_OK))
            } else {
                v.setTextViewText(
                    R.id.kum_summary,
                    colored("${k.total - k.bad.size} van ${k.total} groen", WidgetDraw.COLOR_BAD)
                )
            }
            for (i in 0 until 3) {
                val name = if (i < rows) k?.bad?.getOrNull(i) else null
                if (name == null) {
                    v.setViewVisibility(KNAME[i], View.GONE)
                } else {
                    v.setViewVisibility(KNAME[i], View.VISIBLE)
                    rowPad(context, v, KNAME[i], 1, ex)
                    v.setTextViewText(KNAME[i], "● $name")
                }
            }
            v.setOnClickPendingIntent(R.id.kum_block, appIntent(context, id * 1000 + 991, "infra", null))
            return v
        }

        private fun networkBlock(context: Context, id: Int, data: Data, st: DashPrefs.Style): RemoteViews {
            val v = RemoteViews(context.packageName, R.layout.blk_network)
            size(v, R.id.net_title, 13f, st)
            size(v, R.id.net_value, 13f, st)
            val total = data.systems.filter { it.status == "up" }.sumOf { it.bw ?: 0.0 }
            v.setTextViewText(R.id.net_value, formatRate(total))
            v.setOnClickPendingIntent(R.id.net_block, appIntent(context, id * 1000 + 992, null, null))
            return v
        }

        private fun shortcutsBlock(context: Context, id: Int, st: DashPrefs.Style): RemoteViews {
            val v = RemoteViews(context.packageName, R.layout.blk_shortcuts)
            size(v, SC, 12f, st)
            val keys = DashPrefs.shortcuts(context, id)
            for (i in 0 until 4) {
                val key = keys.getOrNull(i)
                if (key == null) {
                    v.setViewVisibility(SC[i], View.GONE)
                    continue
                }
                v.setViewVisibility(SC[i], View.VISIBLE)
                v.setTextViewText(SC[i], DashPrefs.SHORTCUT_NAMES[key] ?: key)
                val pending: PendingIntent = if (key == "vpn") {
                    val launch = context.packageManager.getLaunchIntentForPackage("com.wireguard.android")
                    if (launch != null) {
                        launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        PendingIntent.getActivity(
                            context, id * 1000 + 300 + i, launch,
                            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                        )
                    } else {
                        appIntent(context, id * 1000 + 300 + i, null, null)
                    }
                } else {
                    appIntent(context, id * 1000 + 300 + i, key, null)
                }
                v.setOnClickPendingIntent(SC[i], pending)
            }
            return v
        }
    }
}
