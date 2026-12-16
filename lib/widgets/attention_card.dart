import 'dart:convert';

import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/services/alert_prefs.dart';
import 'package:beszel_pro/services/beszel_api.dart';
import 'package:beszel_pro/services/cert_service.dart';
import 'package:beszel_pro/services/native_bridge.dart';
import 'package:beszel_pro/services/reboot_check.dart';
import 'package:beszel_pro/utils/format.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// "Let op" card on Overview: everything that needs attention in one place
/// (offline or overloaded servers, full disks, restarts, security updates,
/// old backups, certificates that run out).
class AttentionCard extends StatefulWidget {
  final List<System> systems;

  /// Opens the Infra page on the tab with this id (see InfraTabsPrefs).
  final void Function(int infraTab) onOpenInfra;
  final void Function(System system) onOpenSystem;

  const AttentionCard({
    super.key,
    required this.systems,
    required this.onOpenInfra,
    required this.onOpenSystem,
  });

  /// Bumped (by pull-to-refresh) to reload certificates and backups.
  static final ValueNotifier<int> reload = ValueNotifier<int>(0);

  @override
  State<AttentionCard> createState() => _AttentionCardState();
}

class _Item {
  final IconData icon;
  final Color color;
  final String text;
  final VoidCallback onTap;
  const _Item(this.icon, this.color, this.text, this.onTap);
}

class _AttentionCardState extends State<AttentionCard> {
  static const _maxShown = 5;
  List<CertInfo>? _certs;
  List<String>? _badBackups;
  List<(String, String, String)> _smartBad = const [];
  Map<String, int> _updatable = const {};
  final _api = BeszelApi();
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _load(force: false);
    AttentionCard.reload.addListener(_onReload);
  }

  @override
  void dispose() {
    AttentionCard.reload.removeListener(_onReload);
    super.dispose();
  }

  void _onReload() => _load(force: true);

  Future<void> _load({required bool force}) async {
    CertService.checkCached(force: force).then((c) {
      if (mounted) setState(() => _certs = c);
    }).catchError((_) {});
    _api.fetchSmartProblems().then((l) {
      if (mounted) setState(() => _smartBad = l);
    }).catchError((_) {});
    _api.fetchAllContainers().then((all) {
      final m = <String, int>{};
      for (final c in all) {
        if (c.updatable) m[c.systemId] = (m[c.systemId] ?? 0) + 1;
      }
      if (mounted) setState(() => _updatable = m);
    }).catchError((_) {});
    NativeBridge.getBackupStatus().then((raw) {
      final bad = <String>[];
      try {
        final j = jsonDecode(raw);
        for (final l in (j['lines'] as List? ?? const [])) {
          if (l is Map && l['bad'] == true) {
            final note = '${l['note'] ?? ''}'.trim();
            bad.add(note.isEmpty ? '${l['name']}' : '${l['name']}: $note');
          }
        }
      } catch (_) {}
      if (mounted) setState(() => _badBackups = bad);
    });
  }

  List<_Item> _items(Map<String, bool> reboot) {
    final out = <_Item>[];
    for (final s in widget.systems) {
      if (s.isPaused || s.isPending) continue;
      void open() => widget.onOpenSystem(s);
      if (s.isDown) {
        out.add(_Item(Icons.cloud_off, Colors.redAccent,
            '${s.name}: ${tr('infra_why_offline')}', open));
        continue;
      }
      final why = <String>[];
      if (s.cpuPercent >= usageCrit) why.add('${tr('cpu')} ${s.cpuPercent.round()}%');
      if (s.memoryPercent >= usageCrit) {
        why.add('${tr('ram')} ${s.memoryPercent.round()}%');
      }
      final limit = DiskAlarms.limit(s.id);
      if (s.diskPercent >= (limit > 0 ? limit : usageCrit)) {
        why.add('${tr('disk')} ${s.diskPercent.round()}%');
      }
      final t = s.temperature;
      if (t != null && t >= 85) why.add('${t.round()}°C');
      if (why.isNotEmpty) {
        out.add(_Item(Icons.warning_amber_rounded, Colors.orangeAccent,
            '${s.name}: ${why.join(', ')}', open));
      }
    }
    for (final d in _smartBad) {
      final sys = widget.systems.where((s) => s.id == d.$1);
      if (sys.isEmpty) continue;
      out.add(_Item(
        Icons.storage,
        Colors.redAccent,
        '${sys.first.name}: ${tr('attn_smart', args: [d.$2, d.$3])}',
        () => widget.onOpenSystem(sys.first),
      ));
    }
    for (final s in widget.systems) {
      if (reboot[s.id] == true) {
        out.add(_Item(Icons.restart_alt, Colors.orangeAccent,
            '${s.name}: ${tr('attn_reboot')}', () => widget.onOpenInfra(5)));
      }
    }
    for (final s in widget.systems) {
      final p = s.pendingUpdates;
      if (p.length > 1 && p[1] > 0) {
        out.add(_Item(Icons.security_update_warning, Colors.orangeAccent,
            '${s.name}: ${tr('updates_security', args: ['${p[1]}'])}',
            () => widget.onOpenInfra(5)));
      }
    }
    for (final s in widget.systems) {
      final n = _updatable[s.id] ?? 0;
      if (n > 0) {
        out.add(_Item(Icons.system_update_alt, Colors.lightBlueAccent,
            '${s.name}: ${tr('attn_containers', args: ['$n'])}',
            () => widget.onOpenInfra(5)));
      }
    }
    for (final b in _badBackups ?? const <String>[]) {
      out.add(_Item(Icons.backup_outlined, Colors.orangeAccent,
          '${tr('attn_backup')}: $b', () => widget.onOpenInfra(3)));
    }
    for (final c in _certs ?? const <CertInfo>[]) {
      final d = c.daysLeft;
      if (d == null || d > CertService.warnDays) continue;
      out.add(_Item(
        Icons.lock_clock,
        d < 3 ? Colors.redAccent : Colors.orangeAccent,
        d < 0
            ? '${c.name}: ${tr('attn_cert_expired')}'
            : '${c.name}: ${tr('attn_cert_days', args: ['$d'])}',
        () => widget.onOpenInfra(4),
      ));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<Map<String, bool>>(
      valueListenable: RebootCheck.results,
      builder: (context, reboot, _) {
        final items = _items(reboot);
        final loaded = _certs != null && _badBackups != null;
        if (items.isEmpty) {
          if (!loaded) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                const Icon(Icons.check_circle_outline,
                    size: 18, color: Colors.greenAccent),
                const SizedBox(width: 8),
                Text(tr('attn_ok'),
                    style: TextStyle(color: scheme.onSurfaceVariant)),
              ],
            ),
          );
        }
        final shown = _expanded ? items : items.take(_maxShown).toList();
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          elevation: 0,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.priority_high,
                        size: 20, color: Colors.orangeAccent),
                    const SizedBox(width: 8),
                    Text(
                      tr('attn_title'),
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 8),
                    Text('${items.length}',
                        style: TextStyle(color: scheme.onSurfaceVariant)),
                  ],
                ),
                const SizedBox(height: 4),
                for (final it in shown)
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: it.onTap,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Icon(it.icon, size: 18, color: it.color),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(it.text,
                                maxLines: 2, overflow: TextOverflow.ellipsis),
                          ),
                          const Icon(Icons.chevron_right,
                              size: 18, color: Colors.white38),
                          const SizedBox(width: 4),
                        ],
                      ),
                    ),
                  ),
                if (items.length > _maxShown)
                  TextButton(
                    onPressed: () => setState(() => _expanded = !_expanded),
                    child: Text(_expanded
                        ? tr('attn_less')
                        : tr('attn_more', args: ['${items.length - _maxShown}'])),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
