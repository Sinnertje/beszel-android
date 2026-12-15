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
                    "updateLinkWidgets" -> {
                        LinksWidgetProvider.updateAll(applicationContext)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
