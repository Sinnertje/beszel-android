import 'package:beszel_pro/services/native_bridge.dart';
import 'package:beszel_pro/widgets/backup_status_view.dart';
import 'package:flutter/material.dart';

/// Result of the last daily backup check (Proxmox Backup Server).
class BackupsCard extends StatefulWidget {
  const BackupsCard({super.key});

  @override
  State<BackupsCard> createState() => _BackupsCardState();
}

class _BackupsCardState extends State<BackupsCard> {
  String? _json;

  @override
  void initState() {
    super.initState();
    NativeBridge.getBackupStatus().then((v) {
      if (mounted) setState(() => _json = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final json = _json;
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: json == null
            ? const LinearProgressIndicator()
            : BackupStatusView(json: json),
      ),
    );
  }
}
