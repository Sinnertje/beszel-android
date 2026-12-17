import 'package:shared_preferences/shared_preferences.dart';

/// Order and visibility of the tabs at the top of the Infra page.
/// Tab ids: 0 overview, 1 analytics, 2 disk forecast, 3 backups,
/// 4 certificates, 5 updates, 6 monitors, 7 snapshots.
class InfraTabsPrefs {
  static const allIds = [0, 1, 2, 3, 4, 5, 6, 7];
  static const _orderKey = 'infra_tab_order';
  static const _hiddenKey = 'infra_tab_hidden';

  static List<int> _parse(String? csv) {
    if (csv == null || csv.isEmpty) return [];
    return csv
        .split(',')
        .map((e) => int.tryParse(e.trim()))
        .whereType<int>()
        .where(allIds.contains)
        .toList();
  }

  /// All tab ids in the chosen order (new tabs end up at the bottom).
  static Future<List<int>> order() async {
    final p = await SharedPreferences.getInstance();
    final saved = _parse(p.getString(_orderKey));
    final out = <int>[];
    for (final id in saved) {
      if (!out.contains(id)) out.add(id);
    }
    for (final id in allIds) {
      if (!out.contains(id)) out.add(id);
    }
    return out;
  }

  static Future<Set<int>> hidden() async {
    final p = await SharedPreferences.getInstance();
    return _parse(p.getString(_hiddenKey)).toSet();
  }

  /// The tabs to show, in order. Never empty.
  static Future<List<int>> visible() async {
    final all = await order();
    final hide = await hidden();
    final out = all.where((id) => !hide.contains(id)).toList();
    return out.isEmpty ? [all.first] : out;
  }

  static Future<void> save(List<int> order, Set<int> hidden) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_orderKey, order.join(','));
    await p.setString(_hiddenKey, hidden.join(','));
  }

  static Future<void> reset() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_orderKey);
    await p.remove(_hiddenKey);
  }
}
