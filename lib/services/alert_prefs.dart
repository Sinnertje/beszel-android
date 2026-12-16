import 'package:shared_preferences/shared_preferences.dart';

/// Which of the app's own notifications are on. Pushover (from the hub) is the
/// main way to get told; the app's own ones can be switched off per kind.
/// Kinds: `down` (server offline), `load` (CPU/RAM above 80%), `disk`
/// (disk above the per-server limit), `hub` (Beszel hub alerts).
class OwnAlerts {
  static const kinds = ['down', 'load', 'disk', 'hub'];
  static final Map<String, bool> _cache = {};

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    for (final k in kinds) {
      _cache[k] = p.getBool('own_notif_$k') ?? true;
    }
  }

  static bool isOn(String kind) => _cache[kind] ?? true;

  static Future<void> set(String kind, bool value) async {
    _cache[kind] = value;
    final p = await SharedPreferences.getInstance();
    await p.setBool('own_notif_$kind', value);
  }
}

/// Disk limit per server (percent; 0 = no disk alarm for that server) and
/// which servers are currently "over the limit" (so we tell you only once).
/// The background check (HealthCheck.kt) reads the same keys.
class DiskAlarms {
  static const defaultPercent = 80;
  static final Map<String, int> _limits = {};
  static final Set<String> _active = {};

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    _limits.clear();
    _active.clear();
    for (final k in p.getKeys()) {
      if (k.startsWith('disk_alarm_active_')) {
        if (p.getBool(k) == true) {
          _active.add(k.substring('disk_alarm_active_'.length));
        }
      } else if (k.startsWith('disk_alarm_')) {
        final v = p.getInt(k);
        if (v != null) _limits[k.substring('disk_alarm_'.length)] = v;
      }
    }
  }

  static int limit(String systemId) => _limits[systemId] ?? defaultPercent;

  static Future<void> setLimit(String systemId, int percent) async {
    _limits[systemId] = percent;
    final p = await SharedPreferences.getInstance();
    await p.setInt('disk_alarm_$systemId', percent);
  }

  static bool isActive(String systemId) => _active.contains(systemId);

  static Future<void> setActive(String systemId, bool value) async {
    final p = await SharedPreferences.getInstance();
    if (value) {
      _active.add(systemId);
      await p.setBool('disk_alarm_active_$systemId', true);
    } else {
      _active.remove(systemId);
      await p.remove('disk_alarm_active_$systemId');
    }
  }
}
