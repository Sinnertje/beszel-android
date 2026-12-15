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

  Future<bool> _homeAnswers(String home) async {
    try {
      final r = await http
          .get(Uri.parse('$home/api/health'))
          .timeout(const Duration(milliseconds: 800));
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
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
