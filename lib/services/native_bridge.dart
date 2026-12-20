import 'package:flutter/services.dart';

/// Calls into the Android side (daily summary notification).
class NativeBridge {
  static const _channel = MethodChannel('nl.ourhaven.monitor/native');

  /// Plans (or cancels) the daily summary using the saved settings.
  static Future<void> scheduleDailySummary() async {
    try {
      await _channel.invokeMethod('scheduleDailySummary');
    } catch (_) {}
  }

  /// Opens another app by package name. False when it is not installed.
  static Future<bool> openApp(String package) async {
    try {
      return (await _channel.invokeMethod<bool>('openApp', {'package': package})) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Build number of the installed app (0 when unknown).
  static Future<int> getVersionCode() async {
    try {
      return await _channel.invokeMethod<int>('getVersionCode') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// Main CPU type of the phone, for example arm64-v8a.
  static Future<String> getAbi() async {
    try {
      return await _channel.invokeMethod<String>('getAbi') ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Opens the installer for a downloaded APK. Returns started,
  /// needs_permission (Android asks to allow installing) or failed.
  static Future<String> installApk(String path) async {
    try {
      return await _channel.invokeMethod<String>('installApk', {'path': path}) ?? 'failed';
    } catch (_) {
      return 'failed';
    }
  }

  /// Redraws the links widgets (after the links changed).
  static Future<void> updateLinkWidgets() async {
    try {
      await _channel.invokeMethod('updateLinkWidgets');
    } catch (_) {}
  }

  /// Sends the summary right now (to try it out).
  static Future<void> sendSummaryNow() async {
    try {
      await _channel.invokeMethod('sendSummaryNow');
    } catch (_) {}
  }

  /// Saved settings of the daily backup check (empty map when unavailable).
  static Future<Map<String, dynamic>> getBackupConfig() async {
    try {
      final r = await _channel.invokeMapMethod<String, dynamic>('getBackupConfig');
      return r ?? <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  static Future<void> saveBackupConfig(Map<String, dynamic> config) async {
    try {
      await _channel.invokeMethod('saveBackupConfig', config);
    } catch (_) {}
  }

  /// The last backup check as JSON text ('' when there is none).
  static Future<String> getBackupStatus() async {
    try {
      return await _channel.invokeMethod<String>('getBackupStatus') ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Runs the backup check now and returns its JSON result.
  static Future<String> checkBackupNow() async {
    try {
      return await _channel.invokeMethod<String>('checkBackupNow') ?? '';
    } catch (_) {
      return '';
    }
  }

  /// The tab a home-screen shortcut asked for ('' when none). Read once.
  static Future<String> getStartTab() async {
    try {
      return await _channel.invokeMethod<String>('getStartTab') ?? '';
    } catch (_) {
      return '';
    }
  }

  /// The server a widget row asked for ('' when none). Read once.
  static Future<String> getStartSystem() async {
    try {
      return await _channel.invokeMethod<String>('getStartSystem') ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Asks Android to put a shortcut to a tab on the home screen.
  static Future<bool> pinShortcut(String tab, String label) async {
    try {
      return await _channel.invokeMethod<bool>('pinShortcut', {
            'tab': tab,
            'label': label,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Plans (or cancels) the background check (disk, forecast, certificates).
  static Future<void> scheduleHealthCheck() async {
    try {
      await _channel.invokeMethod('scheduleHealthCheck');
    } catch (_) {}
  }

  /// Runs the background check now and returns a short summary text.
  static Future<String> runHealthCheckNow() async {
    try {
      return await _channel.invokeMethod<String>('runHealthCheckNow') ?? '';
    } catch (e) {
      return '$e';
    }
  }

  /// Plans (or cancels) the weekly summary using the saved settings.
  static Future<void> scheduleWeeklySummary() async {
    try {
      await _channel.invokeMethod('scheduleWeeklySummary');
    } catch (_) {}
  }

  /// Sends the weekly summary right now (to try it out).
  static Future<void> sendWeeklyNow() async {
    try {
      await _channel.invokeMethod('sendWeeklyNow');
    } catch (_) {}
  }
}
