import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  }) async {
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
