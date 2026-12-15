package com.beszel.beszel_pro

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Home-screen widget with the status of every server in the Beszel hub.
 *
 * It reuses the hub address and login token that the Flutter app stores in
 * SharedPreferences, so the user only has to log in once, in the app.
 */
class ServerWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        // Draw the last known state right away, then fetch fresh data.
        refreshAsync(context, goAsync())
        scheduleNext(context)
    }

    override fun onEnabled(context: Context) {
        scheduleNext(context)
    }

    override fun onDisabled(context: Context) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        am.cancel(refreshIntent(context))
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_REFRESH) {
            refreshAsync(context, goAsync())
            scheduleNext(context)
        }
    }

    private fun refreshAsync(context: Context, goAsyncResult: android.content.BroadcastReceiver.PendingResult?) {
        val appContext = context.applicationContext
        Thread {
            var ok = false
            try {
                var state = load(appContext)
                if (state.message == null) {
                    ok = true
                    if (state.rows.isNotEmpty()) saveCache(appContext, state.rows)
                } else if (!state.login) {
                    // Keep showing the last known servers instead of wiping the list.
                    val cached = readCache(appContext)
                    if (cached != null) state = State(cached.first, null, staleSince = cached.second)
                }
                render(appContext, state)
            } catch (_: Throwable) {
                // Never crash the widget process; the next refresh tries again.
            } finally {
                try {
                    scheduleNext(appContext, nextDelay(appContext, ok))
                } catch (_: Throwable) {
                }
                goAsyncResult?.finish()
            }
        }.start()
    }

    private fun saveCache(context: Context, rows: List<ServerRow>) {
        val arr = JSONArray()
        for (r in rows) {
            val o = JSONObject()
            o.put("name", r.name)
            o.put("status", r.status)
            if (r.cpu != null) o.put("cpu", r.cpu)
            if (r.mem != null) o.put("mem", r.mem)
            if (r.disk != null) o.put("disk", r.disk)
            arr.put(o)
        }
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
            .putString(KEY_CACHE_ROWS, arr.toString())
            .putLong(KEY_CACHE_TIME, System.currentTimeMillis())
            .apply()
    }

    private fun readCache(context: Context): Pair<List<ServerRow>, Long>? {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_CACHE_ROWS, null) ?: return null
        val time = prefs.getLong(KEY_CACHE_TIME, 0L)
        return try {
            val arr = JSONArray(raw)
            val rows = ArrayList<ServerRow>()
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                rows.add(
                    ServerRow(
                        name = o.optString("name"),
                        status = o.optString("status"),
                        cpu = o.numberOrNull("cpu"),
                        mem = o.numberOrNull("mem"),
                        disk = o.numberOrNull("disk"),
                    )
                )
            }
            if (rows.isEmpty()) null else Pair(rows, time)
        } catch (_: Exception) {
            null
        }
    }

    /** After a failed refresh try again soon (1, 2, then 5 minutes); after a good one wait the normal interval. */
    private fun nextDelay(context: Context, ok: Boolean): Long {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        if (ok) {
            prefs.edit().putInt(KEY_FAILS, 0).apply()
            return WidgetSettings.intervalMs(context)
        }
        val n = prefs.getInt(KEY_FAILS, 0)
        prefs.edit().putInt(KEY_FAILS, n + 1).apply()
        return when (n) {
            0 -> 60_000L
            1 -> 120_000L
            else -> minOf(WidgetSettings.intervalMs(context), 300_000L)
        }
    }

    private data class ServerRow(
        val name: String,
        val status: String,
        val cpu: Double?,
        val mem: Double?,
        val disk: Double?,
    )

    private data class State(
        val rows: List<ServerRow>,
        val message: String?,
        val staleSince: Long? = null,
        val login: Boolean = false,
    )

    private fun load(context: Context): State {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val baseUrl = prefs.getString("flutter.pb_url", null)?.trim()?.trimEnd('/')
        val authRaw = prefs.getString("flutter.pb_auth", null)
        if (baseUrl.isNullOrEmpty() || authRaw.isNullOrEmpty()) {
            return State(emptyList(), "Open de app en log eerst in", login = true)
        }
        val auth = try { JSONObject(authRaw) } catch (_: Exception) { null }
        var token = auth?.optString("token").orEmpty()
        if (token.isEmpty()) return State(emptyList(), "Open de app en log eerst in", login = true)

        return try {
            var response = get("$baseUrl/api/collections/systems/records?perPage=100&sort=%2Bname&fields=id,name,status,info", token)
            if (response.first == 401 || response.first == 403) {
                val refreshed = refreshToken(baseUrl, token, auth!!)
                if (refreshed != null) {
                    token = refreshed
                    prefs.edit().putString("flutter.pb_auth", auth.toString()).apply()
                    response = get("$baseUrl/api/collections/systems/records?perPage=100&sort=%2Bname&fields=id,name,status,info", token)
                }
            }
            if (response.first == 401 || response.first == 403) {
                return State(emptyList(), "Opnieuw inloggen in de app", login = true)
            }
            if (response.first !in 200..299) {
                return State(emptyList(), "Hub geeft fout ${response.first}")
            }
            val items = JSONObject(response.second).optJSONArray("items")
            val rows = ArrayList<ServerRow>()
            if (items != null) {
                for (i in 0 until items.length()) {
                    val item = items.getJSONObject(i)
                    val info = item.optJSONObject("info")
                    rows.add(
                        ServerRow(
                            name = item.optString("name"),
                            status = item.optString("status"),
                            cpu = info?.numberOrNull("cpu"),
                            mem = info?.numberOrNull("mp"),
                            disk = info?.numberOrNull("dp"),
                        )
                    )
                }
            }
            State(rows, null)
        } catch (_: Exception) {
            State(emptyList(), "Hub niet bereikbaar (wifi of VPN aan?)")
        }
    }

    private fun JSONObject.numberOrNull(key: String): Double? =
        if (has(key) && !isNull(key)) optDouble(key) else null

    private fun get(url: String, token: String): Pair<Int, String> {
        val conn = URL(url).openConnection() as HttpURLConnection
        try {
            conn.connectTimeout = 8000
            conn.readTimeout = 10000
            conn.setRequestProperty("Authorization", token)
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val body = stream?.bufferedReader()?.use { it.readText() } ?: ""
            return Pair(code, body)
        } finally {
            conn.disconnect()
        }
    }

    /** Asks the hub for a fresh token and stores it in [auth]. Returns the token or null. */
    private fun refreshToken(baseUrl: String, token: String, auth: JSONObject): String? {
        val conn = URL("$baseUrl/api/collections/users/auth-refresh").openConnection() as HttpURLConnection
        try {
            conn.requestMethod = "POST"
            conn.connectTimeout = 8000
            conn.readTimeout = 10000
            conn.setRequestProperty("Authorization", token)
            conn.setRequestProperty("Content-Type", "application/json")
            conn.doOutput = true
            conn.outputStream.use { it.write("{}".toByteArray()) }
            if (conn.responseCode !in 200..299) return null
            val body = conn.inputStream.bufferedReader().use { it.readText() }
            val newToken = JSONObject(body).optString("token")
            if (newToken.isEmpty()) return null
            auth.put("token", newToken)
            return newToken
        } catch (_: Exception) {
            return null
        } finally {
            conn.disconnect()
        }
    }

    private fun render(context: Context, state: State) {
        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(ComponentName(context, ServerWidgetProvider::class.java))
        if (ids.isEmpty()) return

        val views = RemoteViews(context.packageName, R.layout.widget_servers)
        views.removeAllViews(R.id.widget_rows)

        // Background opacity chosen in the widget settings (0 = see-through, 100 = solid).
        val opacity = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getInt(KEY_OPACITY, DEFAULT_OPACITY)
            .coerceIn(0, 100)
        views.setInt(R.id.widget_bg_img, "setImageAlpha", opacity * 255 / 100)

        val online = state.rows.count { it.status == "up" }
        val time = SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date())
        views.setTextViewText(R.id.widget_title, if (state.rows.isEmpty()) "Servers" else "Servers · $online/${state.rows.size} online")
        views.setTextColor(
            R.id.widget_title,
            if (state.rows.isNotEmpty() && online < state.rows.size) COLOR_BAD else Color.WHITE
        )
        val stale = state.staleSince
        if (stale != null) {
            val staleTime = SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(stale))
            views.setTextViewText(R.id.widget_updated, "bijgewerkt $staleTime")
            views.setTextColor(R.id.widget_updated, COLOR_WARN)
        } else {
            views.setTextViewText(R.id.widget_updated, if (state.message == null) time else "")
            views.setTextColor(R.id.widget_updated, COLOR_SUB)
        }

        views.setViewVisibility(R.id.widget_cols, if (state.rows.isEmpty()) View.GONE else View.VISIBLE)

        if (state.message != null) {
            views.setViewVisibility(R.id.widget_message, View.VISIBLE)
            views.setTextViewText(R.id.widget_message, state.message)
        } else if (state.rows.isEmpty()) {
            views.setViewVisibility(R.id.widget_message, View.VISIBLE)
            views.setTextViewText(R.id.widget_message, "Geen systemen gevonden (is dit account gekoppeld aan de systemen?)")
        } else {
            views.setViewVisibility(R.id.widget_message, View.GONE)
        }

        for (row in state.rows.take(MAX_ROWS)) {
            val r = RemoteViews(context.packageName, R.layout.widget_row)
            r.setTextViewText(R.id.row_name, row.name)
            r.setInt(
                R.id.row_icon,
                "setColorFilter",
                when (row.status) {
                    "up" -> COLOR_OK
                    "down" -> COLOR_BAD
                    else -> COLOR_MUTED
                }
            )
            val live = row.status == "up"
            bind(r, R.id.row_cpu, row.cpu, live)
            bind(r, R.id.row_ram, row.mem, live)
            bind(r, R.id.row_disk, row.disk, live)
            views.addView(R.id.widget_rows, r)
        }

        // Tap the header to refresh, tap anywhere else to open the app.
        views.setOnClickPendingIntent(R.id.widget_header, refreshIntent(context))
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
        if (launch != null) {
            val open = PendingIntent.getActivity(
                context, 1, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_rows, open)
            views.setOnClickPendingIntent(R.id.widget_message, open)
        }

        manager.updateAppWidget(ids, views)
    }

    private fun bind(r: RemoteViews, viewId: Int, value: Double?, live: Boolean) {
        if (!live || value == null) {
            r.setTextViewText(viewId, "–")
            r.setTextColor(viewId, COLOR_MUTED)
            return
        }
        r.setTextViewText(viewId, "${value.toInt()}%")
        r.setTextColor(
            viewId,
            when {
                value >= 90 -> COLOR_BAD
                value >= 80 -> COLOR_WARN
                else -> COLOR_TEXT
            }
        )
    }

    private fun refreshIntent(context: Context): PendingIntent {
        val intent = Intent(context, ServerWidgetProvider::class.java).setAction(ACTION_REFRESH)
        return PendingIntent.getBroadcast(
            context, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    /** Inexact alarm: Android may delay it a little in battery saver, which is fine for a status widget. */
    private fun scheduleNext(context: Context, delayMs: Long = WidgetSettings.intervalMs(context)) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        am.setAndAllowWhileIdle(
            AlarmManager.ELAPSED_REALTIME,
            SystemClock.elapsedRealtime() + delayMs,
            refreshIntent(context)
        )
    }

    companion object {
        const val ACTION_REFRESH = "com.beszel.beszel_pro.WIDGET_REFRESH"
        const val PREFS_NAME = "beszel_widget_prefs"
        const val KEY_OPACITY = "opacity"
        const val DEFAULT_OPACITY = 90
        private const val KEY_CACHE_ROWS = "cache_rows"
        private const val KEY_CACHE_TIME = "cache_time"
        private const val KEY_FAILS = "fail_count"
        private val COLOR_SUB = Color.parseColor("#9AA4B2")
        private const val MAX_ROWS = 10
        private val COLOR_OK = Color.parseColor("#3DDC84")
        private val COLOR_BAD = Color.parseColor("#FF5252")
        private val COLOR_WARN = Color.parseColor("#FFB020")
        private val COLOR_MUTED = Color.parseColor("#6B7683")
        private val COLOR_TEXT = Color.parseColor("#C9D1DB")
    }
}
