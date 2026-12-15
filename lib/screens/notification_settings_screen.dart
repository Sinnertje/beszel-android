import 'package:beszel_pro/services/native_bridge.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Quiet hours and the daily summary notification.
class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  bool _quietOn = false;
  int _quietStart = 23 * 60;
  int _quietEnd = 7 * 60;
  bool _summaryOn = false;
  int _summaryTime = 8 * 60;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _quietOn = p.getBool('quiet_on') ?? false;
      _quietStart = p.getInt('quiet_start_min') ?? 23 * 60;
      _quietEnd = p.getInt('quiet_end_min') ?? 7 * 60;
      _summaryOn = p.getBool('daily_summary_on') ?? false;
      _summaryTime = p.getInt('daily_summary_min') ?? 8 * 60;
      _loaded = true;
    });
  }

  String _fmt(int minutes) {
    final t = TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
    return t.format(context);
  }

  Future<int?> _pick(int current) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
    );
    if (t == null) return null;
    return t.hour * 60 + t.minute;
  }

  Future<void> _saveSummary() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('daily_summary_on', _summaryOn);
    await p.setInt('daily_summary_min', _summaryTime);
    await NativeBridge.scheduleDailySummary();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget card(List<Widget> children) => Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      child: Column(children: children),
    );
    return Scaffold(
      appBar: AppBar(title: Text(tr('notif_settings'))),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                card([
                  SwitchListTile(
                    title: Text(tr('quiet_hours')),
                    subtitle: Text(tr('quiet_hours_hint')),
                    value: _quietOn,
                    onChanged: (v) async {
                      setState(() => _quietOn = v);
                      final p = await SharedPreferences.getInstance();
                      await p.setBool('quiet_on', v);
                    },
                  ),
                  if (_quietOn) ...[
                    ListTile(
                      title: Text(tr('quiet_from')),
                      trailing: Text(_fmt(_quietStart)),
                      onTap: () async {
                        final v = await _pick(_quietStart);
                        if (v == null) return;
                        setState(() => _quietStart = v);
                        final p = await SharedPreferences.getInstance();
                        await p.setInt('quiet_start_min', v);
                      },
                    ),
                    ListTile(
                      title: Text(tr('quiet_until')),
                      trailing: Text(_fmt(_quietEnd)),
                      onTap: () async {
                        final v = await _pick(_quietEnd);
                        if (v == null) return;
                        setState(() => _quietEnd = v);
                        final p = await SharedPreferences.getInstance();
                        await p.setInt('quiet_end_min', v);
                      },
                    ),
                  ],
                ]),
                card([
                  SwitchListTile(
                    title: Text(tr('daily_summary')),
                    subtitle: Text(tr('daily_summary_hint')),
                    value: _summaryOn,
                    onChanged: (v) async {
                      setState(() => _summaryOn = v);
                      await _saveSummary();
                    },
                  ),
                  if (_summaryOn) ...[
                    ListTile(
                      title: Text(tr('daily_summary_time')),
                      trailing: Text(_fmt(_summaryTime)),
                      onTap: () async {
                        final v = await _pick(_summaryTime);
                        if (v == null) return;
                        setState(() => _summaryTime = v);
                        await _saveSummary();
                      },
                    ),
                    ListTile(
                      leading: Icon(Icons.send_outlined, color: scheme.primary),
                      title: Text(tr('daily_summary_test')),
                      onTap: () async {
                        await NativeBridge.sendSummaryNow();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(tr('daily_summary_sent'))),
                        );
                      },
                    ),
                  ],
                ]),
              ],
            ),
    );
  }
}
