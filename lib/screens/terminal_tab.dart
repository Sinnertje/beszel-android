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

  Future<void> _createKey() async {
    await SshKeys.generate();
    await _loadKey();
  }

  Future<void> _deleteKey() async {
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
      await _loadKey();
    }
  }

  Future<void> _copyKey() async {
    final key = _publicKey;
    if (key == null) return;
    await Clipboard.setData(ClipboardData(text: key));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(tr('term_key_copied'))));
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
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          margin: const EdgeInsets.only(bottom: 16),
          elevation: 0,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.vpn_key_outlined, color: scheme.primary),
                    const SizedBox(width: 10),
                    Text(
                      tr('term_key_title'),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (!_loaded)
                  const LinearProgressIndicator()
                else if (_publicKey == null) ...[
                  Text(tr('term_key_none')),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _createKey,
                    child: Text(tr('term_key_create')),
                  ),
                ] else ...[
                  Text(
                    _publicKey!,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      FilledButton.tonal(
                        onPressed: _copyKey,
                        child: Text(tr('term_key_copy')),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: _deleteKey,
                        child: Text(
                          tr('term_key_delete'),
                          style: const TextStyle(color: Colors.red),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            tr('term_servers'),
            style: TextStyle(
              fontSize: 12,
              letterSpacing: 1.2,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        for (final s in widget.systems)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            elevation: 0,
            child: ListTile(
              leading: Icon(Icons.terminal, color: scheme.primary),
              title: Text(s.name),
              subtitle: Text(s.host),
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
