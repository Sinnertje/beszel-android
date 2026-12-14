package com.beszel.beszel_pro

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.SystemClock

/**
 * Shared behaviour of the extra widgets: refresh on update, on tap and every few minutes.
 * The first widget ([ServerWidgetProvider]) does not use this and stays as it was.
 */
abstract class HubWidgetProvider : AppWidgetProvider() {

    protected abstract val refreshAction: String

    /** Called on a background thread. Draws all widgets of this kind. */
    protected abstract fun refresh(context: Context)

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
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
        if (intent.action == refreshAction) {
            refreshAsync(context, goAsync())
            scheduleNext(context)
        }
    }

    private fun refreshAsync(context: Context, result: BroadcastReceiver.PendingResult?) {
        val appContext = context.applicationContext
        Thread {
            try {
                refresh(appContext)
            } catch (_: Throwable) {
                // Never crash the widget process; the next refresh tries again.
            } finally {
                result?.finish()
            }
        }.start()
    }

    protected fun refreshIntent(context: Context): PendingIntent {
        val intent = Intent(context, javaClass).setAction(refreshAction)
        return PendingIntent.getBroadcast(
            context, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    protected fun openAppIntent(context: Context): PendingIntent? {
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return null
        return PendingIntent.getActivity(
            context, 1, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun scheduleNext(context: Context) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        am.setAndAllowWhileIdle(
            AlarmManager.ELAPSED_REALTIME,
            SystemClock.elapsedRealtime() + INTERVAL_MS,
            refreshIntent(context)
        )
    }

    companion object {
        private const val INTERVAL_MS = 5 * 60 * 1000L
    }
}
