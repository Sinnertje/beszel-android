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
import java.net.URLEncoder
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/** One notification a week (Monday, at the daily-summary time) with how the week went. */
object WeeklySummary {
    const val ACTION_RUN = "nl.ourhaven.monitor.WEEKLY_SUMMARY"
    private const val CHANNEL = "haven_weekly_summary"
    private const val NOTIFICATION_ID = 4713

    private fun alarmIntent(context: Context): PendingIntent {
        val intent = Intent(context, WeeklySummaryReceiver::class.java).setAction(ACTION_RUN)
        return PendingIntent.getBroadcast(
            context, 9, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    fun schedule(context: Context) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = alarmIntent(context)
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val on = try {
            prefs.getBoolean("flutter.weekly_summary_on", false)
        } catch (_: Throwable) {
            false
        }
        if (!on) {
            am.cancel(pi)
            return
        }
        val minutes = try {
            prefs.getLong("flutter.daily_summary_min", 480L).toInt()
        } catch (_: Throwable) {
            480
        }
        val cal = Calendar.getInstance()
        cal.set(Calendar.DAY_OF_WEEK, Calendar.MONDAY)
        cal.set(Calendar.HOUR_OF_DAY, (minutes / 60).coerceIn(0, 23))
        cal.set(Calendar.MINUTE, (minutes % 60).coerceIn(0, 59))
        cal.set(Calendar.SECOND, 0)
        cal.set(Calendar.MILLISECOND, 0)
        if (cal.timeInMillis <= System.currentTimeMillis() + 30_000L) cal.add(Calendar.WEEK_OF_YEAR, 1)
        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, cal.timeInMillis, pi)
    }

    fun sendAsync(context: Context) {
        val app = context.applicationContext
        Thread {
            try {
                send(app)
            } catch (_: Throwable) {
            }
        }.start()
    }

    private fun fmt(v: Double) = String.format(Locale.US, "%.1f", v)

    fun send(context: Context) {
        val body: String = try {
            buildText(context)
        } catch (e: HubApi.HubException) {
            "Hub niet bereikbaar: " + (e.message ?: "onbekende fout")
        } catch (e: Exception) {
            "Weekoverzicht niet beschikbaar"
        }
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "Weekoverzicht", NotificationManager.IMPORTANCE_DEFAULT)
            )
        }
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, CHANNEL)
        else Notification.Builder(context)
        builder.setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle("Haven Monitor - de afgelopen week")
            .setContentText(body.lineSequence().firstOrNull() ?: body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
        if (launch != null) {
            builder.setContentIntent(
                PendingIntent.getActivity(
                    context, 4, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            )
        }
        nm.notify(NOTIFICATION_ID, builder.build())
    }

    private fun buildText(context: Context): String {
        val systems = HubApi.systems(context)
        if (systems.isEmpty()) return "Geen servers gevonden."
        val format = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US)
        format.timeZone = TimeZone.getTimeZone("UTC")
        val since = format.format(Date(System.currentTimeMillis() - 7L * 24 * 3600 * 1000))

        val lines = ArrayList<String>()
        val down = systems.filter { it.status == "down" }
        val active = systems.count { it.status != "paused" }
        lines.add(
            if (down.isEmpty()) "Nu: alle $active servers online"
            else "Nu offline: " + down.joinToString(", ") { it.name }
        )

        // Average and highest CPU per server over the week (8-hour stat records).
        var worstName = ""
        var worstCpu = 0.0
        var sum = 0.0
        var count = 0
        var maxMem = 0.0
        var maxMemName = ""
        for (sys in systems) {
            if (sys.status == "paused") continue
            try {
                val filter = "(system='${sys.id}' && type='480m' && created>'$since')"
                val body = HubApi.authedGet(
                    context,
                    "/api/collections/system_stats/records?perPage=100&fields=stats.cpu,stats.mp&filter=" +
                        URLEncoder.encode(filter, "UTF-8")
                )
                val items = JSONObject(body).optJSONArray("items") ?: continue
                var s = 0.0
                var n = 0
                for (i in 0 until items.length()) {
                    val st = items.getJSONObject(i).optJSONObject("stats") ?: continue
                    if (st.has("cpu") && !st.isNull("cpu")) {
                        s += st.optDouble("cpu")
                        n++
                    }
                    if (st.has("mp") && !st.isNull("mp") && st.optDouble("mp") > maxMem) {
                        maxMem = st.optDouble("mp")
                        maxMemName = sys.name
                    }
                }
                if (n > 0) {
                    val avg = s / n
                    sum += avg
                    count++
                    if (avg > worstCpu) {
                        worstCpu = avg
                        worstName = sys.name
                    }
                }
            } catch (_: Exception) {
            }
        }
        if (count > 0) {
            lines.add("CPU gemiddeld: ${fmt(sum / count)}% (hoogste: $worstName ${fmt(worstCpu)}%)")
        }
        if (maxMemName.isNotEmpty()) {
            lines.add("RAM piek: $maxMemName ${fmt(maxMem)}%")
        }
        val fullest = systems.filter { it.disk != null }.maxByOrNull { it.disk ?: 0.0 }
        if (fullest != null) {
            lines.add("Volste schijf: ${fullest.name} (${(fullest.disk ?: 0.0).toInt()}%)")
        }
        try {
            val filter = "created>'$since'"
            val body = HubApi.authedGet(
                context,
                "/api/collections/alerts_history/records?perPage=1&fields=id&filter=" +
                    URLEncoder.encode(filter, "UTF-8")
            )
            val total = JSONObject(body).optInt("totalItems", -1)
            if (total >= 0) {
                lines.add(if (total == 0) "Geen meldingen deze week" else "Meldingen deze week: $total")
            }
        } catch (_: Exception) {
        }
        return lines.joinToString("\n")
    }
}

class WeeklySummaryReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            WeeklySummary.ACTION_RUN -> {
                val result = goAsync()
                val app = context.applicationContext
                Thread {
                    try {
                        WeeklySummary.send(app)
                    } catch (_: Throwable) {
                    } finally {
                        try {
                            WeeklySummary.schedule(app)
                        } catch (_: Throwable) {
                        }
                        result.finish()
                    }
                }.start()
            }
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> {
                WeeklySummary.schedule(context.applicationContext)
            }
        }
    }
}
