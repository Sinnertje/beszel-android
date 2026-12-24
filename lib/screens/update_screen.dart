import 'dart:convert';
import 'dart:io';

import 'package:beszel_pro/services/native_bridge.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Looks on GitHub for a newer build (release monitor-N), downloads it and
/// opens the Android installer.
class UpdateScreen extends StatefulWidget {
  const UpdateScreen({super.key});

  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<UpdateScreen> {
  static const _repo = 'Sinnertje/beszel-android';

  int _current = 0;
  int? _latest;
  String? _apkUrl;
  int _apkSize = 0;
  bool _checking = true;
  double? _progress;
  String? _file;
  String? _error;
  String? _info;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _error = null;
      _info = null;
    });
    try {
      // With one APK per CPU type Flutter adds 1000/2000/4000 to the build number.
      final code = await NativeBridge.getVersionCode();
      _current = code >= 1000 ? code % 1000 : code;
      final r = await http
          .get(
            Uri.parse('https://api.github.com/repos/$_repo/releases?per_page=20'),
            headers: {'Accept': 'application/vnd.github+json'},
          )
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
      final list = (jsonDecode(r.body) as List).cast<Map<String, dynamic>>();
      var best = -1;
      Map<String, dynamic>? bestRelease;
      for (final rel in list) {
        final tag = (rel['tag_name'] ?? '').toString();
        final m = RegExp(r'^monitor-(\d+)$').firstMatch(tag);
        if (m == null) continue;
        final n = int.parse(m.group(1)!);
        if (n > best) {
          best = n;
          bestRelease = rel;
        }
      }
      final release = bestRelease;
      if (release == null) {
        if (mounted) {
          setState(() {
            _latest = null;
            _info = tr('update_nothing');
            _checking = false;
          });
        }
        return;
      }
      final abi = await NativeBridge.getAbi();
      final assets = (release['assets'] as List).cast<Map<String, dynamic>>();
      Map<String, dynamic>? asset;
      for (final name in ['haven-monitor-$abi-release.apk', 'haven-monitor-release.apk']) {
        for (final a in assets) {
          if (a['name'] == name) {
            asset = a;
            break;
          }
        }
        if (asset != null) break;
      }
      if (!mounted) return;
      setState(() {
        _latest = best;
        _apkUrl = asset?['browser_download_url'] as String?;
        _apkSize = (asset?['size'] as num?)?.toInt() ?? 0;
        _checking = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _checking = false;
        });
      }
    }
  }

  Future<void> _download() async {
    final url = _apkUrl;
    if (url == null) return;
    setState(() {
      _progress = 0;
      _error = null;
      _info = null;
    });
    try {
      final dir = await getTemporaryDirectory();
      final folder = Directory('${dir.path}/updates');
      if (!folder.existsSync()) folder.createSync(recursive: true);
      final file = File('${folder.path}/haven-monitor.apk');
      final client = http.Client();
      try {
        final resp = await client.send(http.Request('GET', Uri.parse(url)));
        if (resp.statusCode != 200) throw 'HTTP ${resp.statusCode}';
        final total = resp.contentLength ?? _apkSize;
        var got = 0;
        final sink = file.openWrite();
        await for (final chunk in resp.stream) {
          sink.add(chunk);
          got += chunk.length;
          if (total > 0 && mounted) setState(() => _progress = got / total);
        }
        await sink.close();
      } finally {
        client.close();
      }
      _file = file.path;
      if (mounted) setState(() => _progress = null);
      await _install();
    } catch (e) {
      if (mounted) {
        setState(() {
          _progress = null;
          _error = '$e';
        });
      }
    }
  }

  Future<void> _install() async {
    final f = _file;
    if (f == null) return;
    final r = await NativeBridge.installApk(f);
    if (!mounted) return;
    setState(() {
      if (r == 'needs_permission') {
        _info = tr('update_need_permission');
      } else if (r == 'failed') {
        _info = tr('update_failed');
      } else {
        _info = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final latest = _latest;
    final newer = latest != null && latest > _current;

    Widget line(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: TextStyle(color: scheme.outline)),
              Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
            ],
          ),
        );

    return Scaffold(
      appBar: AppBar(title: Text(tr('update_title'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  line(tr('update_current'), '$_current'),
                  line(tr('update_latest'), latest == null ? '–' : '$latest'),
                  const SizedBox(height: 8),
                  if (_checking)
                    Text(tr('update_checking'))
                  else if (latest != null)
                    Text(
                      newer ? tr('update_available') : tr('update_uptodate'),
                      style: TextStyle(
                        color: newer ? Colors.amber : Colors.green,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  if (_info != null) ...[
                    const SizedBox(height: 8),
                    Text(_info!),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(_error!, style: const TextStyle(color: Colors.red)),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (_progress != null) ...[
            Text(tr('update_downloading')),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: _progress),
          ] else ...[
            if (newer && _apkUrl != null)
              FilledButton.icon(
                onPressed: _checking ? null : _download,
                icon: const Icon(Icons.download),
                label: Text(tr('update_download')),
              ),
            if (_file != null && _info != null && _info == tr('update_need_permission'))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton.icon(
                  onPressed: _install,
                  icon: const Icon(Icons.install_mobile),
                  label: Text(tr('update_install_again')),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                onPressed: _checking ? null : _check,
                icon: const Icon(Icons.refresh),
                label: Text(tr('update_check_again')),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            tr('update_hint'),
            style: TextStyle(fontSize: 12, color: scheme.outline),
          ),
        ],
      ),
    );
  }
}
