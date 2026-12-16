import 'dart:io';

import 'package:beszel_pro/services/links_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:beszel_pro/services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// When the HTTPS certificate of a host runs out.
class CertInfo {
  final String name;
  final String host;
  final int port;
  final DateTime? expires;
  final String? error;

  const CertInfo(this.name, this.host, this.port, this.expires, this.error);

  int? get daysLeft => expires?.difference(DateTime.now()).inDays;
}

class CertService {
  static const warnDays = 14;

  /// The https links (one per host and port) from the Links page.
  static Future<List<MapEntry<String, Uri>>> _targets() async {
    await LinksService().load();
    final seen = <String>{};
    final out = <MapEntry<String, Uri>>[];
    for (final l in LinksService().items) {
      final u = Uri.tryParse(l.url.trim());
      if (u == null || u.scheme != 'https' || u.host.isEmpty) continue;
      final port = u.hasPort ? u.port : 443;
      if (seen.add('${u.host}:$port')) out.add(MapEntry(l.name, u));
    }
    return out;
  }

  static Future<CertInfo> _check(String name, Uri u) async {
    final port = u.hasPort ? u.port : 443;
    try {
      final socket = await SecureSocket.connect(
        u.host,
        port,
        timeout: const Duration(seconds: 6),
        onBadCertificate: (_) => true,
      );
      final cert = socket.peerCertificate;
      socket.destroy();
      if (cert == null) return CertInfo(name, u.host, port, null, 'no certificate');
      return CertInfo(name, u.host, port, cert.endValidity, null);
    } catch (e) {
      return CertInfo(name, u.host, port, null, '$e');
    }
  }

  /// Checks all https links. Sorted: soonest to expire first.
  static Future<List<CertInfo>> checkAll() async {
    final targets = await _targets();
    final results = await Future.wait(targets.map((t) => _check(t.key, t.value)));
    results.sort((a, b) {
      final x = a.expires, y = b.expires;
      if (x == null && y == null) return 0;
      if (x == null) return 1;
      if (y == null) return -1;
      return x.compareTo(y);
    });
    return results;
  }

  static List<CertInfo>? _cache;
  static DateTime? _cacheAt;

  /// Like [checkAll], but reuses the answer for an hour.
  static Future<List<CertInfo>> checkCached({bool force = false}) async {
    final at = _cacheAt;
    if (!force &&
        _cache != null &&
        at != null &&
        DateTime.now().difference(at) < const Duration(hours: 1)) {
      return _cache!;
    }
    final r = await checkAll();
    _cache = r;
    _cacheAt = DateTime.now();
    return r;
  }

  /// Checks and notifies (once a day per host) when a certificate
  /// expires within [warnDays] days.
  static Future<void> checkAndNotify() async {
    final results = await checkAll();
    final prefs = await SharedPreferences.getInstance();
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    for (final r in results) {
      final days = r.daysLeft;
      if (days == null || days > warnDays) continue;
      final key = 'cert_notified_${r.host}:${r.port}';
      if (prefs.getString(key) == today) continue;
      await prefs.setString(key, today);
      await NotificationService().showNotification(
        id: key.hashCode,
        title: tr('cert_notify_title', args: [r.name]),
        body: days < 0
            ? tr('cert_notify_expired', args: [r.host])
            : tr('cert_notify_body', args: [r.host, '$days']),
        critical: days < 3,
      );
    }
  }
}
