import 'package:beszel_pro/screens/logo_search_sheet.dart';
import 'package:beszel_pro/services/link_icons.dart';
import 'package:beszel_pro/services/links_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

const Map<String, IconData> _linkIcons = {
  'link': Icons.link,
  'home': Icons.home_outlined,
  'server': Icons.dns_outlined,
  'monitor': Icons.monitor_heart_outlined,
  'radar': Icons.radar,
  'dashboard': Icons.dashboard_customize_outlined,
  'backup': Icons.backup_outlined,
  'shield': Icons.shield_outlined,
  'fingerprint': Icons.fingerprint,
  'cloud': Icons.cloud_outlined,
  'folder': Icons.folder_open,
  'photo': Icons.photo_library_outlined,
  'recipe': Icons.restaurant_menu,
  'notes': Icons.edit_note,
  'movie': Icons.movie_outlined,
  'play': Icons.play_circle_outline,
  'subtitles': Icons.subtitles_outlined,
  'radio': Icons.radio,
};

/// Shortcuts to the user's own pages (Cosmos, Proxmox, Photos, ...), in groups.
class LinksTab extends StatefulWidget {
  const LinksTab({super.key});

  /// Edit mode is switched by the pencil button in the app bar.
  static final ValueNotifier<bool> editMode = ValueNotifier<bool>(false);

  @override
  State<LinksTab> createState() => _LinksTabState();
}

class _LinksTabState extends State<LinksTab> {
  final _service = LinksService();

  @override
  void initState() {
    super.initState();
    _service.load();
    LinkIcons.init().then((_) {
      if (mounted) setState(() {});
    });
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

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Widget _logo(LinkItem item, ColorScheme scheme, {double size = 36}) {
    final custom = LinkIcons.fileFor(item.logo);
    if (custom != null) {
      return Image.file(
        custom,
        width: size,
        height: size,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => Icon(
          _linkIcons[item.icon] ?? Icons.link,
          size: size * 0.8,
          color: scheme.primary,
        ),
      );
    }
    if (item.logo != null && !LinkIcons.isCustom(item.logo)) {
      return Image.asset(
        'assets/link_icons/${item.logo}.png',
        width: size,
        height: size,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => Icon(
          _linkIcons[item.icon] ?? Icons.link,
          size: size * 0.8,
          color: scheme.primary,
        ),
      );
    }
    return SizedBox(
      width: size,
      height: size,
      child: Icon(
        _linkIcons[item.icon] ?? Icons.link,
        size: size * 0.8,
        color: scheme.primary,
      ),
    );
  }

  // ------------------------------------------------------------- dialogs

  Future<void> _editLink({LinkItem? existing, String? group}) async {
    if (_service.groups.isEmpty) await _service.addGroup('Other');
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final urlCtrl = TextEditingController(text: existing?.url ?? '');
    var icon = existing?.icon ?? 'link';
    var logo = existing?.logo;
    final originalLogo =
        LinkIcons.isCustom(existing?.logo) ? null : existing?.logo;
    final created = <String>[];
    final groups = _service.groups;
    var selectedGroup = existing?.group ??
        group ??
        (groups.isNotEmpty ? groups.first : 'Other');
    if (!groups.contains(selectedGroup)) selectedGroup = groups.first;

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
                DropdownButtonFormField<String>(
                  initialValue: selectedGroup,
                  decoration: InputDecoration(labelText: tr('links_group')),
                  items: [
                    for (final g in groups)
                      DropdownMenuItem(value: g, child: Text(g)),
                  ],
                  onChanged: (v) {
                    if (v != null) setLocal(() => selectedGroup = v);
                  },
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (originalLogo != null)
                      ChoiceChip(
                        label: Image.asset(
                          'assets/link_icons/$originalLogo.png',
                          width: 22,
                          height: 22,
                        ),
                        showCheckmark: false,
                        selected: logo != null,
                        onSelected: (_) => setLocal(() => logo = originalLogo),
                      ),
                    if (LinkIcons.isCustom(logo))
                      ChoiceChip(
                        label: Image.file(
                          LinkIcons.fileFor(logo)!,
                          width: 22,
                          height: 22,
                          errorBuilder: (_, __, ___) =>
                              const Icon(Icons.image_outlined, size: 20),
                        ),
                        showCheckmark: false,
                        selected: true,
                        onSelected: (_) {},
                      ),
                    for (final e in _linkIcons.entries)
                      ChoiceChip(
                        label: Icon(e.value, size: 20),
                        showCheckmark: false,
                        selected: logo == null && icon == e.key,
                        onSelected: (_) => setLocal(() {
                          icon = e.key;
                          logo = null;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    onPressed: () async {
                      final key = await _pickFromPhone();
                      if (key == null) return;
                      created.add(key);
                      setLocal(() => logo = key);
                    },
                    icon: const Icon(Icons.image_outlined, size: 18),
                    label: Text(tr('links_pick_image')),
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    onPressed: () async {
                      final key = await showLogoSearch(ctx);
                      if (key == null) return;
                      created.add(key);
                      setLocal(() => logo = key);
                    },
                    icon: const Icon(Icons.search, size: 18),
                    label: Text(tr('links_search_logo')),
                  ),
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
    final willSave = saved == true && name.isNotEmpty && url.isNotEmpty;
    // Remove logos that were picked during this dialog but are not used.
    for (final key in created) {
      if (!willSave || key != logo) await LinkIcons.delete(key);
    }
    if (!willSave) return;
    await _service.upsert(
      LinkItem(
        id: existing?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        name: name,
        url: url,
        icon: icon,
        logo: logo,
        group: selectedGroup,
        starred: existing?.starred ?? false,
      ),
    );
  }

  /// Lets the user pick a picture from the phone and keeps a small copy.
  Future<String?> _pickFromPhone() async {
    try {
      final x = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 256,
        maxHeight: 256,
      );
      if (x == null) return null;
      return await LinkIcons.saveBytes(await x.readAsBytes());
    } catch (_) {
      _snack(tr('links_pick_failed'));
      return null;
    }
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

  /// Asks for a group name. Returns null when cancelled.
  Future<String?> _askGroupName({String initial = ''}) async {
    final ctrl = TextEditingController(text: initial);
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(initial.isEmpty ? tr('links_group_add') : tr('links_group_rename')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(labelText: tr('links_group')),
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
    final text = ctrl.text.trim();
    if (result != true || text.isEmpty) return null;
    return text;
  }

  Future<void> _addGroup() async {
    final name = await _askGroupName();
    if (name == null) return;
    if (!await _service.addGroup(name)) _snack(tr('links_group_exists'));
  }

  Future<void> _renameGroup(String group) async {
    final name = await _askGroupName(initial: group);
    if (name == null || name == group) return;
    if (!await _service.renameGroup(group, name)) {
      _snack(tr('links_group_exists'));
    }
  }

  Future<void> _removeGroup(String group) async {
    if (!await _service.removeGroup(group)) _snack(tr('links_group_not_empty'));
  }

  // ------------------------------------------------------------------ ui

  Widget _tile(LinkItem item, ColorScheme scheme) {
    return Material(
      color: scheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _open(item),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              _logo(item, scheme),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  item.name,
                  maxLines: 2,
                  softWrap: true,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (item.starred)
                const Icon(Icons.star, size: 14, color: Colors.amber),
            ],
          ),
        ),
      ),
    );
  }

  Widget _groupHeader(String group, ColorScheme scheme, {bool edit = false}) {
    final label = Text(
      group.toUpperCase(),
      style: TextStyle(
        fontSize: 12,
        letterSpacing: 1.1,
        fontWeight: FontWeight.w600,
        color: scheme.outline,
      ),
    );
    if (!edit) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
        child: label,
      );
    }
    Widget small(IconData icon, String tip, VoidCallback onTap) => IconButton(
      visualDensity: VisualDensity.compact,
      tooltip: tip,
      icon: Icon(icon, size: 20, color: scheme.outline),
      onPressed: onTap,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 0, 4),
      child: Row(
        children: [
          Expanded(child: label),
          small(Icons.arrow_upward, tr('links_move_up'), () => _service.moveGroup(group, -1)),
          small(Icons.arrow_downward, tr('links_move_down'), () => _service.moveGroup(group, 1)),
          small(Icons.edit_outlined, tr('links_group_rename'), () => _renameGroup(group)),
          small(Icons.delete_outline, tr('links_delete'), () => _removeGroup(group)),
        ],
      ),
    );
  }

  List<Widget> _viewGroups(ColorScheme scheme) {
    final out = <Widget>[];
    for (final g in _service.groups) {
      final items = _service.itemsIn(g);
      if (items.isEmpty) continue;
      out.add(_groupHeader(g, scheme));
      out.add(
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 2.5,
          children: [for (final i in items) _tile(i, scheme)],
        ),
      );
    }
    return out;
  }

  List<Widget> _editGroups(ColorScheme scheme) {
    final out = <Widget>[];
    for (final g in _service.groups) {
      final items = _service.itemsIn(g);
      out.add(_groupHeader(g, scheme, edit: true));
      if (items.isNotEmpty) {
        out.add(
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: items.length,
            onReorder: (o, n) => _service.reorderInGroup(g, o, n),
            itemBuilder: (context, index) {
              final item = items[index];
              return Card(
                key: ValueKey(item.id),
                margin: const EdgeInsets.only(bottom: 8),
                elevation: 0,
                child: ListTile(
                  leading: _logo(item, scheme, size: 32),
                  title: Text(item.name),
                  subtitle: Text(
                    item.url,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: scheme.outline, fontSize: 12),
                  ),
                  onTap: () => _editLink(existing: item),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: tr('links_star'),
                        icon: Icon(
                          item.starred ? Icons.star : Icons.star_border,
                          color: item.starred ? Colors.amber : scheme.outline,
                        ),
                        onPressed: () => _service.toggleStar(item.id),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: tr('links_delete'),
                        icon: Icon(Icons.delete_outline, color: scheme.outline),
                        onPressed: () => _confirmDelete(item),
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
          ),
        );
      }
      out.add(
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _editLink(group: g),
            icon: const Icon(Icons.add, size: 18),
            label: Text(tr('links_add')),
          ),
        ),
      );
    }
    out.add(const SizedBox(height: 8));
    out.add(
      OutlinedButton.icon(
        onPressed: _addGroup,
        icon: const Icon(Icons.create_new_folder_outlined),
        label: Text(tr('links_group_add')),
      ),
    );
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([_service, LinksTab.editMode]),
      builder: (context, _) {
        final edit = LinksTab.editMode.value;
        final children = edit ? _editGroups(scheme) : _viewGroups(scheme);
        if (!edit && children.isEmpty) {
          return Center(
            child: Text(
              tr('links_empty'),
              style: TextStyle(color: scheme.outline),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: children,
        );
      },
    );
  }
}
