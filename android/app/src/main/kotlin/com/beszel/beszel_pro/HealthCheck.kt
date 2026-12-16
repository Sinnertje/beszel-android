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
import org.json.JSONObject
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URI
import java.net.URLEncoder
import java.security.SecureRandom
import java.security.cert.X509Certificate
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLSocket
import javax.net.ssl.TrustManager
import javax.net.ssl.X509TrustManager

/**
 * Light check every ~15 minutes, also with the app closed. Things Pushover cannot do:
 *  - a disk above the limit that is set per server,
 *  - a disk that will be full within 14 days (straight-line forecast over 30 days),
 *  - an https certificate that expires within 14 days.
 * It does one cheap request to the hub per run; the heavier checks run at most every 6 hours.
 */
object HealthCheck {
    const val ACTION_RUN = "nl.ourhaven.monitor.HEALTH_CHECK"
    private const val CHANNEL = "haven_health"
    private const val INTERVAL_MS = 15L * 60L * 1000L
    private const val HEAVY_EVERY_MS = 6L * 3600L * 1000L
    private const val WARN_DAYS = 14
    private const val DEFAULT_DISK = 80
    private const val FLUTTER = "FlutterSharedPreferences"

    private fun fp(c: Context) = c.getSharedPreferences(FLUTTER, Context.MODE_PRIVATE)
    private fun own(c: Context) = c.getSharedPreferences("haven_health", Context.MODE_PRIVATE)

    private fun longPref(c: Context, key: String, def: Long): Long = try {
        fp(c).getLong(key, def)
    } catch (_: Throwable) {
        def
    }

    fun enabled(c: Context): Boolean = try {
        fp(c).getBoolean("flutter.bg_check_on", true)
    } catch (_: Throwable) {
        true
    }

    private fun alarmIntent(c: Context): PendingIntent {
        val intent = Intent(c, HealthCheckReceiver::class.java).setAction(ACTION_RUN)
        return PendingIntent.getBroadcast(
            c, 15, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    /** Plans the next run (or cancels when the check is switched off). */
    fun schedule(c: Context) {
        val am = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = alarmIntent(c)
        if (!enabled(c)) {
            am.cancel(pi)
            return
        }
        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, System.currentTimeMillis() + INTERVAL_MS, pi)
    }

    private fun globalMuted(c: Context) = longPref(c, "flutter.maint_until", 0L) > System.currentTimeMillis()

    private fun snoozed(c: Context, id: String) =
        longPref(c, "flutter.snooze_$id", 0L) > System.currentTimeMillis()

    private fun quietNow(c: Context): Boolean {
        val p = fp(c)
        val on = try { p.getBoolean("flutter.quiet_on", false) } catch (_: Throwable) { false }
        if (!on) return false
        val start = longPref(c, "flutter.quiet_start_min", 23L * 60L).toInt()
        val end = longPref(c, "flutter.quiet_end_min", 7L * 60L).toInt()
        if (start == end) return false
        val cal = java.util.Calendar.getInstance()
        val m = cal.get(java.util.Calendar.HOUR_OF_DAY) * 60 + cal.get(java.util.Calendar.MINUTE)
        return if (start < end) m in start until end else (m >= start || m < end)
    }

    private fun diskLimit(c: Context, id: String): Int =
        longPref(c, "flutter.disk_alarm_$id", DEFAULT_DISK.toLong()).toInt()

    /**
     * Runs all checks. With [force] (the "check now" button) quiet hours, maintenance and
     * "already told you" are ignored, so a problem always produces a notification.
     * Returns a short Dutch summary.
     */
    fun run(c: Context, force: Boolean): String {
        val problems = ArrayList<String>()
        val canNotify = force || (!globalMuted(c) && !quietNow(c))
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val now = System.currentTimeMillis()

        val systems: List<HubApi.Sys> = try {
            HubApi.systems(c)
        } catch (e: Exception) {
            if (!force) return "hub: ${e.message}"
            return "Hub niet bereikbaar: ${e.message}"
        }

        val diskOn = try { fp(c).getBoolean("flutter.own_notif_disk", true) } catch (_: Throwable) { true }
        val heavyDue = force || now - own(c).getLong("heavy_time", 0L) >= HEAVY_EVERY_MS
        var forecastsChecked = 0

        for (s in systems) {
            if (s.status != "up") continue
            val mutedHere = !force && snoozed(c, s.id)

            // 1. Disk above the per-server limit.
            val limit = diskLimit(c, s.id)
            val disk = s.disk
            if (diskOn && limit > 0 && disk != null) {
                val key = "flutter.disk_alarm_active_${s.id}"
                val active = try { fp(c).getBoolean(key, false) } catch (_: Throwable) { false }
                if (disk >= limit) {
                    problems.add("${s.name}: schijf ${disk.toInt()}% (grens $limit%)")
                    if ((!active || force) && canNotify && !mutedHere) {
                        notify(
                            c, "${s.id}:disk".hashCode(),
                            "Schijf bijna vol: ${s.name}",
                            "De schijf is ${disk.toInt()}% vol (grens $limit%)."
                        )
                        fp(c).edit().putBoolean(key, true).apply()
                    }
                } else if (disk < limit - 2 && active) {
                    fp(c).edit().remove(key).apply()
                }
            }

            // 2. Disk full within 14 days.
            if (heavyDue) {
                try {
                    forecastsChecked++
                    val days = daysToFull(c, s.id)
                    if (days != null && days <= WARN_DAYS) {
                        val d = Math.max(0, Math.round(days).toInt())
                        problems.add("${s.name}: schijf vol over ca. $d dagen")
                        val key = "fc_${s.id}"
                        if ((force || own(c).getString(key, "") != today) && canNotify && !mutedHere) {
                            notify(
                                c, key.hashCode(),
                                "Schijf van ${s.name} loopt vol",
                                "Op deze snelheid is de schijf over ongeveer $d dagen vol" +
                                    (if (disk != null) " (nu ${disk.toInt()}%)." else ".")
                            )
                            own(c).edit().putString(key, today).apply()
                        }
                    }
                } catch (_: Exception) {
                    // Forecast is a bonus; a failure for one server is not a problem.
                }
            }
        }

        // 3. Certificates that expire soon.
        var certs = 0
        val certLines = ArrayList<String>()
        if (heavyDue) {
            for (t in certTargets(c)) {
                val expires: Long = (try { certExpiry(t.host, t.port) } catch (_: Exception) { null }) ?: continue
                certs++
                val days = Math.floor((expires - now) / 86_400_000.0).toInt()
                if (days > WARN_DAYS) continue
                val certText = "${t.name}: certificaat " + if (days < 0) "verlopen" else "verloopt over $days dagen"
                problems.add(certText)
                certLines.add(certText)
                val key = "flutter.cert_notified_${t.host}:${t.port}"
                val notified = try { fp(c).getString(key, "") } catch (_: Throwable) { "" }
                if ((force || notified != today) && canNotify) {
                    notify(
                        c, key.hashCode(),
                        "Certificaat verloopt: ${t.name}",
                        if (days < 0) "Het certificaat van ${t.host} is verlopen."
                        else "Het certificaat van ${t.host} verloopt over $days dagen."
                    )
                    fp(c).edit().putString(key, today).apply()
                }
            }
            own(c).edit().putLong("heavy_time", now).putString("cert_lines", certLines.joinToString("\n")).apply()
        }

        val sb = StringBuilder()
        sb.append("${systems.size} servers")
        if (heavyDue) sb.append(", $certs certificaten, $forecastsChecked voorspellingen")
        sb.append(" gecontroleerd. ")
        sb.append(if (problems.isEmpty()) "Geen problemen." else problems.joinToString("; "))
        return sb.toString()
    }

    // ------------------------------------------------------------ forecast

    /** Straight-line forecast of the disk usage over the last 30 days; null = not filling up. */
    private fun daysToFull(c: Context, systemId: String): Double? {
        val format = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US)
        format.timeZone = TimeZone.getTimeZone("UTC")
        val since = format.format(Date(System.currentTimeMillis() - 30L * 86_400_000L))
        val filter = "(system='$systemId' && type='480m' && created>'$since')"
        val body = HubApi.authedGet(
            c,
            "/api/collections/system_stats/records?perPage=200&sort=created&fields=created,stats.dp&filter=" +
                URLEncoder.encode(filter, "UTF-8")
        )
        val items = JSONObject(body).optJSONArray("items") ?: return null
        val times = ArrayList<Double>()
        val values = ArrayList<Double>()
        var t0 = -1L
        for (i in 0 until items.length()) {
            val item = items.getJSONObject(i)
            val created = item.optString("created")
            val stats = item.optJSONObject("stats") ?: continue
            val dp = stats.optDouble("dp", 0.0)
            if (created.length < 19 || dp <= 0.0) continue
            val ms = format.parse(created.substring(0, 19))?.time ?: continue
            if (t0 < 0) t0 = ms
            times.add((ms - t0) / 86_400_000.0)
            values.add(dp)
        }
        if (values.size < 12) return null
        if (times.last() < 2.0) return null
        val n = values.size.toDouble()
        var sx = 0.0; var sy = 0.0; var sxy = 0.0; var sxx = 0.0
        for (i in values.indices) {
            sx += times[i]; sy += values[i]; sxy += times[i] * values[i]; sxx += times[i] * times[i]
        }
        val denom = n * sxx - sx * sx
        if (Math.abs(denom) < 1e-9) return null
        val slope = (n * sxy - sx * sy) / denom
        if (slope < 0.05) return null
        val days = (100.0 - values.last()) / slope
        if (days > 1500) return null
        return if (days < 0) 0.0 else days
    }

    // -------------------------------------------------------- certificates

    private data class Target(val name: String, val host: String, val port: Int)

    private fun certTargets(c: Context): List<Target> {
        val seen = HashSet<String>()
        val out = ArrayList<Target>()
        for (l in LinksData.read(c).second) {
            try {
                val u = URI(l.url.trim())
                if (u.scheme != "https" || u.host.isNullOrEmpty()) continue
                val port = if (u.port > 0) u.port else 443
                if (seen.add("${u.host}:$port")) out.add(Target(l.name, u.host, port))
            } catch (_: Exception) {
            }
        }
        return out
    }

    /** Expiry time (ms) of the certificate a host shows. Trusts everything: only the date is read. */
    private fun certExpiry(host: String, port: Int): Long? {
        val trustAll = arrayOf<TrustManager>(object : X509TrustManager {
            override fun checkClientTrusted(chain: Array<X509Certificate>?, authType: String?) {}
            override fun checkServerTrusted(chain: Array<X509Certificate>?, authType: String?) {}
            override fun getAcceptedIssuers(): Array<X509Certificate> = arrayOf()
        })
        val ctx = SSLContext.getInstance("TLS")
        ctx.init(null, trustAll, SecureRandom())
        val plain = Socket()
        plain.connect(InetSocketAddress(host, port), 6000)
        plain.soTimeout = 6000
        // Layering over the plain socket with the host name sets SNI (needed behind Cloudflare).
        val socket = ctx.socketFactory.createSocket(plain, host, port, true) as SSLSocket
        try {
            socket.startHandshake()
            val cert = socket.session.peerCertificates.firstOrNull() as? X509Certificate ?: return null
            return cert.notAfter.time
        } finally {
            try { socket.close() } catch (_: Exception) {}
        }
    }

    // ------------------------------------------------------- notification

    private fun notify(c: Context, id: Int, title: String, body: String) {
        val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "Servercontrole", NotificationManager.IMPORTANCE_DEFAULT)
            )
        }
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(c, CHANNEL)
        else Notification.Builder(c)
        builder.setSmallIcon(android.R.drawable.ic_dialog_alert)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
        val launch = c.packageManager.getLaunchIntentForPackage(c.packageName)
        if (launch != null) {
            builder.setContentIntent(
                PendingIntent.getActivity(
                    c, 5, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            )
        }
        nm.notify(id, builder.build())
    }
}

class HealthCheckReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            HealthCheck.ACTION_RUN -> {
                val result = goAsync()
                val app = context.applicationContext
                Thread {
                    try {
                        if (HealthCheck.enabled(app)) HealthCheck.run(app, false)
                    } catch (_: Throwable) {
                    } finally {
                        try {
                            HealthCheck.schedule(app)
                        } catch (_: Throwable) {
                        }
                        result.finish()
                    }
                }.start()
            }
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> {
                HealthCheck.schedule(context.applicationContext)
            }
        }
    }
}
