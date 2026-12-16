import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/screens/terminal_screen.dart';
import 'package:beszel_pro/services/biometric_service.dart';
import 'package:beszel_pro/services/ssh_service.dart';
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

  @override
  void initState() {
    super.initState();
    _loadKey();
    TerminalTab.keyChanged.addListener(_loadKey);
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
        for (final s in widget.systems)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            elevation: 0,
            child: ListTile(
              contentPadding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
              leading: Icon(Icons.terminal, color: scheme.primary),
              title: Text(
                s.name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                s.host,
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              trailing: IconButton(
                icon: const Icon(Icons.settings_outlined),
                tooltip: tr('term_user'),
                onPressed: () => _editServer(s),
              ),
              onTap: () => _open(s),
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
