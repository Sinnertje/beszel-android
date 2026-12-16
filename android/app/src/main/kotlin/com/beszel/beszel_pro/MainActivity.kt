package com.beszel.beszel_pro

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nl.ourhaven.monitor/native")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "scheduleDailySummary" -> {
                        DailySummary.schedule(applicationContext)
                        result.success(true)
                    }
                    "sendSummaryNow" -> {
                        DailySummary.sendAsync(applicationContext)
                        result.success(true)
                    }
                    "getBackupConfig" -> result.success(BackupCheck.getConfig(applicationContext))
                    "saveBackupConfig" -> {
                        BackupCheck.saveConfig(applicationContext, (call.arguments as? Map<*, *>) ?: emptyMap<String, Any>())
                        result.success(true)
                    }
                    "getBackupStatus" -> result.success(BackupCheck.status(applicationContext))
                    "checkBackupNow" -> {
                        val app = applicationContext
                        Thread {
                            val json = try {
                                BackupCheck.run(app, false)
                            } catch (_: Throwable) {
                                ""
                            }
                            runOnUiThread { result.success(json) }
                        }.start()
                    }
                    "updateLinkWidgets" -> {
                        LinksWidgetProvider.updateAll(applicationContext)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
