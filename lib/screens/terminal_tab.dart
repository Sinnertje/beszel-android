import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/screens/terminal_screen.dart';
import 'package:beszel_pro/services/biometric_service.dart';
import 'package:beszel_pro/services/ssh_service.dart';
import 'package:beszel_pro/utils/format.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Terminal tab: the SSH key of this phone and the list of servers.
class TerminalTab extends StatefulWidget {
  final List<System> systems;

  const TerminalTab({super.key, required this.systems});

  /// Bumped when the key is created or deleted, so the tab reloads it.
  static final ValueNotifier<int> keyChanged = ValueNotifier<int>(0);

  /// Opens the SSH key sheet (used by the three-dot menu).
  static Future<void> showKeySheet(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _KeySheet(),
    );
  }

  @override
  State<TerminalTab> createState() => _TerminalTabState();
}

class _TerminalTabState extends State<TerminalTab> {
  String? _publicKey;
  bool _loaded = false;

  /// `user@host:port` per system id, shown under the server name.
  final Map<String, String> _labels = {};

  @override
  void initState() {
    super.initState();
    _loadKey();
    _loadLabels();
    TerminalTab.keyChanged.addListener(_loadKey);
  }

  @override
  void didUpdateWidget(covariant TerminalTab old) {
    super.didUpdateWidget(old);
    if (old.systems.length != widget.systems.length) _loadLabels();
  }

  Future<void> _loadLabels() async {
    final map = <String, String>{};
    for (final s in widget.systems) {
      final user = await SshPrefs.user(s.id);
      final port = await SshPrefs.port(s.id);
      map[s.id] = '${user.isEmpty ? '' : '$user@'}${s.host}:$port';
    }
    if (mounted) {
      setState(() {
        _labels
          ..clear()
          ..addAll(map);
      });
    }
  }

  @override
  void dispose() {
    TerminalTab.keyChanged.removeListener(_loadKey);
    super.dispose();
  }

  Future<void> _loadKey() async {
    final line = await SshKeys.publicLine();
    if (mounted) {
      setState(() {
        _publicKey = line;
        _loaded = true;
      });
    }
  }

  /// Asks for username and port; returns false when cancelled.
  Future<bool> _editServer(System s) async {
    final user = TextEditingController(text: await SshPrefs.user(s.id));
    final port = TextEditingController(text: '${await SshPrefs.port(s.id)}');
    if (!mounted) return false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: user,
              autocorrect: false,
              decoration: InputDecoration(labelText: tr('term_user')),
            ),
            TextField(
              controller: port,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: tr('term_port')),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('term_cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('term_save')),
          ),
        ],
      ),
    );
    if (ok != true || user.text.trim().isEmpty) return false;
    await SshPrefs.saveServer(
      s.id,
      user.text.trim(),
      int.tryParse(port.text.trim()) ?? 22,
    );
    await _loadLabels();
    return true;
  }

  Future<void> _open(System s) async {
    if (_publicKey == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(tr('term_need_key'))));
      return;
    }
    var user = await SshPrefs.user(s.id);
    if (user.isEmpty) {
      if (!await _editServer(s)) return;
      user = await SshPrefs.user(s.id);
    }
    final port = await SshPrefs.port(s.id);
    final unlocked = await BiometricService().authenticate(
      reason: tr('term_auth_reason'),
    );
    if (!mounted) return;
    if (!unlocked) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(tr('term_auth_failed'))));
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TerminalScreen(
          title: s.name,
          host: s.host,
          port: port,
          user: user,
        ),
      ),
    );
  }

  Widget _miniRing(double percent, String label) {
    final p = percent.isNaN ? 0.0 : percent.clamp(0.0, 100.0);
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 34,
            height: 34,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CircularProgressIndicator(
                  value: p / 100,
                  strokeWidth: 3.5,
                  color: usageColor(p),
                  backgroundColor: Colors.white.withValues(alpha: 0.08),
                ),
                Text(
                  '${p.round()}',
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(fontSize: 9, color: Colors.white54),
          ),
        ],
      ),
    );
  }

  Widget _serverRow(System s, ColorScheme scheme) {
    final up = s.isUp;
    final down = s.isDown;
    final Color tone = up
        ? Colors.greenAccent
        : down
        ? Colors.redAccent
        : Colors.white38;
    return InkWell(
      onTap: down ? null : () => _open(s),
      child: Opacity(
        opacity: down ? 0.5 : 1,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: tone.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.terminal, color: tone, size: 22),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            s.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: tone,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _labels[s.id] ?? s.host,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontFamily: 'monospace',
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (up) ...[
                _miniRing(s.cpuPercent, 'CPU'),
                _miniRing(s.memoryPercent, 'RAM'),
              ],
              IconButton(
                icon: const Icon(Icons.settings_outlined, size: 20),
                color: Colors.white54,
                tooltip: tr('term_user'),
                onPressed: () => _editServer(s),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: [
        if (_loaded && _publicKey == null)
          Card(
            margin: const EdgeInsets.only(bottom: 16),
            elevation: 0,
            child: ListTile(
              leading: Icon(Icons.vpn_key_outlined, color: scheme.primary),
              title: Text(tr('term_key_none_short')),
              subtitle: Text(tr('term_key_create')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => TerminalTab.showKeySheet(context),
            ),
          ),
        if (widget.systems.isNotEmpty)
          Card(
            margin: EdgeInsets.zero,
            elevation: 0,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < widget.systems.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      indent: 72,
                      color: scheme.outlineVariant.withValues(alpha: 0.5),
                    ),
                  _serverRow(widget.systems[i], scheme),
                ],
              ],
            ),
          ),
      ],
    );
  }
}


/// Bottom sheet with the SSH key of this phone: show, copy, create, delete.
class _KeySheet extends StatefulWidget {
  const _KeySheet();

  @override
  State<_KeySheet> createState() => _KeySheetState();
}

class _KeySheetState extends State<_KeySheet> {
  String? _publicKey;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final line = await SshKeys.publicLine();
    if (mounted) {
      setState(() {
        _publicKey = line;
        _loaded = true;
      });
    }
    TerminalTab.keyChanged.value++;
  }

  Future<void> _create() async {
    await SshKeys.generate();
    await _load();
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(tr('term_key_delete_q')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('term_cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('term_delete')),
          ),
        ],
      ),
    );
    if (ok == true) {
      await SshKeys.delete();
      await _load();
    }
  }

  Future<void> _copy() async {
    final key = _publicKey;
    if (key == null) return;
    await Clipboard.setData(ClipboardData(text: key));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(tr('term_key_copied'))));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.vpn_key_outlined, color: scheme.primary),
                const SizedBox(width: 10),
                Text(
                  tr('term_key_title'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (!_loaded)
              const LinearProgressIndicator()
            else if (_publicKey == null) ...[
              Text(tr('term_key_none')),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _create,
                  child: Text(tr('term_key_create')),
                ),
              ),
            ] else ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: SelectableText(
                  _publicKey!,
                  style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _copy,
                  icon: const Icon(Icons.copy, size: 18),
                  label: Text(tr('term_key_copy')),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton.icon(
                  onPressed: _delete,
                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                  label: Text(
                    tr('term_key_delete'),
                    style: const TextStyle(color: Colors.red),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
