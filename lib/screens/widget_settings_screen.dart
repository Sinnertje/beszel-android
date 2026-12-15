import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lets the user choose how often the home-screen widgets refresh.
/// The Android widgets read the same value from SharedPreferences.
class WidgetSettingsScreen extends StatefulWidget {
  const WidgetSettingsScreen({super.key});

  @override
  State<WidgetSettingsScreen> createState() => _WidgetSettingsScreenState();
}

class _WidgetSettingsScreenState extends State<WidgetSettingsScreen> {
  static const _key = 'widget_interval_min';
  static const _options = [5, 15, 30, 60];
  int _selected = 5;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final v = prefs.getInt(_key) ?? 5;
    if (mounted) setState(() => _selected = _options.contains(v) ? v : 5);
  }

  Future<void> _save(int minutes) async {
    setState(() => _selected = minutes);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_key, minutes);
  }

  String _label(int m) => m == 60 ? tr('widget_every_hour') : tr('widget_every_min', args: ['$m']);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('widgets'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(tr('widget_interval'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(tr('widget_interval_hint'), style: TextStyle(color: Theme.of(context).colorScheme.outline)),
          const SizedBox(height: 12),
          for (final m in _options)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              elevation: 0,
              child: ListTile(
                title: Text(_label(m)),
                trailing: Icon(
                  _selected == m ? Icons.radio_button_checked : Icons.radio_button_off,
                  color: _selected == m ? Theme.of(context).colorScheme.primary : null,
                ),
                onTap: () => _save(m),
              ),
            ),
        ],
      ),
    );
  }
}
