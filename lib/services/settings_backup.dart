import 'dart:convert';

import 'package:beszel_pro/services/native_bridge.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Export and import of the app settings as one text. Never contains
/// secrets: no hub login, no SSH key, no backup token.
class SettingsBackup {
  static const _keys = {
    'links_v2',
    'favorite_ids_csv',
    'kuma_url',
    'kuma_slug',
    'quiet_on',
    'quiet_start_min',
    'quiet_end_min',
    'daily_summary_on',
    'daily_summary_min',
    'weekly_summary_on',
    'widget_interval_min',
    'pb_home_url',
    'dashboard_sort',
    'ssh_quick_cmds',
    'infra_tab_order',
    'own_notif_down',
    'own_notif_load',
    'own_notif_disk',
    'own_notif_hub',
    'bg_check_on',
    'infra_tab_hidden',
  };
  static const _prefixes = ['ssh_user_', 'ssh_port_', 'ssh_pve_'];
  static const _version = 1;

  static bool _wanted(String k) =>
      _keys.contains(k) || _prefixes.any((p) => k.startsWith(p));

  static Future<String> exportText() async {
    final p = await SharedPreferences.getInstance();
    final prefs = <String, Object?>{};
    for (final k in p.getKeys()) {
      if (_wanted(k)) prefs[k] = p.get(k);
    }
    final cfg = await NativeBridge.getBackupConfig();
    final backup = <String, Object?>{
      'on': cfg['on'],
      'url': cfg['url'],
      'store': cfg['store'],
      'maxHours': cfg['maxHours'],
      'kumaUrl': cfg['kumaUrl'],
      'kumaSlug': cfg['kumaSlug'],
    };
    return const JsonEncoder.withIndent('  ').convert({
      'haven_monitor_settings': _version,
      'prefs': prefs,
      'backup_check': backup,
    });
  }

  /// Returns the number of settings restored; throws FormatException for other text.
  static Future<int> importText(String text) async {
    final data = jsonDecode(text.trim());
    if (data is! Map || data['haven_monitor_settings'] == null) {
      throw const FormatException('not a settings export');
    }
    final p = await SharedPreferences.getInstance();
    var n = 0;
    final prefs = (data['prefs'] as Map?) ?? const {};
    for (final e in prefs.entries) {
      final k = e.key as String;
      if (!_wanted(k)) continue;
      final v = e.value;
      if (v is bool) {
        await p.setBool(k, v);
      } else if (v is int) {
        await p.setInt(k, v);
      } else if (v is String) {
        await p.setString(k, v);
      } else {
        continue;
      }
      n++;
    }
    final b = data['backup_check'];
    if (b is Map) {
      // Keep the token that is already on this phone.
      final cur = await NativeBridge.getBackupConfig();
      await NativeBridge.saveBackupConfig({
        'on': b['on'] == true,
        'url': b['url'] ?? cur['url'] ?? '',
        'tokenId': cur['tokenId'] ?? '',
        'secret': cur['secret'] ?? '',
        'store': b['store'] ?? '',
        'maxHours': b['maxHours'] ?? 26,
        'kumaUrl': b['kumaUrl'] ?? '',
        'kumaSlug': b['kumaSlug'] ?? '',
      });
      n++;
    }
    await NativeBridge.scheduleDailySummary();
    await NativeBridge.scheduleWeeklySummary();
    await NativeBridge.updateLinkWidgets();
    return n;
  }
}
