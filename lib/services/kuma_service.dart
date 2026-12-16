import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// One monitor of an Uptime Kuma status page.
class KumaMonitor {
  final int id;
  final String name;

  /// 1 up, 0 down, 2 pending, 3 maintenance, -1 unknown.
  final int status;
  final double? uptime24;
  final int? ping;
  final DateTime? time;

  const KumaMonitor({
    required this.id,
    required this.name,
    required this.status,
    this.uptime24,
    this.ping,
    this.time,
  });

  bool get isBad => status != 1 && status != 3;
}

/// Reads an Uptime Kuma status page (public, no secret needed).
class KumaService {
  static const defaultUrl = 'http://192.168.178.62:3001';

  static Future<String> url() async {
    final p = await SharedPreferences.getInstance();
    final u = p.getString('kuma_url') ?? '';
    return u.isEmpty ? defaultUrl : u;
  }

  static Future<String> slug() async {
    final p = await SharedPreferences.getInstance();
    return p.getString('kuma_slug') ?? '';
  }

  static Future<void> save(String url, String slug) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('kuma_url', url.trim());
    await p.setString('kuma_slug', slug.trim());
  }

  static String _root(String url) {
    final u = url.trim().trimRight().replaceAll(RegExp(r'/+$'), '');
    return u.contains('://') ? u : 'http://$u';
  }

  static Future<Map<String, dynamic>> _get(String url) async {
    final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  }

  /// All monitors of the page, broken ones first.
  static Future<List<KumaMonitor>> fetch(String url, String slug) async {
    final root = _root(url);
    final s = Uri.encodeComponent(slug.trim());
    final page = await _get('$root/api/status-page/$s');
    final beats = await _get('$root/api/status-page/heartbeat/$s');
    final heartbeats = (beats['heartbeatList'] as Map?) ?? const {};
    final uptimes = (beats['uptimeList'] as Map?) ?? const {};
    final out = <KumaMonitor>[];
    for (final g in (page['publicGroupList'] as List? ?? const [])) {
      for (final m in ((g as Map)['monitorList'] as List? ?? const [])) {
        final mm = m as Map;
        final id = (mm['id'] as num).toInt();
        final list = heartbeats['$id'] as List?;
        final last = (list != null && list.isNotEmpty) ? list.last as Map : null;
        DateTime? time;
        final t = last?['time'] as String?;
        if (t != null && t.length >= 19) {
          time = DateTime.tryParse('${t.substring(0, 10)}T${t.substring(11, 19)}Z');
        }
        final up = uptimes['${id}_24'];
        out.add(
          KumaMonitor(
            id: id,
            name: (mm['name'] as String?) ?? '$id',
            status: last == null ? -1 : (last['status'] as num).toInt(),
            uptime24: up is num ? up.toDouble() : null,
            ping: last?['ping'] is num ? (last!['ping'] as num).toInt() : null,
            time: time?.toLocal(),
          ),
        );
      }
    }
    out.sort((a, b) {
      if (a.isBad != b.isBad) return a.isBad ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return out;
  }
}
