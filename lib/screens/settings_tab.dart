import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/screens/alerts_screen.dart';
import 'package:beszel_pro/screens/appearance_screen.dart';
import 'package:beszel_pro/screens/backup_settings_screen.dart';
import 'package:beszel_pro/screens/dashboard_screen.dart';
import 'package:beszel_pro/screens/notification_settings_screen.dart';
import 'package:beszel_pro/screens/user_info_screen.dart';
import 'package:beszel_pro/services/native_bridge.dart';
import 'package:beszel_pro/services/settings_backup.dart';
import 'package:beszel_pro/screens/connection_settings_screen.dart';
import 'package:beszel_pro/screens/widget_settings_screen.dart';
import 'package:beszel_pro/widgets/language_menu.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Settings tab: the entries that used to live in the account menu.
class SettingsTab extends StatelessWidget {
  final List<System> systems;

  const SettingsTab({super.key, required this.systems});

  Future<void> _settingsBackup(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(tr('sbackup_hint')),
            ),
            ListTile(
              leading: const Icon(Icons.copy),
              title: Text(tr('sbackup_export')),
              onTap: () => Navigator.pop(ctx, 'export'),
            ),
            ListTile(
              leading: const Icon(Icons.paste),
              title: Text(tr('sbackup_import')),
              onTap: () => Navigator.pop(ctx, 'import'),
            ),
          ],
        ),
      ),
    );
    if (choice == 'export') {
      final text = await SettingsBackup.exportText();
      await Clipboard.setData(ClipboardData(text: text));
      messenger.showSnackBar(SnackBar(content: Text(tr('sbackup_copied'))));
    } else if (choice == 'import') {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      try {
        final n = await SettingsBackup.importText(data?.text ?? '');
        messenger.showSnackBar(
          SnackBar(content: Text(tr('sbackup_done', args: ['$n']))),
        );
      } catch (_) {
        messenger.showSnackBar(SnackBar(content: Text(tr('sbackup_bad'))));
      }
    }
  }

  Future<void> _pickShortcut(BuildContext context) async {
    final options = <(String, String)>[
      ('overview', tr('nav_overview')),
      ('infra', tr('nav_infra')),
      ('links', tr('nav_links')),
      ('terminal', tr('nav_terminal')),
    ];
    final messenger = ScaffoldMessenger.of(context);
    final picked = await showModalBottomSheet<(String, String)>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(tr('shortcut_hint')),
            ),
            for (final o in options)
              ListTile(
                title: Text(o.$2),
                onTap: () => Navigator.pop(ctx, o),
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    final ok = await NativeBridge.pinShortcut(picked.$1, picked.$2);
    messenger.showSnackBar(
      SnackBar(content: Text(tr(ok ? 'shortcut_asked' : 'shortcut_failed'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    Widget tile(IconData icon, String title, VoidCallback onTap,
        {Color? color}) {
      return Card(
        margin: const EdgeInsets.only(bottom: 10),
        elevation: 0,
        child: ListTile(
          leading: Icon(icon, color: color ?? scheme.primary),
          title: Text(title, style: TextStyle(color: color)),
          trailing: color == null ? const Icon(Icons.chevron_right) : null,
          onTap: onTap,
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: [
        tile(
          Icons.person,
          tr('menu_user'),
          () => Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const UserInfoScreen())),
        ),
        tile(
          Icons.view_quilt,
          tr('appearance'),
          () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const AppearanceScreen(fromSettings: true),
            ),
          ),
        ),
        tile(
          Icons.language,
          tr('menu_language'),
          () => showLanguageDialog(context),
        ),
        tile(
          Icons.notifications,
          tr('alerts'),
          () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => AlertsScreen(systems: systems)),
          ),
        ),
        tile(
          Icons.notifications_active_outlined,
          tr('notif_settings'),
          () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const NotificationSettingsScreen(),
            ),
          ),
        ),
        tile(
          Icons.backup_outlined,
          tr('backup_title'),
          () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const BackupSettingsScreen()),
          ),
        ),
        tile(
          Icons.home_outlined,
          tr('connection'),
          () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const ConnectionSettingsScreen(),
            ),
          ),
        ),
        tile(
          Icons.save_alt,
          tr('sbackup_title'),
          () => _settingsBackup(context),
        ),
        tile(
          Icons.add_to_home_screen,
          tr('shortcut_title'),
          () => _pickShortcut(context),
        ),
        tile(
          Icons.widgets_outlined,
          tr('widgets'),
          () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const WidgetSettingsScreen()),
          ),
        ),
        const SizedBox(height: 12),
        tile(
          Icons.logout,
          tr('logout'),
          () => performLogout(context),
          color: Colors.red,
        ),
      ],
    );
  }
}
