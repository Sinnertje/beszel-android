import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/services/biometric_service.dart';
import 'package:beszel_pro/services/ssh_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Actions on a container that run over SSH.
class ContainerActions {
  /// Asks to confirm, unlocks with the fingerprint and restarts the container.
  /// Returns true when the restart worked.
  static Future<bool> restart(
    BuildContext context,
    System system,
    String name,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]*$').hasMatch(name)) {
      messenger.showSnackBar(SnackBar(content: Text(tr('restart_bad_name'))));
      return false;
    }
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('restart_title', args: [name])),
        content: Text(tr('restart_body', args: [system.name])),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('restart_do')),
          ),
        ],
      ),
    );
    if (sure != true) return false;
    final user = await SshPrefs.user(system.id);
    if (user.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(tr('restart_need_user'))));
      return false;
    }
    final unlocked = await BiometricService().authenticate(
      reason: tr('restart_auth_reason'),
    );
    if (!unlocked) {
      messenger.showSnackBar(SnackBar(content: Text(tr('term_auth_failed'))));
      return false;
    }
    final port = await SshPrefs.port(system.id);
    messenger.showSnackBar(SnackBar(content: Text(tr('restart_busy'))));
    try {
      final r = await SshExec.run(
        host: system.host,
        port: port,
        user: user,
        command: "docker restart '$name' || sudo -n docker restart '$name'",
      );
      messenger.hideCurrentSnackBar();
      if (r.ok) {
        messenger.showSnackBar(
          SnackBar(content: Text(tr('restart_ok', args: [name]))),
        );
        return true;
      }
      messenger.showSnackBar(
        SnackBar(content: Text(tr('restart_failed', args: [r.output]))),
      );
    } catch (e) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(content: Text(tr('restart_failed', args: ['$e']))),
      );
    }
    return false;
  }
}
