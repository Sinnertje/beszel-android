import 'package:beszel_pro/services/pocketbase_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lets the user set the address the app tries first when at home.
class ConnectionSettingsScreen extends StatefulWidget {
  const ConnectionSettingsScreen({super.key});

  @override
  State<ConnectionSettingsScreen> createState() =>
      _ConnectionSettingsScreenState();
}

class _ConnectionSettingsScreenState extends State<ConnectionSettingsScreen> {
  final _controller = TextEditingController();
  bool _on = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final v =
        prefs.getString(PocketBaseService.homeUrlKey) ??
        PocketBaseService.defaultHomeUrl;
    if (!mounted) return;
    setState(() {
      _on = v.isNotEmpty;
      _controller.text = v.isNotEmpty ? v : PocketBaseService.defaultHomeUrl;
    });
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      PocketBaseService.homeUrlKey,
      _on ? _controller.text.trim() : '',
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(tr('conn_saved'))));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('connection'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            title: Text(tr('conn_switch')),
            value: _on,
            onChanged: (v) {
              setState(() => _on = v);
              _save();
            },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _controller,
            enabled: _on,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: tr('conn_url'),
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => _save(),
            onEditingComplete: _save,
          ),
          const SizedBox(height: 12),
          Text(
            tr('conn_hint'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
