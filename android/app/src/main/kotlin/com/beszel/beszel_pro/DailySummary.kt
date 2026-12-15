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
import java.util.Calendar

/** One notification a day with how the servers are doing. Time and on/off are set in the app. */
object DailySummary {
    const val ACTION_RUN = "nl.ourhaven.monitor.DAILY_SUMMARY"
    private const val CHANNEL = "haven_daily_summary"
    private const val NOTIFICATION_ID = 4711

    private fun alarmIntent(context: Context): PendingIntent {
        val intent = Intent(context, DailySummaryReceiver::class.java).setAction(ACTION_RUN)
        return PendingIntent.getBroadcast(
            context, 7, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    /** Plans the next summary from the saved settings, or cancels it when switched off. */
    fun schedule(context: Context) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = alarmIntent(context)
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val on = try {
            prefs.getBoolean("flutter.daily_summary_on", false)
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
        cal.set(Calendar.HOUR_OF_DAY, (minutes / 60).coerceIn(0, 23))
        cal.set(Calendar.MINUTE, (minutes % 60).coerceIn(0, 59))
        cal.set(Calendar.SECOND, 0)
        cal.set(Calendar.MILLISECOND, 0)
        if (cal.timeInMillis <= System.currentTimeMillis() + 30_000L) cal.add(Calendar.DAY_OF_YEAR, 1)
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

    /** Fetches the servers and shows the notification. Call from a background thread. */
    fun send(context: Context) {
        val title = "Haven Monitor"
        val body: String = try {
            val systems = HubApi.systemsCached(context).first
            buildText(systems)
        } catch (e: HubApi.HubException) {
            "Hub niet bereikbaar: " + (e.message ?: "onbekende fout")
        }

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "Dagelijkse samenvatting", NotificationManager.IMPORTANCE_DEFAULT)
            )
        }
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(context, CHANNEL)
        } else {
            Notification.Builder(context)
        }
        builder.setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle(title)
            .setContentText(body.lineSequence().firstOrNull() ?: body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
        if (launch != null) {
            builder.setContentIntent(
                PendingIntent.getActivity(
                    context, 2, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            )
        }
        nm.notify(NOTIFICATION_ID, builder.build())
    }

    private fun buildText(systems: List<HubApi.Sys>): String {
        if (systems.isEmpty()) return "Geen servers gevonden."
        val paused = systems.count { it.status == "paused" }
        val active = systems.size - paused
        val down = systems.filter { it.status == "down" }
        val up = systems.filter { it.status == "up" }

        val first = if (down.isEmpty()) {
            "Alles in orde: ${up.size} van $active servers online"
        } else {
            "${down.size} server(s) offline: " + down.joinToString(", ") { it.name }
        }
        val lines = ArrayList<String>()
        lines.add(first)
        val cpu = up.mapNotNull { it.cpu }
        val mem = up.mapNotNull { it.mem }
        if (cpu.isNotEmpty() && mem.isNotEmpty()) {
            lines.add("Gemiddeld: CPU ${cpu.average().toInt()}%, RAM ${mem.average().toInt()}%")
        }
        val fullest = up.filter { it.disk != null }.maxByOrNull { it.disk ?: 0.0 }
        if (fullest != null) {
            lines.add("Volste schijf: ${fullest.name} (${(fullest.disk ?: 0.0).toInt()}%)")
        }
        return lines.joinToString("\n")
    }
}

class DailySummaryReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            DailySummary.ACTION_RUN -> {
                val result = goAsync()
                val app = context.applicationContext
                Thread {
                    try {
                        DailySummary.send(app)
                    } catch (_: Throwable) {
                    } finally {
                        try {
                            DailySummary.schedule(app)
                        } catch (_: Throwable) {
                        }
                        result.finish()
                    }
                }.start()
            }
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> {
                DailySummary.schedule(context.applicationContext)
            }
        }
    }
}
