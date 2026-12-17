import 'dart:convert';

import 'package:beszel_pro/services/ssh_service.dart';

/// One snapshot of a VM or container.
class PveSnapshot {
  final String name;
  final String description;
  final DateTime? time;

  const PveSnapshot(this.name, this.description, this.time);
}

/// A VM (`qemu`) or container (`lxc`) on a Proxmox host.
class PveGuest {
  final int id;
  final String type; // qemu or lxc
  final String name;
  final String status;
  final List<PveSnapshot> snapshots;

  const PveGuest(this.id, this.type, this.name, this.status, this.snapshots);

  bool get isVm => type == 'qemu';

  DateTime? get newest {
    DateTime? best;
    for (final s in snapshots) {
      final t = s.time;
      if (t != null && (best == null || t.isAfter(best))) best = t;
    }
    return best;
  }
}

/// Snapshots of VMs and containers on a Proxmox host, over SSH (`pvesh`,
/// `qm` and `pct` on the host itself).
class SnapshotService {
  /// Snapshot names Proxmox accepts (we only ever pass checked names to a shell).
  static final nameRegex = RegExp(r'^[A-Za-z][A-Za-z0-9_-]{0,39}$');

  static bool validName(String name) => nameRegex.hasMatch(name);

  static String _sudo(String user) => user == 'root' ? '' : 'sudo -n ';

  /// Reads all guests with their snapshots (two SSH calls).
  static Future<List<PveGuest>> load({
    required String host,
    required int port,
    required String user,
  }) async {
    final sudo = _sudo(user);
    final first = await SshExec.run(
      host: host,
      port: port,
      user: user,
      command:
          'N=\$(hostname); '
          'for t in qemu lxc; do echo; echo "@@LIST \$t"; '
          '${sudo}pvesh get /nodes/\$N/\$t --output-format json; done',
    );
    final sections = _sections(first.output);
    final guests = <({int id, String type, String name, String status})>[];
    for (final sec in sections) {
      if (sec.head != 'LIST') continue;
      final list = _jsonList(sec.body);
      if (list == null) continue;
      for (final item in list) {
        if (item is! Map) continue;
        final id = int.tryParse('${item['vmid']}');
        if (id == null) continue;
        final template = '${item['template']}' == '1';
        if (template) continue;
        guests.add((
          id: id,
          type: sec.arg,
          name: '${item['name'] ?? id}',
          status: '${item['status'] ?? ''}',
        ));
      }
    }
    if (guests.isEmpty) {
      if (first.output.contains('pvesh') ||
          first.output.contains('command not found') ||
          first.output.contains('denied')) {
        throw Exception(first.output);
      }
      return const [];
    }
    guests.sort((a, b) => a.id.compareTo(b.id));

    final script = StringBuffer('N=\$(hostname); ');
    for (final g in guests) {
      script.write(
        'echo; echo "@@SNAP ${g.type} ${g.id}"; '
        '${sudo}pvesh get /nodes/\$N/${g.type}/${g.id}/snapshot '
        '--output-format json; ',
      );
    }
    final second = await SshExec.run(
      host: host,
      port: port,
      user: user,
      command: script.toString(),
    );
    final snaps = <String, List<PveSnapshot>>{};
    for (final sec in _sections(second.output)) {
      if (sec.head != 'SNAP') continue;
      final list = _jsonList(sec.body) ?? const [];
      final out = <PveSnapshot>[];
      for (final item in list) {
        if (item is! Map) continue;
        final name = '${item['name']}';
        if (name == 'current') continue;
        final t = int.tryParse('${item['snaptime']}');
        out.add(
          PveSnapshot(
            name,
            '${item['description'] ?? ''}'.trim(),
            t == null ? null : DateTime.fromMillisecondsSinceEpoch(t * 1000),
          ),
        );
      }
      out.sort((a, b) {
        final ta = a.time, tb = b.time;
        if (ta == null || tb == null) return 0;
        return tb.compareTo(ta);
      });
      snaps[sec.arg] = out;
    }
    return [
      for (final g in guests)
        PveGuest(
          g.id,
          g.type,
          g.name,
          g.status,
          snaps['${g.type} ${g.id}'] ?? const [],
        ),
    ];
  }

  static String _cmd(PveGuest g) => g.isVm ? 'qm' : 'pct';

  static Future<SshResult> create({
    required String host,
    required int port,
    required String user,
    required PveGuest guest,
    required String name,
    required String description,
  }) {
    if (!validName(name)) throw ArgumentError('bad snapshot name');
    final desc = description.replaceAll(RegExp(r"[^A-Za-z0-9 :.,_-]"), '');
    return SshExec.run(
      host: host,
      port: port,
      user: user,
      command:
          "${_sudo(user)}${_cmd(guest)} snapshot ${guest.id} '$name' "
          "--description '$desc'",
    );
  }

  static Future<SshResult> delete({
    required String host,
    required int port,
    required String user,
    required PveGuest guest,
    required String name,
  }) {
    if (!validName(name)) throw ArgumentError('bad snapshot name');
    return SshExec.run(
      host: host,
      port: port,
      user: user,
      command: "${_sudo(user)}${_cmd(guest)} delsnapshot ${guest.id} '$name'",
    );
  }

  static Future<SshResult> rollback({
    required String host,
    required int port,
    required String user,
    required PveGuest guest,
    required String name,
  }) {
    if (!validName(name)) throw ArgumentError('bad snapshot name');
    return SshExec.run(
      host: host,
      port: port,
      user: user,
      command: "${_sudo(user)}${_cmd(guest)} rollback ${guest.id} '$name'",
    );
  }

  /// Splits the output on the `@@HEAD arg` marker lines.
  static List<({String head, String arg, String body})> _sections(String text) {
    final re = RegExp(r'^@@(\w+) ([^\r\n]*)$', multiLine: true);
    final matches = re.allMatches(text).toList();
    final out = <({String head, String arg, String body})>[];
    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      final end = i + 1 < matches.length ? matches[i + 1].start : text.length;
      out.add((
        head: m.group(1)!,
        arg: m.group(2)!.trim(),
        body: text.substring(m.end, end),
      ));
    }
    return out;
  }

  /// The JSON array inside a piece of command output (warnings are ignored).
  static List<dynamic>? _jsonList(String body) {
    final a = body.indexOf('[');
    final b = body.lastIndexOf(']');
    if (a < 0 || b <= a) return null;
    try {
      final v = jsonDecode(body.substring(a, b + 1));
      return v is List ? v : null;
    } catch (_) {
      return null;
    }
  }
}
