import 'dart:convert';

import 'package:beszel_pro/services/ssh_service.dart';

/// One container (or the system packages) as reported by `pve-autoupdate apps`.
class ManagedItem {
  final String app; // compose project, "system" or empty (not managed)
  final String container;
  final String image;
  final String state;
  final String latest;
  final String mode; // auto, ask or notify
  final bool approved;

  const ManagedItem({
    required this.app,
    required this.container,
    required this.image,
    required this.state,
    required this.latest,
    required this.mode,
    required this.approved,
  });
}

/// All containers of one app together (one button, one mode).
class ManagedApp {
  final String name;
  final List<ManagedItem> items;

  const ManagedApp(this.name, this.items);

  String get mode => items.first.mode;
  bool get approved => items.any((i) => i.approved);
  bool get isSystem => name == 'system';

  bool get hasUpdate => items.any((i) => i.state == 'update');
  bool get unknown => items.any((i) => i.state == 'unknown');
  bool get rebootNeeded => items.any((i) => i.state == 'reboot');

  /// Newer releases for fixed versions, e.g. "2.6.15 → 2.7.12".
  List<String> get releases => [
    for (final i in items.where((i) => i.state == 'release'))
      '${_clean(i.image.split(':').last)} → ${_clean(i.latest)}',
  ];

  static String _clean(String v) => v.startsWith('v') ? v.substring(1) : v;
}

class ManagedGuest {
  final int id;
  final String name;
  final DateTime checked;
  final List<ManagedApp> apps;
  final List<String> skipped; // containers without Docker Compose

  const ManagedGuest(this.id, this.name, this.checked, this.apps, this.skipped);
}

class ManagerState {
  final bool running;
  final List<ManagedGuest> guests;

  const ManagerState(this.running, this.guests);
}

/// Talks to the update manager (pve-autoupdate) on a Proxmox host over SSH.
class UpdateManagerService {
  static final appRegex = RegExp(r'^[A-Za-z0-9._-]+$');
  static const modes = ['auto', 'ask', 'notify'];

  final String host;
  final int port;
  final String user;

  const UpdateManagerService(this.host, this.port, this.user);

  String get _bin =>
      '${user == 'root' ? '' : 'sudo -n '}/usr/local/sbin/pve-autoupdate';

  /// Null when the update manager is not installed on this server.
  Future<ManagerState?> load() async {
    final r = await SshExec.run(
      host: host,
      port: port,
      user: user,
      command:
          'if [ -x /usr/local/sbin/pve-autoupdate ]; then $_bin apps; '
          'else echo NOT_INSTALLED; fi',
    );
    if (r.output.contains('NOT_INSTALLED')) return null;
    final start = r.output.indexOf('{');
    if (start < 0) throw Exception(r.output);
    return parse(r.output.substring(start));
  }

  static ManagerState parse(String json) {
    final data = jsonDecode(json) as Map<String, dynamic>;
    if (data['ok'] != true) throw Exception(data['error'] ?? json);
    final guests = <ManagedGuest>[];
    for (final g in data['guests'] as List) {
      final byApp = <String, List<ManagedItem>>{};
      final skipped = <String>[];
      for (final a in g['apps'] as List) {
        final item = ManagedItem(
          app: '${a['app']}',
          container: '${a['container']}',
          image: '${a['image']}',
          state: '${a['state']}',
          latest: '${a['latest']}',
          mode: '${a['mode']}',
          approved: a['approved'] == true,
        );
        if (item.app.isEmpty) {
          skipped.add(item.container);
        } else {
          byApp.putIfAbsent(item.app, () => []).add(item);
        }
      }
      final apps = [
        for (final e in byApp.entries) ManagedApp(e.key, e.value),
      ];
      int rank(ManagedApp a) => a.hasUpdate
          ? 0
          : a.releases.isNotEmpty
          ? 1
          : 2;
      apps.sort((a, b) {
        final c = rank(a).compareTo(rank(b));
        return c != 0 ? c : a.name.compareTo(b.name);
      });
      guests.add(
        ManagedGuest(
          g['id'] as int,
          '${g['name'] ?? g['id']}',
          DateTime.fromMillisecondsSinceEpoch((g['checked'] as int) * 1000),
          apps,
          skipped,
        ),
      );
    }
    return ManagerState(data['running'] == true, guests);
  }

  Future<void> _call(String command) async {
    final r = await SshExec.run(
      host: host,
      port: port,
      user: user,
      command: command,
    );
    if (!r.ok || r.output.contains('"ok": false')) throw Exception(r.output);
  }

  /// Checks a guest now. Only what was approved (or set to auto) is updated.
  Future<void> run(int guest) => _call('$_bin start --only=$guest');

  /// Approves one app and starts the run that installs it.
  Future<void> update(int guest, String app) async {
    if (!appRegex.hasMatch(app)) throw ArgumentError('bad app name');
    await _call('$_bin approve $guest $app');
    await run(guest);
  }

  /// Sets what happens with one app: auto, ask or notify.
  Future<void> setMode(ManagerState state, ManagedApp app, String mode) async {
    if (!appRegex.hasMatch(app.name) || !modes.contains(mode)) {
      throw ArgumentError('bad mode');
    }
    final String json;
    if (app.isSystem) {
      json = jsonEncode({'PKG_MODE': mode});
    } else {
      // APP_MODES is one list for all apps: keep the other entries
      final r = await SshExec.run(
        host: host,
        port: port,
        user: user,
        command:
            "${user == 'root' ? '' : 'sudo -n '}sed -n 's/^APP_MODES=//p' "
            '/etc/pve-autoupdate/config',
      );
      final own = parseModes(r.output);
      own[app.name] = mode;
      json = jsonEncode({
        'APP_MODES': own.entries.map((e) => '${e.key}=${e.value}').join(' '),
      });
    }
    // only letters, digits and JSON punctuation, so single quotes are safe
    await _call("echo '$json' | $_bin config set");
  }

  /// Reads the value as bash wrote it, e.g. `a=auto\ b=ask` or `''`.
  static Map<String, String> parseModes(String raw) {
    final re = RegExp(r'([A-Za-z0-9._-]+)=(auto|ask|notify)');
    return {
      for (final m in re.allMatches(raw)) m.group(1)!: m.group(2)!,
    };
  }
}
