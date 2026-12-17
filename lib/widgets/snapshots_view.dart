import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/services/biometric_service.dart';
import 'package:beszel_pro/services/snapshot_service.dart';
import 'package:beszel_pro/services/ssh_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

class _HostState {
  final System system;
  String user = '';
  int port = 22;
  bool loading = true;
  String? error;
  List<PveGuest>? guests;

  _HostState(this.system);
}

/// Snapshots of the VMs and containers on the Proxmox servers (over SSH).
class SnapshotsView extends StatefulWidget {
  final List<System> systems;

  const SnapshotsView({super.key, required this.systems});

  @override
  State<SnapshotsView> createState() => _SnapshotsViewState();
}

class _SnapshotsViewState extends State<SnapshotsView> {
  List<_HostState>? _hosts;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final hosts = <_HostState>[];
    for (final s in widget.systems) {
      if (await SshPrefs.isProxmox(s.id)) hosts.add(_HostState(s));
    }
    if (!mounted) return;
    setState(() => _hosts = hosts);
    await Future.wait(hosts.map(_loadHost));
  }

  Future<void> _reloadAll() async {
    final hosts = _hosts;
    if (hosts == null) return;
    await Future.wait(hosts.map(_loadHost));
  }

  Future<void> _loadHost(_HostState h) async {
    if (mounted) {
      setState(() {
        h.loading = true;
        h.error = null;
      });
    }
    try {
      h.user = await SshPrefs.user(h.system.id);
      h.port = await SshPrefs.port(h.system.id);
      if (h.user.isEmpty) throw Exception(tr('restart_need_user'));
      final guests = await SnapshotService.load(
        host: h.system.host,
        port: h.port,
        user: h.user,
      );
      h.guests = guests;
    } catch (e) {
      h.error = '$e'.replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => h.loading = false);
  }

  String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return tr('kuma_now');
    if (d.inHours < 1) return tr('kuma_min_ago', args: ['${d.inMinutes}']);
    if (d.inDays < 1) return tr('kuma_hours_ago', args: ['${d.inHours}']);
    return tr('backup_days_ago', args: ['${d.inDays}']);
  }

  String _two(int v) => v.toString().padLeft(2, '0');

  String _fmt(DateTime t) =>
      '${_two(t.day)}-${_two(t.month)}-${t.year} ${_two(t.hour)}:${_two(t.minute)}';

  /// Fingerprint, then runs one change on the server and reloads the host.
  Future<void> _run(
    _HostState h,
    String busyText,
    String okText,
    Future<SshResult> Function() action,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final unlocked = await BiometricService().authenticate(
      reason: tr('snap_auth_reason'),
    );
    if (!unlocked) {
      messenger.showSnackBar(SnackBar(content: Text(tr('term_auth_failed'))));
      return;
    }
    if (mounted) setState(() => _busy = true);
    messenger.showSnackBar(SnackBar(content: Text(busyText)));
    try {
      final r = await action();
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(r.ok ? okText : tr('snap_failed', args: [r.output])),
        ),
      );
    } catch (e) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(content: Text(tr('snap_failed', args: ['$e']))),
      );
    }
    if (mounted) setState(() => _busy = false);
    await _loadHost(h);
  }

  Future<void> _create(_HostState h, PveGuest g) async {
    final name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(tr('snap_create_title', args: [g.name])),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: name,
                autocorrect: false,
                onChanged: (_) => setLocal(() {}),
                decoration: InputDecoration(
                  labelText: tr('snap_name'),
                  hintText: 'voor-update',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                tr('snap_name_hint'),
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
              if (g.isVm) ...[
                const SizedBox(height: 8),
                Text(
                  tr('snap_vm_note'),
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('cancel')),
            ),
            FilledButton(
              onPressed: SnapshotService.validName(name.text.trim())
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: Text(tr('snap_make')),
            ),
          ],
        ),
      ),
    );
    final value = name.text.trim();
    if (ok != true || !SnapshotService.validName(value) || !mounted) return;
    final now = DateTime.now();
    await _run(
      h,
      tr('snap_busy_create'),
      tr('snap_created', args: [value]),
      () => SnapshotService.create(
        host: h.system.host,
        port: h.port,
        user: h.user,
        guest: g,
        name: value,
        description: 'Haven Monitor ${_fmt(now)}',
      ),
    );
  }

  Future<void> _delete(_HostState h, PveGuest g, PveSnapshot s) async {
    if (!SnapshotService.validName(s.name)) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('snap_delete_title', args: [s.name])),
        content: Text(tr('snap_delete_body', args: [g.name])),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('term_delete')),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _run(
      h,
      tr('snap_busy_delete'),
      tr('snap_deleted', args: [s.name]),
      () => SnapshotService.delete(
        host: h.system.host,
        port: h.port,
        user: h.user,
        guest: g,
        name: s.name,
      ),
    );
  }

  Future<void> _rollback(_HostState h, PveGuest g, PveSnapshot s) async {
    if (!SnapshotService.validName(s.name)) return;
    final typed = TextEditingController();
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(tr('snap_rollback_title', args: [g.name])),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(
                  'snap_rollback_body',
                  args: [s.name, s.time == null ? '' : _fmt(s.time!)],
                ),
              ),
              const SizedBox(height: 12),
              Text(tr('snap_rollback_type', args: [s.name])),
              TextField(
                controller: typed,
                autocorrect: false,
                onChanged: (_) => setLocal(() {}),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('cancel')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: typed.text.trim() == s.name
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: Text(tr('snap_rollback_do')),
            ),
          ],
        ),
      ),
    );
    if (sure != true || !mounted) return;
    await _run(
      h,
      tr('snap_busy_rollback'),
      tr('snap_rolled_back', args: [s.name]),
      () => SnapshotService.rollback(
        host: h.system.host,
        port: h.port,
        user: h.user,
        guest: g,
        name: s.name,
      ),
    );
  }

  Widget _guestTile(_HostState h, PveGuest g) {
    final scheme = Theme.of(context).colorScheme;
    final newest = g.newest;
    final old = newest != null && DateTime.now().difference(newest).inDays >= 7;
    final kind = g.isVm ? tr('snap_vm') : tr('snap_ct');
    final info = g.snapshots.isEmpty
        ? tr('snap_none')
        : tr(
            'snap_count',
            args: [
              '${g.snapshots.length}',
              newest == null ? '' : _ago(newest),
            ],
          );
    return ExpansionTile(
      key: PageStorageKey('snap-${h.system.id}-${g.type}-${g.id}'),
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Icon(
        g.isVm ? Icons.computer_outlined : Icons.inventory_2_outlined,
        color: g.status == 'running' ? scheme.primary : Colors.grey,
      ),
      title: Text('${g.id} · ${g.name}'),
      subtitle: Text(
        '$kind · $info',
        style: TextStyle(color: old ? Colors.orange : null),
      ),
      children: [
        for (final s in g.snapshots)
          ListTile(
            dense: true,
            contentPadding: const EdgeInsets.only(left: 16, right: 0),
            title: Text(s.name),
            subtitle: Text(
              [
                if (s.time != null) _fmt(s.time!),
                if (s.description.isNotEmpty) s.description,
              ].join(' · '),
            ),
            trailing: PopupMenuButton<String>(
              enabled: !_busy,
              onSelected: (v) {
                if (v == 'rollback') _rollback(h, g, s);
                if (v == 'delete') _delete(h, g, s);
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'rollback',
                  child: Text(tr('snap_rollback_menu')),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(tr('term_delete')),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _busy ? null : () => _create(h, g),
            icon: const Icon(Icons.add),
            label: Text(tr('snap_make')),
          ),
        ),
      ],
    );
  }

  Widget _hostCard(_HostState h) {
    final guests = h.guests;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    h.system.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.refresh),
                  tooltip: tr('refresh'),
                  onPressed: h.loading ? null : () => _loadHost(h),
                ),
              ],
            ),
            if (h.loading) const LinearProgressIndicator(),
            if (h.error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  tr('snap_error', args: [h.error!]),
                  style: const TextStyle(color: Colors.red),
                ),
              ),
            if (guests != null && guests.isEmpty && h.error == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(tr('snap_no_guests')),
              ),
            if (guests != null)
              for (final g in guests) _guestTile(h, g),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hosts = _hosts;
    return RefreshIndicator(
      onRefresh: _reloadAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        children: [
          if (hosts == null)
            const LinearProgressIndicator()
          else if (hosts.isEmpty)
            Text(tr('snap_hint'))
          else ...[
            Text(
              tr('snap_note'),
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 12),
            for (final h in hosts) _hostCard(h),
          ],
        ],
      ),
    );
  }
}
