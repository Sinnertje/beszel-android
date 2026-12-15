import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Logos the user added themselves (from the phone or from Dashboard Icons).
/// They are stored in the app's own folder; a link refers to one as `file:<name>`.
class LinkIcons {
  // Straight from GitHub (the jsDelivr copy did not serve every icon).
  static const _cdn =
      'https://raw.githubusercontent.com/homarr-labs/dashboard-icons/main';
  static String? _dir;
  static List<String>? _names;

  static Future<void> init() async {
    if (_dir != null) return;
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/link_icons');
    if (!await d.exists()) await d.create(recursive: true);
    _dir = d.path;
  }

  static bool isCustom(String? logo) => logo != null && logo.startsWith('file:');

  /// The stored file for a custom logo (null until [init] has finished).
  static File? fileFor(String? logo) {
    final d = _dir;
    if (d == null || logo == null || !isCustom(logo)) return null;
    return File('$d/${logo.substring(5)}');
  }

  static String previewUrl(String name) => '$_cdn/png/$name.png';

  /// All icon names of Dashboard Icons (loaded once, needs internet).
  static Future<List<String>> allNames() async {
    final cached = _names;
    if (cached != null) return cached;
    final res = await http
        .get(Uri.parse('$_cdn/tree.json'))
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
    final map = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
    final list = [
      for (final e in (map['png'] as List))
        e.toString().replaceAll('.png', ''),
    ];
    _names = list;
    return list;
  }

  static Future<String> saveBytes(Uint8List bytes) async {
    await init();
    final d = _dir!;
    final name = 'c${DateTime.now().microsecondsSinceEpoch}.png';
    await File('$d/$name').writeAsBytes(bytes);
    return 'file:$name';
  }

  /// Downloads one logo from Dashboard Icons and keeps it. Returns the logo key.
  static Future<String> downloadDashboardIcon(String name) async {
    final res = await http
        .get(Uri.parse(previewUrl(name)))
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200 || res.bodyBytes.isEmpty) {
      throw Exception('HTTP ${res.statusCode}');
    }
    return saveBytes(res.bodyBytes);
  }

  static Future<void> delete(String? logo) async {
    final f = fileFor(logo);
    if (f == null) return;
    try {
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
