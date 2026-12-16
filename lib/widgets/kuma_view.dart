import 'package:beszel_pro/services/kuma_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Uptime Kuma monitors (green or red), from a status page.
class KumaView extends StatefulWidget {
  const KumaView({super.key});

  @override
  State<KumaView> createState() => _KumaViewState();
}

class _KumaViewState extends State<KumaView> {
  String _url = KumaService.defaultUrl;
  String _slug = '';
  List<KumaMonitor>? _monitors;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final url = await KumaService.url();
    final slug = await KumaService.slug();
    if (!mounted) return;
    setState(() {
      _url = url;
      _slug = slug;
      _error = null;
      _loading = slug.isNotEmpty;
    });
    if (slug.isEmpty) return;
    try {
      final list = await KumaService.fetch(url, slug);
      if (!mounted) return;
      setState(() => _monitors = list);
    } catch (_) {
      if (mounted) setState(() => _error = tr('kuma_unreachable'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit() async {
    final url = TextEditingController(text: _url);
    final slug = TextEditingController(text: _slug);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('kuma_settings')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('kuma_hint')),
            const SizedBox(height: 12),
            TextField(
              controller: url,
              autocorrect: false,
              decoration: InputDecoration(labelText: tr('backup_kuma_url')),
            ),
            TextField(
              controller: slug,
              autocorrect: false,
              decoration: InputDecoration(labelText: tr('backup_kuma_slug')),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('links_save')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await KumaService.save(url.text, slug.text);
    _monitors = null;
    await _load();
  }

  String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return tr('kuma_now');
    if (d.inHours < 1) return tr('kuma_min_ago', args: ['${d.inMinutes}']);
    if (d.inDays < 1) return tr('kuma_hours_ago', args: ['${d.inHours}']);
    return tr('backup_days_ago', args: ['${d.inDays}']);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final list = _monitors;
    final bad = list?.where((m) => m.isBad).length ?? 0;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        children: [
          if (_slug.isEmpty) ...[
            Text(tr('kuma_hint')),
            const SizedBox(height: 12),
            FilledButton(onPressed: _edit, child: Text(tr('kuma_setup'))),
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    list == null
                        ? ''
                        : (bad == 0
                              ? tr('kuma_all_ok', args: ['${list.length}', '${list.length}'])
                              : tr('kuma_some_bad', args: ['$bad'])),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: bad == 0 ? Colors.green : Colors.red,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  tooltip: tr('kuma_settings'),
                  onPressed: _edit,
                ),
              ],
            ),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: const TextStyle(color: Colors.orange)),
              ),
            if (list != null)
              Card(
                margin: const EdgeInsets.only(top: 8),
                elevation: 0,
                child: Column(
                  children: [
                    for (final m in list)
                      InkWell(
                        onTap: () => launchUrl(
                          Uri.parse(
                            '${_url.replaceAll(RegExp(r'/+$'), '')}/dashboard/${m.id}',
                          ),
                          mode: LaunchMode.externalApplication,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.circle,
                                size: 12,
                                color: m.status == 1
                                    ? Colors.green
                                    : (m.status == 3 || m.status == 2
                                          ? Colors.orange
                                          : (m.status == 0 ? Colors.red : Colors.grey)),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(m.name, overflow: TextOverflow.ellipsis),
                                    Text(
                                      [
                                        if (m.time != null) _ago(m.time!),
                                        if (m.ping != null) '${m.ping} ms',
                                      ].join(' · '),
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: scheme.outline,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (m.uptime24 != null)
                                Text(
                                  '${(m.uptime24! * 100).toStringAsFixed(m.uptime24! == 1 ? 0 : 1)}%',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: m.isBad ? Colors.red : Colors.green,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
