import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Maintenance mode: no notifications from the app for everything, or for
/// one server (snooze), for a chosen time or until switched off.
class Maintenance {
  static const forever = 0x7fffffffffff;

  /// True while maintenance mode (everything) is on. Updated by [refresh].
  static final ValueNotifier<bool> active = ValueNotifier<bool>(false);

  static Future<DateTime?> _until(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(key) ?? 0;
    if (ms <= 0) return null;
    if (ms != forever && ms <= DateTime.now().millisecondsSinceEpoch) {
      await prefs.remove(key);
      return null;
    }
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  static Future<void> _set(String key, Duration? d, bool untilOff) async {
    final prefs = await SharedPreferences.getInstance();
    if (!untilOff && d == null) {
      await prefs.remove(key);
    } else {
      final ms = untilOff
          ? forever
          : DateTime.now().add(d!).millisecondsSinceEpoch;
      await prefs.setInt(key, ms);
    }
  }

  /// When maintenance mode ends (null = off, year 4000+ = until switched off).
  static Future<DateTime?> globalUntil() => _until('maint_until');

  static Future<DateTime?> serverUntil(String systemId) =>
      _until('snooze_$systemId');

  static Future<void> setGlobal(Duration? d, {bool untilOff = false}) async {
    await _set('maint_until', d, untilOff);
    await refresh();
  }

  static Future<void> setServer(
    String systemId,
    Duration? d, {
    bool untilOff = false,
  }) => _set('snooze_$systemId', d, untilOff);

  static Future<void> refresh() async {
    active.value = await globalUntil() != null;
  }

  static Future<bool> isMuted(String? systemId) async {
    if (await globalUntil() != null) return true;
    if (systemId != null && await serverUntil(systemId) != null) return true;
    return false;
  }

  static bool isForever(DateTime d) => d.millisecondsSinceEpoch >= forever;
}

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();

  factory NotificationService() {
    return _instance;
  }

  NotificationService._internal();

  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();

  Future<void> initialize() async {
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    // iOS settings
    const DarwinInitializationSettings initializationSettingsDarwin =
        DarwinInitializationSettings(
      requestSoundPermission: true,
      requestBadgePermission: true,
      requestAlertPermission: true,
    );

    const InitializationSettings initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsDarwin,
      macOS: initializationSettingsDarwin,
    );

    await flutterLocalNotificationsPlugin.initialize(
      initializationSettings,
    );
    
    // Request permissions for Android 13+
    await flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  }

  /// True when quiet hours are switched on and it is currently inside them.
  Future<bool> isQuietNow() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('quiet_on') != true) return false;
    final start = prefs.getInt('quiet_start_min') ?? 23 * 60;
    final end = prefs.getInt('quiet_end_min') ?? 7 * 60;
    if (start == end) return false;
    final now = DateTime.now();
    final m = now.hour * 60 + now.minute;
    return start < end ? (m >= start && m < end) : (m >= start || m < end);
  }

  /// [critical] notifications (a server is down) ignore quiet hours.
  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    bool critical = false,
    String? systemId,
  }) async {
    if (await Maintenance.isMuted(systemId)) return;
    if (!critical && await isQuietNow()) return;
    const AndroidNotificationDetails androidNotificationDetails =
        AndroidNotificationDetails(
      'beszel_alerts_v2', // channelId
      'Beszel Alerts', // channelName
      channelDescription: 'Notifications for system alerts',
      importance: Importance.max,
      priority: Priority.high,
      ticker: 'ticker',
      sound: RawResourceAndroidNotificationSound('alert'),
    );

    const NotificationDetails notificationDetails =
        NotificationDetails(android: androidNotificationDetails);

    await flutterLocalNotificationsPlugin.show(
      id,
      title,
      body,
      notificationDetails,
    );
  }
}
