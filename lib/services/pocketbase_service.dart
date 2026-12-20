import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:beszel_pro/services/tls/trusted_certs.dart';

class PocketBaseService {
  static final PocketBaseService _instance = PocketBaseService._internal();

  factory PocketBaseService() {
    return _instance;
  }

  PocketBaseService._internal();

  static const _trustedCertsKey = 'trusted_certs';

  PocketBase? _pb;

  static const homeUrlKey = 'pb_home_url';
  static const defaultHomeUrl = 'http://192.168.178.62:8090';

  /// 'home' when the app talks to the hub on the home network, else 'away'.
  final ValueNotifier<String> mode = ValueNotifier<String>('away');

  /// Returns the PocketBase instance. Throws if not connected.
  PocketBase get pb {
    if (_pb == null) {
      throw Exception("PocketBase not initialized. Call connect() first.");
    }
    return _pb!;
  }

  /// Checks if PocketBase is initialized
  bool get isInitialized => _pb != null;

  static const _lastModeKey = 'pb_last_mode';

  static const lastCheckKey = 'pb_home_last_check';

  /// Asks the home address if the hub is there. Returns "ok" or a short
  /// error text (also saved, so Settings can show why it failed).
  Future<String> probeHome(String home) async {
    String result;
    try {
      final r = await http
          .get(Uri.parse('$home/api/health'))
          .timeout(const Duration(milliseconds: 1500));
      result = r.statusCode == 200 ? 'ok' : 'HTTP ${r.statusCode}';
    } catch (e) {
      result = e.toString();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(lastCheckKey, result);
    } catch (_) {}
    return result;
  }

  Future<bool> _homeAnswers(String home) async => (await probeHome(home)) == 'ok';

  /// Checks again whether we are home and switches address when that
  /// changed. Returns true when the connection was switched (the caller must
  /// then reload data and set up realtime subscriptions again).
  Future<bool> recheckMode() async {
    final prefs = await SharedPreferences.getInstance();
    final remote = prefs.getString('pb_url');
    if (remote == null || remote.isEmpty || _pb == null) return false;
    final home = (prefs.getString(homeUrlKey) ?? defaultHomeUrl)
        .trim()
        .replaceAll(RegExp(r'/+$'), '');
    final wantHome = home.isNotEmpty && home != remote && await _homeAnswers(home);
    final target = wantHome ? 'home' : 'away';
    await prefs.setString(_lastModeKey, target);
    if (target == mode.value) return false;
    await connect(wantHome ? home : remote);
    mode.value = target;
    return true;
  }

  /// Saves the outcome of a manual test so the next start begins right.
  Future<void> rememberHome(bool home) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastModeKey, home ? 'home' : 'away');
  }

  /// Starts fast: the app first uses the address of the previous start.
  /// If that was "away" it connects at once and checks the home address in
  /// the background (used on the next start). If it was "home" it checks the
  /// home address first (answers in milliseconds at home) so it never
  /// connects to an unreachable address. Empty home address turns this off.
  Future<void> connectAuto(String remoteUrl) async {
    final prefs = await SharedPreferences.getInstance();
    final home = (prefs.getString(homeUrlKey) ?? defaultHomeUrl)
        .trim()
        .replaceAll(RegExp(r'/+$'), '');
    if (home.isEmpty || home == remoteUrl) {
      await connect(remoteUrl);
      mode.value = 'away';
      return;
    }
    final last = prefs.getString(_lastModeKey) ?? 'home';
    if (last == 'home') {
      if (await _homeAnswers(home)) {
        await connect(home);
        mode.value = 'home';
        return;
      }
      await prefs.setString(_lastModeKey, 'away');
      await connect(remoteUrl);
      mode.value = 'away';
      return;
    }
    await connect(remoteUrl);
    mode.value = 'away';
    // Check in the background for the next start.
    _homeAnswers(home).then((ok) {
      if (ok) prefs.setString(_lastModeKey, 'home');
    });
  }

  /// Connects to the PocketBase instance at [url] and initializes the AuthStore.
  Future<void> connect(String url) async {
    final prefs = await SharedPreferences.getInstance();

    installTrustedCertificates(await trustedCertificates());

    final store = AsyncAuthStore(
      save: (String data) async => await prefs.setString('pb_auth', data),
      initial: prefs.getString('pb_auth'),
      clear: () async => await prefs.remove('pb_auth'),
    );

    _pb = PocketBase(url, authStore: store);
  }

  /// Host -> SHA-256 fingerprint of certificates the user chose to trust.
  Future<Map<String, String>> trustedCertificates() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_trustedCertsKey);
    if (raw == null) return {};
    try {
      return Map<String, String>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {};
    }
  }

  Future<void> trustCertificate(String host, String sha256) async {
    final prefs = await SharedPreferences.getInstance();
    final certs = await trustedCertificates();
    certs[host.toLowerCase()] = sha256;
    await prefs.setString(_trustedCertsKey, jsonEncode(certs));
    clearRejectedCertificate(host);
    installTrustedCertificates(certs);
  }

  /// Renews the login token so the session keeps sliding forward while the app
  /// is used (otherwise the token runs out after a fixed time and the app logs
  /// out). Runs at most once per [_refreshEvery]; failures are ignored.
  static const _refreshEvery = Duration(hours: 6);
  bool _refreshing = false;

  Future<void> refreshAuth({bool force = false}) async {
    final p = _pb;
    if (p == null || !p.authStore.isValid || _refreshing) return;
    _refreshing = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final last = prefs.getInt('auth_refreshed_at') ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (!force && now - last < _refreshEvery.inMilliseconds) return;
      await p.collection('users').authRefresh().timeout(const Duration(seconds: 10));
      await prefs.setInt('auth_refreshed_at', now);
    } catch (e) {
      debugPrint('Auth refresh failed: $e');
    } finally {
      _refreshing = false;
    }
  }

  /// Signs out, drops realtime subscriptions and forgets the server.
  Future<void> logout() async {
    final pb = _pb;
    if (pb != null) {
      try {
        await pb.realtime.unsubscribe().timeout(const Duration(seconds: 3));
      } catch (_) {}
      pb.authStore.clear();
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('pb_auth');
    await prefs.remove('pb_url');
    _pb = null;
  }
}
