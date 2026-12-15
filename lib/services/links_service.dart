import 'dart:convert';

import 'package:beszel_pro/services/link_icons.dart';
import 'package:beszel_pro/services/native_bridge.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LinkItem {
  final String id;
  final String name;
  final String url;

  /// Key of a fallback Material icon (see links_tab.dart).
  final String icon;

  /// Name of a bundled logo in assets/link_icons (without .png), or null.
  final String? logo;
  final String group;

  /// Shown on the "starred links" widget.
  final bool starred;

  const LinkItem({
    required this.id,
    required this.name,
    required this.url,
    required this.icon,
    required this.group,
    this.logo,
    this.starred = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'icon': icon,
    'logo': logo,
    'group': group,
    'starred': starred,
  };

  factory LinkItem.fromJson(Map<String, dynamic> j) => LinkItem(
    id: (j['id'] ?? '').toString(),
    name: (j['name'] ?? '').toString(),
    url: (j['url'] ?? '').toString(),
    icon: (j['icon'] ?? 'link').toString(),
    logo: j['logo'] == null ? null : j['logo'].toString(),
    group: (j['group'] ?? 'Other').toString(),
    starred: j['starred'] == true,
  );
}

class _Default {
  final String name;
  final String url;
  final String icon;
  final String? logo;
  final String group;

  const _Default(this.name, this.url, this.icon, this.logo, this.group);
}

/// Shortcuts to the user's own web pages, in groups. Stored on the phone only.
class LinksService extends ChangeNotifier {
  static final LinksService _instance = LinksService._internal();

  factory LinksService() => _instance;

  LinksService._internal();

  static const _key = 'links_v2';
  static const _oldKey = 'links_v1';
  static const _fallbackGroup = 'Other';

  static const _defaultGroups = [
    'Management',
    'Files & notes',
    'Streaming & radio',
    'Security',
  ];

  static const _defaults = <_Default>[
    _Default('Monitor', 'https://monitor.ourhaven.nl', 'monitor', 'beszel', 'Management'),
    _Default('Uptime Kuma', 'http://192.168.178.62:3001', 'radar', 'uptime-kuma', 'Management'),
    _Default('Cosmos', 'https://192.168.178.61', 'dashboard', 'cosmos', 'Management'),
    _Default('Proxmox', 'https://proxmox.ourhaven.nl', 'server', 'proxmox', 'Management'),
    _Default('Reserve server', 'https://pve2.ourhaven.nl', 'server', 'proxmox', 'Management'),
    _Default('Backup server', 'https://backup.ourhaven.nl', 'backup', 'proxmox-backup', 'Management'),
    _Default('Files', 'https://files.ourhaven.nl', 'folder', 'opencloud', 'Files & notes'),
    _Default('Photos', 'https://fotos.ourhaven.nl', 'photo', 'immich', 'Files & notes'),
    _Default('Notes', 'https://notes.ourhaven.nl', 'notes', 'trilium', 'Files & notes'),
    _Default('Recipes', 'https://recepten.ourhaven.nl', 'recipe', 'tandoor', 'Files & notes'),
    _Default('AIOStreams', 'https://aiostreams.ourhaven.nl', 'play', 'stremio', 'Streaming & radio'),
    _Default('SubSense', 'https://subsense.ourhaven.nl', 'subtitles', null, 'Streaming & radio'),
    _Default('Radio', 'https://radio.ourhaven.nl', 'radio', null, 'Streaming & radio'),
    _Default('Pocket ID', 'https://id.ourhaven.nl', 'fingerprint', 'pocket-id', 'Security'),
  ];

  List<String> _groups = [];
  List<LinkItem> _items = [];
  bool _loaded = false;

  List<String> get groups => List.unmodifiable(_groups);
  List<LinkItem> get items => List.unmodifiable(_items);

  List<LinkItem> itemsIn(String group) =>
      _items.where((i) => i.group == group).toList();

  Future<void> load() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw != null) {
      try {
        final map = jsonDecode(raw) as Map;
        _groups = [for (final g in (map['groups'] as List)) g.toString()];
        _items = [
          for (final e in (map['items'] as List))
            LinkItem.fromJson(Map<String, dynamic>.from(e as Map)),
        ];
      } catch (_) {
        _seed();
      }
    } else {
      final old = prefs.getString(_oldKey);
      if (old != null) {
        _migrate(old);
      } else {
        _seed();
      }
      await _save();
    }
    _loaded = true;
    notifyListeners();
  }

  void _seed() {
    _groups = [..._defaultGroups];
    var n = 0;
    _items = [
      for (final d in _defaults)
        LinkItem(
          id: 'd${n++}',
          name: d.name,
          url: d.url,
          icon: d.icon,
          logo: d.logo,
          group: d.group,
        ),
    ];
  }

  /// Takes the links of the first version (no groups) over: known links get
  /// their group and logo, the user's own links go to "Other".
  void _migrate(String old) {
    _groups = [..._defaultGroups];
    final items = <LinkItem>[];
    try {
      final list = jsonDecode(old) as List;
      for (final e in list) {
        final j = Map<String, dynamic>.from(e as Map);
        final name = (j['name'] ?? '').toString();
        final url = (j['url'] ?? '').toString();
        final match = _defaults.where((d) => d.name == name).toList();
        if (match.isNotEmpty) {
          final d = match.first;
          items.add(
            LinkItem(
              id: (j['id'] ?? '').toString(),
              name: name,
              url: url,
              icon: d.icon,
              logo: d.logo,
              group: d.group,
            ),
          );
        } else {
          items.add(
            LinkItem(
              id: (j['id'] ?? '').toString(),
              name: name,
              url: url,
              icon: (j['icon'] ?? 'link').toString(),
              group: _fallbackGroup,
            ),
          );
        }
      }
    } catch (_) {
      _seed();
      return;
    }
    // Keep the order of the groups, links of one group together.
    final ordered = <LinkItem>[];
    final groups = [..._defaultGroups];
    if (items.any((i) => i.group == _fallbackGroup)) groups.add(_fallbackGroup);
    for (final g in groups) {
      ordered.addAll(items.where((i) => i.group == g));
    }
    _groups = groups;
    _items = ordered;
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode({
        'groups': _groups,
        'items': [for (final i in _items) i.toJson()],
      }),
    );
  }

  Future<void> _changed() async {
    notifyListeners();
    await _save();
    // Home-screen widgets with links redraw themselves.
    await NativeBridge.updateLinkWidgets();
  }

  Future<void> toggleStar(String id) async {
    final i = _items.indexWhere((e) => e.id == id);
    if (i < 0) return;
    final it = _items[i];
    _items[i] = LinkItem(
      id: it.id,
      name: it.name,
      url: it.url,
      icon: it.icon,
      logo: it.logo,
      group: it.group,
      starred: !it.starred,
    );
    await _changed();
  }

  Future<void> upsert(LinkItem item) async {
    if (!_groups.contains(item.group)) _groups.add(item.group);
    final i = _items.indexWhere((e) => e.id == item.id);
    if (i >= 0) {
      final oldLogo = _items[i].logo;
      if (LinkIcons.isCustom(oldLogo) && oldLogo != item.logo) {
        await LinkIcons.delete(oldLogo);
      }
      _items[i] = item;
    } else {
      _items.add(item);
    }
    await _changed();
  }

  Future<void> remove(String id) async {
    for (final it in _items.where((e) => e.id == id)) {
      if (LinkIcons.isCustom(it.logo)) await LinkIcons.delete(it.logo);
    }
    _items.removeWhere((e) => e.id == id);
    await _changed();
  }

  /// Moves a link inside its group ([oldIndex]/[newIndex] count within the group).
  Future<void> reorderInGroup(String group, int oldIndex, int newIndex) async {
    if (newIndex > oldIndex) newIndex -= 1;
    final inGroup = itemsIn(group);
    if (oldIndex < 0 || oldIndex >= inGroup.length) return;
    final moved = inGroup.removeAt(oldIndex);
    inGroup.insert(newIndex.clamp(0, inGroup.length), moved);
    // Put the group's links back in the order of the whole list.
    final result = <LinkItem>[];
    for (final g in _groups) {
      result.addAll(g == group ? inGroup : itemsIn(g));
    }
    _items = result;
    await _changed();
  }

  /// Adds a group. Returns false when the name is empty or already used.
  Future<bool> addGroup(String name) async {
    final n = name.trim();
    if (n.isEmpty || _groups.contains(n)) return false;
    _groups.add(n);
    await _changed();
    return true;
  }

  Future<bool> renameGroup(String oldName, String newName) async {
    final n = newName.trim();
    if (n.isEmpty || (n != oldName && _groups.contains(n))) return false;
    final i = _groups.indexOf(oldName);
    if (i < 0) return false;
    _groups[i] = n;
    _items = [
      for (final it in _items)
        it.group == oldName
            ? LinkItem(
                id: it.id,
                name: it.name,
                url: it.url,
                icon: it.icon,
                logo: it.logo,
                group: n,
                starred: it.starred,
              )
            : it,
    ];
    await _changed();
    return true;
  }

  /// Only empty groups can be removed. Returns false otherwise.
  Future<bool> removeGroup(String name) async {
    if (itemsIn(name).isNotEmpty) return false;
    _groups.remove(name);
    await _changed();
    return true;
  }

  Future<void> moveGroup(String name, int delta) async {
    final i = _groups.indexOf(name);
    final j = i + delta;
    if (i < 0 || j < 0 || j >= _groups.length) return;
    final g = _groups.removeAt(i);
    _groups.insert(j, g);
    // Keep the list of links in the same order as the groups.
    final result = <LinkItem>[];
    for (final gr in _groups) {
      result.addAll(itemsIn(gr));
    }
    _items = result;
    await _changed();
  }
}
