package com.beszel.beszel_pro

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.security.SecureRandom
import java.security.cert.X509Certificate
import java.util.Calendar
import javax.net.ssl.HostnameVerifier
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SSLContext
import javax.net.ssl.TrustManager
import javax.net.ssl.X509TrustManager

/**
 * Once a day (08:00) asks the Proxmox Backup Server when each backup last ran.
 * Needs a read-only API token that the user types in the app. Works with the app closed.
 */
object BackupCheck {
    const val ACTION_RUN = "nl.ourhaven.monitor.BACKUP_CHECK"
    private const val PREFS = "haven_backup"
    private const val CHANNEL = "haven_backup_check"
    private const val NOTIFICATION_ID = 4712
    private const val CHECK_MINUTES = 8 * 60
    private const val MAX_RETRIES = 3
    private const val FOREVER = 0x7fffffffffffL

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun alarmIntent(context: Context): PendingIntent {
        val intent = Intent(context, BackupCheckReceiver::class.java).setAction(ACTION_RUN)
        return PendingIntent.getBroadcast(
            context, 8, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    fun getConfig(context: Context): Map<String, Any> {
        val p = prefs(context)
        return mapOf(
            "on" to p.getBoolean("on", false),
            "url" to (p.getString("url", "") ?: ""),
            "tokenId" to (p.getString("tokenId", "") ?: ""),
            "secret" to (p.getString("secret", "") ?: ""),
            "store" to (p.getString("store", "") ?: ""),
            "maxHours" to p.getInt("maxHours", 26),
            "kumaUrl" to (p.getString("kumaUrl", "") ?: ""),
            "kumaSlug" to (p.getString("kumaSlug", "") ?: ""),
        )
    }

    fun saveConfig(context: Context, m: Map<*, *>) {
        prefs(context).edit()
            .putBoolean("on", m["on"] == true)
            .putString("url", (m["url"] as? String ?: "").trim())
            .putString("tokenId", (m["tokenId"] as? String ?: "").trim())
            .putString("secret", (m["secret"] as? String ?: "").trim())
            .putString("store", (m["store"] as? String ?: "").trim())
            .putInt("maxHours", (m["maxHours"] as? Number)?.toInt()?.coerceIn(1, 720) ?: 26)
            .putString("kumaUrl", (m["kumaUrl"] as? String ?: "").trim())
            .putString("kumaSlug", (m["kumaSlug"] as? String ?: "").trim())
            .putInt("retries", 0)
            .apply()
        schedule(context)
    }

    fun schedule(context: Context) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = alarmIntent(context)
        if (!prefs(context).getBoolean("on", false)) {
            am.cancel(pi)
            return
        }
        val cal = Calendar.getInstance()
        cal.set(Calendar.HOUR_OF_DAY, CHECK_MINUTES / 60)
        cal.set(Calendar.MINUTE, CHECK_MINUTES % 60)
        cal.set(Calendar.SECOND, 0)
        cal.set(Calendar.MILLISECOND, 0)
        if (cal.timeInMillis <= System.currentTimeMillis() + 30_000L) cal.add(Calendar.DAY_OF_YEAR, 1)
        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, cal.timeInMillis, pi)
    }

    private fun scheduleRetry(context: Context) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        am.setAndAllowWhileIdle(
            AlarmManager.RTC_WAKEUP, System.currentTimeMillis() + 3 * 3600_000L, alarmIntent(context)
        )
    }

    /** The last result as JSON: {ok, checkedAt, error, lines:[{name, hours, bad, note}]}. */
    fun status(context: Context): String = prefs(context).getString("status", "") ?: ""

    private fun muted(context: Context): Boolean {
        return try {
            val fp = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            fp.getLong("flutter.maint_until", 0L) > System.currentTimeMillis()
        } catch (_: Throwable) {
            false
        }
    }

    private fun open(url: String, tokenId: String, secret: String): HttpURLConnection {
        val conn = URL(url).openConnection() as HttpURLConnection
        if (conn is HttpsURLConnection) {
            // PBS uses its own certificate; this check only reads backup times.
            val trustAll = arrayOf<TrustManager>(object : X509TrustManager {
                override fun checkClientTrusted(chain: Array<X509Certificate>?, authType: String?) {}
                override fun checkServerTrusted(chain: Array<X509Certificate>?, authType: String?) {}
                override fun getAcceptedIssuers(): Array<X509Certificate> = arrayOf()
            })
            val ctx = SSLContext.getInstance("TLS")
            ctx.init(null, trustAll, SecureRandom())
            conn.sslSocketFactory = ctx.socketFactory
            conn.hostnameVerifier = HostnameVerifier { _, _ -> true }
        }
        conn.connectTimeout = 6000
        conn.readTimeout = 15000
        if (tokenId.isNotEmpty()) conn.setRequestProperty("Authorization", "PBSAPIToken=$tokenId:$secret")
        return conn
    }

    private fun get(url: String, tokenId: String, secret: String): JSONArray {
        val conn = open(url, tokenId, secret)
        try {
            val code = conn.responseCode
            if (code == 401 || code == 403) throw IllegalStateException("AUTH:$code")
            if (code !in 200..299) throw IllegalStateException("HTTP $code")
            val text = conn.inputStream.bufferedReader().use { it.readText() }
            return JSONObject(text).optJSONArray("data") ?: JSONArray()
        } finally {
            conn.disconnect()
        }
    }

    private fun getObject(url: String): JSONObject {
        val conn = open(url, "", "")
        try {
            val code = conn.responseCode
            if (code !in 200..299) throw IllegalStateException("HTTP $code")
            return JSONObject(conn.inputStream.bufferedReader().use { it.readText() })
        } finally {
            conn.disconnect()
        }
    }

    /** Monitors of an Uptime Kuma status page: adds one line each (down = bad). Returns true if any is bad. */
    private fun checkKuma(base: String, slug: String, lines: JSONArray): Boolean {
        val full = if (base.contains("://")) base else "http://$base"
        val root = full.trimEnd('/')
        val page = getObject("$root/api/status-page/${URLEncoder.encode(slug, "UTF-8")}")
        val beats = getObject("$root/api/status-page/heartbeat/${URLEncoder.encode(slug, "UTF-8")}")
        val list = beats.optJSONObject("heartbeatList") ?: JSONObject()
        val fmt = java.text.SimpleDateFormat("yyyy-MM-dd HH:mm:ss", java.util.Locale.US)
        fmt.timeZone = java.util.TimeZone.getTimeZone("UTC")
        var anyBad = false
        val groups = page.optJSONArray("publicGroupList") ?: JSONArray()
        for (g in 0 until groups.length()) {
            val monitors = groups.getJSONObject(g).optJSONArray("monitorList") ?: continue
            for (m in 0 until monitors.length()) {
                val mon = monitors.getJSONObject(m)
                val arr = list.optJSONArray(mon.optInt("id").toString())
                val last = if (arr != null && arr.length() > 0) arr.getJSONObject(arr.length() - 1) else null
                val status = last?.optInt("status", -1) ?: -1
                val bad = status != 1 && status != 3
                if (bad) anyBad = true
                var hours = 0.0
                try {
                    val t = last?.optString("time") ?: ""
                    if (t.length >= 19) hours = (System.currentTimeMillis() - fmt.parse(t.substring(0, 19))!!.time) / 3600000.0
                } catch (_: Throwable) {
                }
                lines.put(
                    JSONObject()
                        .put("name", "Kuma · " + mon.optString("name"))
                        .put("hours", hours)
                        .put("bad", bad)
                        .put("note", if (last == null) "geen gegevens" else if (bad) "mislukt" else "")
                )
                if (last == null) anyBad = true
            }
        }
        return anyBad
    }

    /** Runs the check, saves the result and returns it as JSON. Call from a background thread. */
    fun run(context: Context, notify: Boolean): String {
        val p = prefs(context)
        val out = JSONObject()
        out.put("checkedAt", System.currentTimeMillis())
        val lines = JSONArray()
        var anyBad = false
        var unreachable = false
        var error = ""
        try {
            val base = p.getString("url", "")!!.trim().trimEnd('/')
            val tokenId = p.getString("tokenId", "")!!
            val secret = p.getString("secret", "")!!
            val hasPbs = base.isNotEmpty() && tokenId.isNotEmpty() && secret.isNotEmpty()
            val kumaUrl = p.getString("kumaUrl", "")!!.trim()
            val kumaSlug = p.getString("kumaSlug", "")!!.trim()
            val hasKuma = kumaUrl.isNotEmpty() && kumaSlug.isNotEmpty()
            if (!hasPbs && !hasKuma) {
                throw IllegalStateException("EMPTY")
            }
            if (hasKuma) {
                try {
                    if (checkKuma(kumaUrl, kumaSlug, lines)) anyBad = true
                } catch (_: Throwable) {
                    error = "Uptime Kuma niet bereikbaar"
                }
            }
            val full = if (base.contains("://")) base else "https://$base"
            val maxHours = p.getInt("maxHours", 26)
            val wanted = p.getString("store", "")!!.trim()
            val stores = ArrayList<String>()
            if (!hasPbs) {
                // Only Uptime Kuma is set up.
            } else if (wanted.isNotEmpty()) {
                stores.add(wanted)
            } else {
                val a = get("$full/api2/json/admin/datastore", tokenId, secret)
                for (i in 0 until a.length()) stores.add(a.getJSONObject(i).optString("store"))
            }
            val now = System.currentTimeMillis() / 1000
            for (store in stores) {
                val snaps = get(
                    "$full/api2/json/admin/datastore/${URLEncoder.encode(store, "UTF-8")}/snapshots",
                    tokenId, secret
                )
                val newest = HashMap<String, JSONObject>()
                for (i in 0 until snaps.length()) {
                    val s = snaps.getJSONObject(i)
                    val key = s.optString("backup-type") + "/" + s.optString("backup-id")
                    val cur = newest[key]
                    if (cur == null || s.optLong("backup-time") > cur.optLong("backup-time")) newest[key] = s
                }
                for ((key, s) in newest.toSortedMap()) {
                    val hours = (now - s.optLong("backup-time")) / 3600.0
                    val verification = s.optJSONObject("verification")?.optString("state") ?: ""
                    val failed = verification == "failed"
                    val old = hours > maxHours
                    val bad = failed || old
                    if (bad) anyBad = true
                    val note = when {
                        failed -> "verificatie mislukt"
                        old -> "te oud"
                        else -> ""
                    }
                    lines.put(
                        JSONObject()
                            .put("name", "$store · $key")
                            .put("hours", hours)
                            .put("bad", bad)
                            .put("note", note)
                    )
                }
            }
            if (lines.length() == 0) {
                anyBad = true
                if (error.isEmpty()) error = "Geen backups gevonden"
            }
        } catch (e: IllegalStateException) {
            val m = e.message ?: ""
            error = when {
                m == "EMPTY" -> "Adres of token ontbreekt"
                m.startsWith("AUTH") -> "Token geweigerd (rechten of token fout)"
                else -> "Fout: $m"
            }
            anyBad = true
        } catch (e: Throwable) {
            unreachable = true
            error = "PBS niet bereikbaar (thuis of VPN nodig)"
        }
        out.put("lines", lines)
        out.put("error", error)
        out.put("ok", !anyBad && !unreachable)
        out.put("unreachable", unreachable)
        val json = out.toString()
        p.edit().putString("status", json).apply()

        if (notify) {
            if (unreachable) {
                val tries = p.getInt("retries", 0)
                if (tries < MAX_RETRIES) {
                    p.edit().putInt("retries", tries + 1).apply()
                    scheduleRetry(context)
                } else {
                    p.edit().putInt("retries", 0).apply()
                }
            } else {
                p.edit().putInt("retries", 0).apply()
                if (anyBad && !muted(context)) showProblem(context, lines, error)
            }
        }
        return json
    }

    private fun showProblem(context: Context, lines: JSONArray, error: String) {
        val bad = ArrayList<String>()
        for (i in 0 until lines.length()) {
            val l = lines.getJSONObject(i)
            if (l.optBoolean("bad")) {
                val h = l.optDouble("hours")
                val age = if (h >= 48) "${(h / 24).toInt()} dagen" else "${h.toInt()} uur"
                bad.add("${l.optString("name")}: ${l.optString("note")} (laatste $age geleden)")
            }
        }
        if (error.isNotEmpty()) bad.add(error)
        val body = bad.joinToString("\n")
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "Backup-controle", NotificationManager.IMPORTANCE_HIGH)
            )
        }
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, CHANNEL)
        else Notification.Builder(context)
        builder.setSmallIcon(android.R.drawable.ic_dialog_alert)
            .setContentTitle("Backup-probleem")
            .setContentText(bad.firstOrNull() ?: "Controleer de backups")
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
        if (launch != null) {
            builder.setContentIntent(
                PendingIntent.getActivity(
                    context, 3, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            )
        }
        nm.notify(NOTIFICATION_ID, builder.build())
    }
}

class BackupCheckReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            BackupCheck.ACTION_RUN -> {
                val result = goAsync()
                val app = context.applicationContext
                Thread {
                    try {
                        BackupCheck.run(app, true)
                    } catch (_: Throwable) {
                    } finally {
                        try {
                            // Next day's check (a retry, if one was planned, is replaced only when not needed).
                            val retries = app.getSharedPreferences("haven_backup", Context.MODE_PRIVATE)
                                .getInt("retries", 0)
                            if (retries == 0) BackupCheck.schedule(app)
                        } catch (_: Throwable) {
                        }
                        result.finish()
                    }
                }.start()
            }
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> {
                BackupCheck.schedule(context.applicationContext)
            }
        }
    }
}
