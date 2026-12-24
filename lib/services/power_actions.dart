import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/services/biometric_service.dart';
import 'package:beszel_pro/services/ssh_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Restart or shut down a server over SSH (menu on a long press).
class PowerActions {
  /// Bottom sheet with the choices for [system].
  static Future<void> show(BuildContext context, System system) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                system.name,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.restart_alt, color: Colors.amber),
              title: Text(tr('power_reboot')),
              onTap: () => Navigator.pop(ctx, 'reboot'),
            ),
            ListTile(
              leading: const Icon(Icons.power_settings_new, color: Colors.red),
              title: Text(tr('power_shutdown')),
              onTap: () => Navigator.pop(ctx, 'shutdown'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    await _run(context, system, choice == 'shutdown');
  }

  static Future<void> _run(
    BuildContext context,
    System system,
    bool shutdown,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final user = await SshPrefs.user(system.id);
    if (user.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(tr('restart_need_user'))));
      return;
    }
    final proxmox = await SshPrefs.isProxmox(system.id);
    if (!context.mounted) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          tr(shutdown ? 'power_shutdown_q' : 'power_reboot_q', args: [system.name]),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr(shutdown ? 'power_shutdown_body' : 'power_reboot_body')),
            if (proxmox) ...[
              const SizedBox(height: 12),
              Text(
                tr('power_proxmox_warn'),
                style: const TextStyle(color: Colors.amber),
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
            style: FilledButton.styleFrom(
              backgroundColor: shutdown ? Colors.red : null,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr(shutdown ? 'power_do_shutdown' : 'power_do_reboot')),
          ),
        ],
      ),
    );
    if (sure != true) return;
    final unlocked = await BiometricService().authenticate(
      reason: tr('power_auth_reason'),
    );
    if (!unlocked) {
      messenger.showSnackBar(SnackBar(content: Text(tr('term_auth_failed'))));
      return;
    }
    final port = await SshPrefs.port(system.id);
    final verb = shutdown ? 'poweroff' : 'reboot';
    // The command runs in the background after a short wait, so the SSH call can end normally.
    final command = user == 'root'
        ? "(nohup sh -c 'sleep 2; $verb' >/dev/null 2>&1 &); echo OK"
        : "if sudo -n true 2>/dev/null; then (nohup sudo -n sh -c 'sleep 2; $verb' >/dev/null 2>&1 &); echo OK; else echo NOSUDO; exit 3; fi";
    messenger.showSnackBar(SnackBar(content: Text(tr('power_busy'))));
    try {
      final r = await SshExec.run(
        host: system.host,
        port: port,
        user: user,
        command: command,
      );
      messenger.hideCurrentSnackBar();
      if (r.ok) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              tr(shutdown ? 'power_shutdown_ok' : 'power_reboot_ok', args: [system.name]),
            ),
          ),
        );
      } else if (r.output.contains('NOSUDO')) {
        messenger.showSnackBar(SnackBar(content: Text(tr('power_nosudo'))));
      } else {
        messenger.showSnackBar(
          SnackBar(content: Text(tr('power_failed', args: [r.output]))),
        );
      }
    } catch (e) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(content: Text(tr('power_failed', args: ['$e']))),
      );
    }
  }
}
