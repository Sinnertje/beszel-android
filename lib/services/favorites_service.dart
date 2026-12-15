import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Servers the user marked with a star. They are listed first.
class FavoritesService extends ChangeNotifier {
  static final FavoritesService _instance = FavoritesService._internal();

  factory FavoritesService() => _instance;

  FavoritesService._internal();

  // Stored as one comma separated string so the Android widgets can read it too.
  static const _key = 'favorite_ids_csv';

  final Set<String> _ids = {};
  bool _loaded = false;

  bool isFavorite(String id) => _ids.contains(id);

  Future<void> load() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key) ?? '';
    _ids
      ..clear()
      ..addAll(raw.split(',').where((e) => e.isNotEmpty));
    _loaded = true;
    notifyListeners();
  }

  Future<void> toggle(String id) async {
    if (!_ids.remove(id)) _ids.add(id);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, _ids.join(','));
  }
}
