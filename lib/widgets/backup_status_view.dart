import 'dart:convert';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Shows the result of a backup check (JSON from the Android side).
class BackupStatusView extends StatelessWidget {
  final String json;

  const BackupStatusView({super.key, required this.json});

  @override
  Widget build(BuildContext context) {
    if (json.isEmpty) {
      return Text(tr('backup_none'), style: const TextStyle(color: Colors.grey));
    }
    Map<String, dynamic> data;
    try {
      data = jsonDecode(json) as Map<String, dynamic>;
    } catch (_) {
      return Text(tr('backup_none'), style: const TextStyle(color: Colors.grey));
    }
    final lines = (data['lines'] as List?) ?? const [];
    final error = (data['error'] as String?) ?? '';
    final at = DateTime.fromMillisecondsSinceEpoch(
      (data['checkedAt'] as num?)?.toInt() ?? 0,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(error, style: const TextStyle(color: Colors.orange)),
          ),
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    (l as Map)['name'] as String? ?? '',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _age((l['hours'] as num?)?.toDouble() ?? 0, l['note'] as String? ?? ''),
                  style: TextStyle(
                    color: l['bad'] == true ? Colors.red : Colors.green,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 6),
        Text(
          tr('backup_checked', args: [DateFormat('d MMM HH:mm').format(at)]),
          style: const TextStyle(color: Colors.grey, fontSize: 12),
        ),
      ],
    );
  }

  String _age(double hours, String note) {
    final age = hours >= 48
        ? tr('backup_days_ago', args: ['${(hours / 24).floor()}'])
        : tr('backup_hours_ago', args: ['${hours.floor()}']);
    return note.isEmpty ? age : '$age · $note';
  }
}
