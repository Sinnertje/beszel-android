import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/services/ssh_service.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Finds out per server whether it needs a restart (a newer kernel is installed
/// than the one that runs, or the system says `reboot-required`). It asks the
/// server over SSH with the key of this phone, so it only works at home or on VPN.
class RebootCheck {
  /// System id -> true (restart needed) or false (fine). Missing = unknown.
  static final ValueNotifier<Map<String, bool>> results = ValueNotifier({});

  static DateTime? _last;
  static bool _running = false;
  static const _every = Duration(minutes: 30);

  // The Raspberry Pi keeps kernels for several models next to each other with the
  // same version (6.18.65+rpt-rpi-v6, -v7, -v8). The suffix after the version is
  // therefore cut off before comparing, so a sibling kernel is not "newer".
  static const _script =
      r'''if [ -f /var/run/reboot-required ]; then echo reboot; else cur=$(uname -r | sed -E 's/(\+rpt)?-rpi-.*$//'); new=$(ls -1 /boot/vmlinuz-* 2>/dev/null | sed -E 's|/boot/vmlinuz-||; s/(\+rpt)?-rpi-.*$//' | sort -V | tail -1); if [ -n "$new" ] && [ "$new" != "$cur" ] && [ "$(printf '%s\n%s\n' "$cur" "$new" | sort -V | tail -1)" = "$new" ]; then echo reboot; else echo ok; fi; fi''';

  static bool get running => _running;

  /// Checks all servers that are up and have an SSH user. At most every
  /// 30 minutes, unless [force].
  static Future<void> checkAll(List<System> systems, {bool force = false}) async {
    if (_running) return;
    final last = _last;
    if (!force && last != null && DateTime.now().difference(last) < _every) {
      return;
    }
    _running = true;
    try {
      if (await SshKeys.publicLine() == null) return;
      final next = <String, bool>{};
      await Future.wait(
        systems.where((s) => s.isUp).map((s) async {
          try {
            final user = await SshPrefs.user(s.id);
            if (user.isEmpty) return;
            final port = await SshPrefs.port(s.id);
            final r = await SshExec.run(
              host: s.host,
              port: port,
              user: user,
              command: _script,
            ).timeout(const Duration(seconds: 20));
            final out = r.output;
            if (out.contains('reboot')) {
              next[s.id] = true;
            } else if (out.contains('ok')) {
              next[s.id] = false;
            }
          } catch (_) {
            // Not at home / no VPN / key not on the server: unknown, no problem.
          }
        }),
      );
      results.value = next;
      _last = DateTime.now();
      // The "Let op" widget reads this (it cannot use SSH itself).
      try {
        final prefs = await SharedPreferences.getInstance();
        final names = systems
            .where((s) => next[s.id] == true)
            .map((s) => s.name)
            .join('\n');
        await prefs.setString('reboot_names', names);
      } catch (_) {}
    } finally {
      _running = false;
    }
  }
}
