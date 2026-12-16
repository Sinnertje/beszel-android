import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/services/alert_prefs.dart';
import 'package:beszel_pro/services/pocketbase_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Pick the disk limit (percent) per server, or switch the alarm off.
class DiskAlarmScreen extends StatefulWidget {
  const DiskAlarmScreen({super.key});

  @override
  State<DiskAlarmScreen> createState() => _DiskAlarmScreenState();
}

class _DiskAlarmScreenState extends State<DiskAlarmScreen> {
  List<System> _systems = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await DiskAlarms.load();
      final records = await PocketBaseService().pb
          .collection('systems')
          .getFullList(sort: 'name');
      if (!mounted) return;
      setState(() {
        _systems = records.map(System.fromRecord).toList();
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _edit(System s) async {
    var limit = DiskAlarms.limit(s.id);
    var on = limit > 0;
    var value = (on ? limit : DiskAlarms.defaultPercent).toDouble();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(s.name),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('disk_alarm_on')),
                value: on,
                onChanged: (v) => setLocal(() => on = v),
              ),
              if (on) ...[
                Text(
                  tr('disk_alarm_at', args: ['${value.round()}']),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Slider(
                  min: 50,
                  max: 99,
                  divisions: 49,
                  value: value,
                  label: '${value.round()}%',
                  onChanged: (v) => setLocal(() => value = v),
                ),
              ],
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
      ),
    );
    if (saved != true) return;
    await DiskAlarms.setLimit(s.id, on ? value.round() : 0);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr('disk_alarm_title'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!, style: const TextStyle(color: Colors.red)))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    tr('disk_alarm_hint'),
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
                Card(
                  elevation: 0,
                  child: Column(
                    children: [
                      for (final s in _systems)
                        ListTile(
                          title: Text(s.name),
                          subtitle: Text(
                            tr('disk_alarm_now', args: ['${s.diskPercent.round()}']),
                          ),
                          trailing: Text(
                            DiskAlarms.limit(s.id) > 0
                                ? '${DiskAlarms.limit(s.id)}%'
                                : tr('disk_alarm_off'),
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: DiskAlarms.limit(s.id) > 0
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                          onTap: () => _edit(s),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
