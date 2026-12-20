package com.beszel.beszel_pro

import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    /** Tab asked for by a shortcut ("overview", "infra", "links", "terminal"); read once by the app. */
    private var startTab: String = ""

    /** Server id asked for by a widget row; read once by the app. */
    private var startSystem: String = ""

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        remember(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        remember(intent)
    }

    private fun remember(intent: Intent?) {
        val tab = intent?.getStringExtra("tab")
        if (!tab.isNullOrEmpty()) startTab = tab
        val sys = intent?.getStringExtra("system")
        if (!sys.isNullOrEmpty()) startSystem = sys
    }

    /** Asks the launcher to put a shortcut to one tab on the home screen. */
    private fun pinShortcut(tab: String, label: String): Boolean {
        if (Build.VERSION.SDK_INT < 26) return false
        val sm = getSystemService(ShortcutManager::class.java) ?: return false
        if (!sm.isRequestPinShortcutSupported) return false
        val intent = Intent(this, MainActivity::class.java)
            .setAction(Intent.ACTION_VIEW)
            .putExtra("tab", tab)
        val info = ShortcutInfo.Builder(this, "pin_$tab")
            .setShortLabel(label)
            .setIcon(Icon.createWithResource(this, R.mipmap.launcher_icon))
            .setIntent(intent)
            .build()
        return sm.requestPinShortcut(info, null)
    }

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
                    "scheduleWeeklySummary" -> {
                        WeeklySummary.schedule(applicationContext)
                        result.success(true)
                    }
                    "sendWeeklyNow" -> {
                        WeeklySummary.sendAsync(applicationContext)
                        result.success(true)
                    }
                    "getStartTab" -> {
                        val t = startTab
                        startTab = ""
                        result.success(t)
                    }
                    "getStartSystem" -> {
                        val t = startSystem
                        startSystem = ""
                        result.success(t)
                    }
                    "pinShortcut" -> {
                        val tab = call.argument<String>("tab") ?: ""
                        val label = call.argument<String>("label") ?: tab
                        result.success(pinShortcut(tab, label))
                    }
                    "scheduleHealthCheck" -> {
                        HealthCheck.schedule(applicationContext)
                        result.success(true)
                    }
                    "runHealthCheckNow" -> {
                        val app = applicationContext
                        Thread {
                            val text = try {
                                HealthCheck.run(app, true)
                            } catch (e: Throwable) {
                                "Fout: ${e.message}"
                            }
                            runOnUiThread { result.success(text) }
                        }.start()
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
                    "openApp" -> {
                        val pkg = call.argument<String>("package") ?: ""
                        val launch = try {
                            packageManager.getLaunchIntentForPackage(pkg)
                        } catch (_: Throwable) {
                            null
                        }
                        if (launch != null) {
                            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(launch)
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    }
                    "getVersionCode" -> {
                        val code = try {
                            val info = packageManager.getPackageInfo(packageName, 0)
                            if (android.os.Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
                        } catch (_: Throwable) {
                            0L
                        }
                        result.success(code.toInt())
                    }
                    "getAbi" -> {
                        result.success(android.os.Build.SUPPORTED_ABIS.firstOrNull() ?: "")
                    }
                    "installApk" -> {
                        val path = call.argument<String>("path") ?: ""
                        try {
                            if (android.os.Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                                val settings = Intent(
                                    android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    android.net.Uri.parse("package:$packageName")
                                )
                                settings.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(settings)
                                result.success("needs_permission")
                            } else {
                                val uri = androidx.core.content.FileProvider.getUriForFile(
                                    this, "$packageName.files", java.io.File(path)
                                )
                                val install = Intent(Intent.ACTION_VIEW)
                                install.setDataAndType(uri, "application/vnd.android.package-archive")
                                install.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(install)
                                result.success("started")
                            }
                        } catch (_: Throwable) {
                            result.success("failed")
                        }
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
