import 'dart:async';

import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/services/biometric_service.dart';
import 'package:beszel_pro/services/ssh_service.dart';
import 'package:beszel_pro/services/update_manager_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Apps of the guests that the update manager on a Proxmox host looks after:
/// what is new, a button to update and per app what may happen on its own.
class UpdateManagerCard extends StatefulWidget {
  final List<System> systems;

  const UpdateManagerCard({super.key, required this.systems});

  @override
  State<UpdateManagerCard> createState() => _UpdateManagerCardState();
}

class _UpdateManagerCardState extends State<UpdateManagerCard> {
  UpdateManagerService? _service;
  ManagerState? _state;
  String? _error;
  bool _loading = true;
  bool _busy = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  /// The first Proxmox host that has the update manager installed.
  Future<void> _load() async {
    _poll?.cancel();
    String? error;
    UpdateManagerService? service;
    ManagerState? state;
    for (final s in widget.systems) {
      if (!await SshPrefs.isProxmox(s.id)) continue;
      final user = await SshPrefs.user(s.id);
      if (user.isEmpty) continue;
      final candidate = UpdateManagerService(
        s.host,
        await SshPrefs.port(s.id),
        user,
      );
      try {
        final found = await candidate.load();
        if (found == null) continue;
        service = candidate;
        state = found;
        break;
      } catch (e) {
        error = '$e'.replaceFirst('Exception: ', '');
      }
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _service = service ?? _service;
      _state = state ?? _state;
      _error = state == null ? error : null;
    });
    if (state?.running ?? false) {
      _poll = Timer(const Duration(seconds: 10), _load);
    }
  }

  /// Fingerprint, then one action on the server and reload.
  Future<void> _act(Future<void> Function() action, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    final unlocked = await BiometricService().authenticate(
      reason: tr('um_auth_reason'),
    );
    if (!unlocked) {
      messenger.showSnackBar(SnackBar(content: Text(tr('term_auth_failed'))));
      return;
    }
    if (mounted) setState(() => _busy = true);
    try {
      await action();
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(tr('um_failed', args: ['$e']))),
      );
    }
    // give a started run a moment to take its lock
    await Future.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _busy = false);
    await _load();
  }

  Future<void> _confirmUpdate(ManagedGuest g, ManagedApp a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('um_update_title', args: [_title(a)])),
        content: Text(tr('um_update_text', args: [g.name])),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('um_update')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _act(() => _service!.update(g.id, a.name), tr('um_started'));
  }

  Future<void> _chooseMode(ManagedApp a) async {
    final mode = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(_title(a))),
            for (final m in UpdateManagerService.modes)
              ListTile(
                leading: Icon(
                  a.mode == m
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                title: Text(tr('um_mode_$m')),
                subtitle: Text(tr('um_mode_${m}_hint')),
                onTap: () => Navigator.pop(ctx, m),
              ),
          ],
        ),
      ),
    );
    if (mode == null || mode == a.mode || !mounted) return;
    await _act(
      () => _service!.setMode(_state!, a, mode),
      tr('um_saved'),
    );
  }

  String _title(ManagedApp a) => a.isSystem ? tr('um_system') : a.name;

  String _two(int v) => v.toString().padLeft(2, '0');

  String _fmt(DateTime t) =>
      '${_two(t.day)}-${_two(t.month)} ${_two(t.hour)}:${_two(t.minute)}';

  Widget _row(ManagedGuest g, ManagedApp a) {
    final running = _state!.running;
    final lines = <Widget>[];
    void line(String text, Color color) => lines.add(
      Text(text, style: TextStyle(fontSize: 12, color: color)),
    );
    if (a.hasUpdate) {
      line(
        a.isSystem
            ? tr(
                'um_packages',
                args: [
                  a.items
                      .firstWhere((i) => i.state == 'update')
                      .image
                      .split(' ')
                      .first,
                ],
              )
            : tr('um_new_version'),
        Colors.orange,
      );
    }
    for (final r in a.releases) {
      line(tr('um_release', args: [r]), Colors.lightBlueAccent);
    }
    if (a.rebootNeeded) line(tr('um_reboot'), Colors.orange);
    if (a.unknown) line(tr('um_unknown'), Colors.grey);
    if (lines.isEmpty) line(tr('um_current'), Colors.green);
    line(tr('um_mode_${a.mode}'), Colors.grey);

    return InkWell(
      onTap: _busy || running ? null : () => _chooseMode(a),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _title(a),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  ...lines,
                ],
              ),
            ),
            // "notify only" is never updated by the server, so no button then
            if (a.hasUpdate && a.mode != 'notify')
              FilledButton(
                onPressed: _busy || running
                    ? null
                    : () => _confirmUpdate(g, a),
                child: Text(tr('um_update')),
              ),
          ],
        ),
      ),
    );
  }

  Widget _card(List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final state = _state;
    if (state == null) {
      // nothing installed (or no Proxmox host chosen): stay out of the way
      if (_loading || _error == null) return const SizedBox.shrink();
      return _card([
        Text(tr('um_failed', args: [_error!])),
      ]);
    }
    return Column(
      children: [
        for (final g in state.guests)
          _card([
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr('um_title', args: [g.name]),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (state.running || _busy)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            Text(
              state.running
                  ? tr('um_running')
                  : tr('um_checked', args: [_fmt(g.checked)]),
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            if (_error != null)
              Text(
                tr('um_failed', args: [_error!]),
                style: const TextStyle(color: Colors.red),
              ),
            const SizedBox(height: 8),
            for (final a in g.apps) _row(g, a),
            if (g.skipped.isNotEmpty)
              Text(
                tr('um_skipped', args: [g.skipped.join(', ')]),
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy || state.running
                  ? null
                  : () => _act(() => _service!.run(g.id), tr('um_started')),
              icon: const Icon(Icons.refresh),
              label: Text(tr('um_check_now')),
            ),
          ]),
      ],
    );
  }
}
