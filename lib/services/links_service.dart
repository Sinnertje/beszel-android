import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LinkItem {
  final String id;
  final String name;
  final String url;
  final String icon;

  const LinkItem({
    required this.id,
    required this.name,
    required this.url,
    required this.icon,
  });

  LinkItem copyWith({String? name, String? url, String? icon}) => LinkItem(
    id: id,
    name: name ?? this.name,
    url: url ?? this.url,
    icon: icon ?? this.icon,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'icon': icon,
  };

  factory LinkItem.fromJson(Map<String, dynamic> j) => LinkItem(
    id: (j['id'] ?? '').toString(),
    name: (j['name'] ?? '').toString(),
    url: (j['url'] ?? '').toString(),
    icon: (j['icon'] ?? 'link').toString(),
  );
}

/// Shortcuts to the user's own web pages. Stored on the phone only.
class LinksService extends ChangeNotifier {
  static final LinksService _instance = LinksService._internal();

  factory LinksService() => _instance;

  LinksService._internal();

  static const _key = 'links_v1';

  List<LinkItem> _items = [];
  bool _loaded = false;

  List<LinkItem> get items => List.unmodifiable(_items);

  static const _defaults = <(String, String, String)>[
    ('Monitor', 'https://monitor.ourhaven.nl', 'monitor'),
    ('Uptime Kuma', 'http://192.168.178.62:3001', 'monitor'),
    ('Cosmos', 'https://192.168.178.61', 'home'),
    ('Proxmox', 'https://proxmox.ourhaven.nl', 'server'),
    ('Reserve server', 'https://pve2.ourhaven.nl', 'server'),
    ('Backup server', 'https://backup.ourhaven.nl', 'backup'),
    ('Pocket ID', 'https://id.ourhaven.nl', 'shield'),
    ('Files', 'https://files.ourhaven.nl', 'cloud'),
    ('Photos', 'https://fotos.ourhaven.nl', 'photo'),
    ('Recipes', 'https://recepten.ourhaven.nl', 'recipe'),
    ('Notes', 'https://notes.ourhaven.nl', 'notes'),
    ('AIOStreams', 'https://aiostreams.ourhaven.nl', 'movie'),
    ('SubSense', 'https://subsense.ourhaven.nl', 'movie'),
    ('Radio', 'https://radio.ourhaven.nl', 'radio'),
  ];

  Future<void> load() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) {
      var n = 0;
      _items = [
        for (final d in _defaults)
          LinkItem(
            id: 'd${n++}',
            name: d.$1,
            url: d.$2,
            icon: d.$3,
          ),
      ];
      await _save();
    } else {
      try {
        final list = jsonDecode(raw) as List;
        _items = [
          for (final e in list)
            LinkItem.fromJson(Map<String, dynamic>.from(e as Map)),
        ];
      } catch (_) {
        _items = [];
      }
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode([for (final i in _items) i.toJson()]),
    );
  }

  Future<void> upsert(LinkItem item) async {
    final i = _items.indexWhere((e) => e.id == item.id);
    if (i >= 0) {
      _items[i] = item;
    } else {
      _items.add(item);
    }
    notifyListeners();
    await _save();
  }

  Future<void> remove(String id) async {
    _items.removeWhere((e) => e.id == id);
    notifyListeners();
    await _save();
  }

  Future<void> reorder(int oldIndex, int newIndex) async {
    if (newIndex > oldIndex) newIndex -= 1;
    final item = _items.removeAt(oldIndex);
    _items.insert(newIndex, item);
    notifyListeners();
    await _save();
  }
}
