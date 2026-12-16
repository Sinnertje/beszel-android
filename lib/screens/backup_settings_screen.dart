import 'package:beszel_pro/services/native_bridge.dart';
import 'package:beszel_pro/widgets/backup_status_view.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Settings of the daily backup check (Proxmox Backup Server, read-only token).
class BackupSettingsScreen extends StatefulWidget {
  const BackupSettingsScreen({super.key});

  @override
  State<BackupSettingsScreen> createState() => _BackupSettingsScreenState();
}

class _BackupSettingsScreenState extends State<BackupSettingsScreen> {
  final _url = TextEditingController();
  final _tokenId = TextEditingController();
  final _secret = TextEditingController();
  final _store = TextEditingController();
  final _hours = TextEditingController(text: '26');
  final _kumaUrl = TextEditingController();
  final _kumaSlug = TextEditingController();
  bool _on = false;
  bool _loaded = false;
  bool _checking = false;
  String _status = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _url.dispose();
    _tokenId.dispose();
    _secret.dispose();
    _store.dispose();
    _hours.dispose();
    _kumaUrl.dispose();
    _kumaSlug.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final c = await NativeBridge.getBackupConfig();
    final s = await NativeBridge.getBackupStatus();
    if (!mounted) return;
    setState(() {
      _on = c['on'] == true;
      final url = (c['url'] as String?) ?? '';
      _url.text = url.isEmpty ? 'https://192.168.178.63:8007' : url;
      _tokenId.text = (c['tokenId'] as String?) ?? '';
      _secret.text = (c['secret'] as String?) ?? '';
      _store.text = (c['store'] as String?) ?? '';
      _hours.text = '${(c['maxHours'] as num?)?.toInt() ?? 26}';
      final ku = (c['kumaUrl'] as String?) ?? '';
      _kumaUrl.text = ku.isEmpty ? 'http://192.168.178.62:3001' : ku;
      _kumaSlug.text = (c['kumaSlug'] as String?) ?? '';
      _status = s;
      _loaded = true;
    });
  }

  Future<void> _save() async {
    await NativeBridge.saveBackupConfig({
      'on': _on,
      'url': _url.text,
      'tokenId': _tokenId.text,
      'secret': _secret.text,
      'store': _store.text,
      'maxHours': int.tryParse(_hours.text.trim()) ?? 26,
      'kumaUrl': _kumaUrl.text,
      'kumaSlug': _kumaSlug.text,
    });
  }

  Future<void> _checkNow() async {
    setState(() => _checking = true);
    await _save();
    final r = await NativeBridge.checkBackupNow();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _status = r;
    });
  }

  Widget _field(String label, TextEditingController c,
      {bool secret = false, TextInputType? type}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: c,
        obscureText: secret,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: type,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        onEditingComplete: _save,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('backup_title'))),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(tr('backup_hint')),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('backup_on')),
                  value: _on,
                  onChanged: (v) async {
                    setState(() => _on = v);
                    await _save();
                  },
                ),
                _field(tr('backup_url'), _url, type: TextInputType.url),
                _field(tr('backup_token_id'), _tokenId),
                _field(tr('backup_secret'), _secret, secret: true),
                _field(tr('backup_store'), _store),
                _field(tr('backup_hours'), _hours, type: TextInputType.number),
                const Divider(height: 24),
                Text(tr('backup_kuma_hint')),
                const SizedBox(height: 12),
                _field(tr('backup_kuma_url'), _kumaUrl, type: TextInputType.url),
                _field(tr('backup_kuma_slug'), _kumaSlug),
                FilledButton.icon(
                  onPressed: _checking ? null : _checkNow,
                  icon: _checking
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh),
                  label: Text(tr('backup_check_now')),
                ),
                const SizedBox(height: 16),
                BackupStatusView(json: _status),
              ],
            ),
    );
  }
}
