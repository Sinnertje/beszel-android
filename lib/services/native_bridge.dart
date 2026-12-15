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
}
