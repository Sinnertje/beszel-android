import 'package:beszel_pro/services/links_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

const Map<String, IconData> _linkIcons = {
  'link': Icons.link,
  'home': Icons.home_outlined,
  'server': Icons.dns_outlined,
  'monitor': Icons.monitor_heart_outlined,
  'backup': Icons.backup_outlined,
  'shield': Icons.shield_outlined,
  'cloud': Icons.cloud_outlined,
  'photo': Icons.photo_library_outlined,
  'recipe': Icons.restaurant_menu,
  'notes': Icons.sticky_note_2_outlined,
  'movie': Icons.movie_outlined,
  'radio': Icons.radio,
};

/// Shortcuts to the user's own pages (Cosmos, Proxmox, Photos, ...).
class LinksTab extends StatefulWidget {
  const LinksTab({super.key});

  @override
  State<LinksTab> createState() => _LinksTabState();
}

class _LinksTabState extends State<LinksTab> {
  final _service = LinksService();

  @override
  void initState() {
    super.initState();
    _service.load();
  }

  String _normalize(String url) {
    final u = url.trim();
    if (u.isEmpty) return u;
    return u.contains('://') ? u : 'https://$u';
  }

  Future<void> _open(LinkItem item) async {
    final uri = Uri.tryParse(_normalize(item.url));
    var ok = false;
    if (uri != null) {
      try {
        ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
    if (!ok && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(tr('links_open_failed'))));
    }
  }

  Future<void> _edit([LinkItem? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final urlCtrl = TextEditingController(text: existing?.url ?? '');
    var icon = existing?.icon ?? 'link';
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? tr('links_add') : tr('links_edit')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(labelText: tr('links_name')),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: urlCtrl,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(labelText: tr('links_url')),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final e in _linkIcons.entries)
                      ChoiceChip(
                        label: Icon(e.value, size: 20),
                        showCheckmark: false,
                        selected: icon == e.key,
                        onSelected: (_) => setLocal(() => icon = e.key),
                      ),
                  ],
                ),
              ],
            ),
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
      ),
    );
    final name = nameCtrl.text.trim();
    final url = urlCtrl.text.trim();
    if (saved != true || name.isEmpty || url.isEmpty) return;
    await _service.upsert(
      LinkItem(
        id: existing?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        name: name,
        url: url,
        icon: icon,
      ),
    );
  }

  Future<void> _confirmDelete(LinkItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(item.name),
        content: Text(tr('links_delete_confirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('links_delete')),
          ),
        ],
      ),
    );
    if (ok == true) await _service.remove(item.id);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton(
        onPressed: () => _edit(),
        tooltip: tr('links_add'),
        child: const Icon(Icons.add),
      ),
      body: ListenableBuilder(
        listenable: _service,
        builder: (context, _) {
          final items = _service.items;
          if (items.isEmpty) {
            return Center(
              child: Text(
                tr('links_empty'),
                style: TextStyle(color: scheme.outline),
              ),
            );
          }
          return ReorderableListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
            itemCount: items.length,
            onReorder: _service.reorder,
            buildDefaultDragHandles: false,
            itemBuilder: (context, index) {
              final item = items[index];
              return Card(
                key: ValueKey(item.id),
                margin: const EdgeInsets.only(bottom: 10),
                elevation: 0,
                child: ListTile(
                  leading: Icon(
                    _linkIcons[item.icon] ?? Icons.link,
                    color: scheme.primary,
                  ),
                  title: Text(item.name),
                  subtitle: Text(
                    item.url,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: scheme.outline, fontSize: 12),
                  ),
                  onTap: () => _open(item),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PopupMenuButton<String>(
                        onSelected: (v) {
                          if (v == 'edit') _edit(item);
                          if (v == 'delete') _confirmDelete(item);
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'edit',
                            child: Text(tr('links_edit')),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text(tr('links_delete')),
                          ),
                        ],
                      ),
                      ReorderableDragStartListener(
                        index: index,
                        child: Icon(Icons.drag_handle, color: scheme.outline),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
