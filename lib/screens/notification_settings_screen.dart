import 'package:beszel_pro/screens/disk_alarm_screen.dart';
import 'package:beszel_pro/services/alert_prefs.dart';
import 'package:beszel_pro/services/native_bridge.dart';
import 'package:beszel_pro/services/notification_service.dart';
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
  bool _weeklyOn = false;
  int _summaryTime = 8 * 60;
  bool _loaded = false;
  bool _bgOn = true;
  bool _bgRunning = false;
  DateTime? _maintUntil;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final maint = await Maintenance.globalUntil();
    await OwnAlerts.load();
    if (!mounted) return;
    setState(() {
      _maintUntil = maint;
      _quietOn = p.getBool('quiet_on') ?? false;
      _quietStart = p.getInt('quiet_start_min') ?? 23 * 60;
      _quietEnd = p.getInt('quiet_end_min') ?? 7 * 60;
      _summaryOn = p.getBool('daily_summary_on') ?? false;
      _weeklyOn = p.getBool('weekly_summary_on') ?? false;
      _summaryTime = p.getInt('daily_summary_min') ?? 8 * 60;
      _bgOn = p.getBool('bg_check_on') ?? true;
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

  String _maintText() {
    final u = _maintUntil;
    if (u == null) return tr('maint_off');
    if (Maintenance.isForever(u)) return tr('maint_until_off');
    return tr('maint_until', args: [DateFormat('d MMM HH:mm').format(u)]);
  }

  Future<void> _setMaint(Duration? d, {bool untilOff = false}) async {
    await Maintenance.setGlobal(d, untilOff: untilOff);
    final u = await Maintenance.globalUntil();
    if (mounted) setState(() => _maintUntil = u);
  }

  Future<void> _saveSummary() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('daily_summary_on', _summaryOn);
    await p.setInt('daily_summary_min', _summaryTime);
    await NativeBridge.scheduleDailySummary();
    await NativeBridge.scheduleWeeklySummary();
  }

  Future<void> _saveWeekly() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('weekly_summary_on', _weeklyOn);
    await NativeBridge.scheduleWeeklySummary();
  }

  Future<void> _setBg(bool v) async {
    setState(() => _bgOn = v);
    final p = await SharedPreferences.getInstance();
    await p.setBool('bg_check_on', v);
    await NativeBridge.scheduleHealthCheck();
  }

  Future<void> _runBgNow() async {
    setState(() => _bgRunning = true);
    final text = await NativeBridge.runHealthCheckNow();
    if (!mounted) return;
    setState(() => _bgRunning = false);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(text.isEmpty ? '-' : text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Widget _ownSwitch(String kind, String title, String hint) => SwitchListTile(
    title: Text(title),
    subtitle: Text(hint),
    value: OwnAlerts.isOn(kind),
    onChanged: (v) async {
      await OwnAlerts.set(kind, v);
      if (mounted) setState(() {});
    },
  );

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
                  ListTile(
                    leading: Icon(
                      Icons.build_circle_outlined,
                      color: _maintUntil == null
                          ? scheme.primary
                          : Colors.orangeAccent,
                    ),
                    title: Text(tr('maint_title')),
                    subtitle: Text('${tr('maint_hint')}\n${_maintText()}'),
                    isThreeLine: true,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        ActionChip(
                          label: Text(tr('maint_1h')),
                          onPressed: () => _setMaint(const Duration(hours: 1)),
                        ),
                        ActionChip(
                          label: Text(tr('maint_4h')),
                          onPressed: () => _setMaint(const Duration(hours: 4)),
                        ),
                        ActionChip(
                          label: Text(tr('maint_24h')),
                          onPressed: () => _setMaint(const Duration(hours: 24)),
                        ),
                        ActionChip(
                          label: Text(tr('maint_forever')),
                          onPressed: () => _setMaint(null, untilOff: true),
                        ),
                        if (_maintUntil != null)
                          ActionChip(
                            label: Text(tr('maint_stop')),
                            onPressed: () => _setMaint(null),
                          ),
                      ],
                    ),
                  ),
                ]),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                  child: Text(
                    tr('own_alerts_hint'),
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
                card([
                  _ownSwitch('down', tr('own_down'), tr('own_down_hint')),
                  _ownSwitch('load', tr('own_load'), tr('own_load_hint')),
                  _ownSwitch('disk', tr('own_disk'), tr('own_disk_hint')),
                  _ownSwitch('hub', tr('own_hub'), tr('own_hub_hint')),
                  ListTile(
                    leading: Icon(Icons.storage_outlined, color: scheme.primary),
                    title: Text(tr('disk_alarm_title')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const DiskAlarmScreen(),
                      ),
                    ),
                  ),
                ]),
                card([
                  SwitchListTile(
                    title: Text(tr('bg_check_title')),
                    subtitle: Text(tr('bg_check_hint')),
                    value: _bgOn,
                    onChanged: _setBg,
                  ),
                  ListTile(
                    leading: _bgRunning
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          )
                        : Icon(Icons.play_arrow_outlined, color: scheme.primary),
                    title: Text(tr('bg_check_now')),
                    onTap: _bgRunning ? null : _runBgNow,
                  ),
                ]),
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
                card([
                  SwitchListTile(
                    title: Text(tr('weekly_summary')),
                    subtitle: Text(tr('weekly_summary_hint')),
                    value: _weeklyOn,
                    onChanged: (v) async {
                      setState(() => _weeklyOn = v);
                      await _saveWeekly();
                    },
                  ),
                  if (_weeklyOn)
                    ListTile(
                      leading: Icon(Icons.send_outlined, color: scheme.primary),
                      title: Text(tr('daily_summary_test')),
                      onTap: () async {
                        await NativeBridge.sendWeeklyNow();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(tr('daily_summary_sent'))),
                        );
                      },
                    ),
                ]),
              ],
            ),
    );
  }
}
