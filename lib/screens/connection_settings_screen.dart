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
  String _check = '';
  bool _testing = false;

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
    final c = prefs.getString(PocketBaseService.lastCheckKey) ?? '';
    if (!mounted) return;
    setState(() {
      _check = c;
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

  Future<void> _test() async {
    setState(() => _testing = true);
    final url = _controller.text.trim().replaceAll(RegExp(r'/+$'), '');
    final r = await PocketBaseService().probeHome(url);
    await PocketBaseService().rememberHome(r == 'ok');
    if (mounted) {
      setState(() {
        _check = r;
        _testing = false;
      });
    }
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
          const SizedBox(height: 16),
          FilledButton.tonal(
            onPressed: _testing ? null : _test,
            child: Text(_testing ? '...' : tr('conn_test')),
          ),
          if (_check.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              '${tr('conn_last_check')}: $_check',
              style: TextStyle(
                color: _check == 'ok' ? Colors.greenAccent : Colors.orangeAccent,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
