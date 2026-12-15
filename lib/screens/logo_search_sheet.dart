import 'package:beszel_pro/services/link_icons.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Search in Dashboard Icons. Returns the key of the downloaded logo, or null.
Future<String?> showLogoSearch(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => const _LogoSearchSheet(),
  );
}

class _LogoSearchSheet extends StatefulWidget {
  const _LogoSearchSheet();

  @override
  State<_LogoSearchSheet> createState() => _LogoSearchSheetState();
}

class _LogoSearchSheetState extends State<_LogoSearchSheet> {
  List<String>? _names;
  bool _failed = false;
  bool _busy = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final n = await LinkIcons.allNames();
      if (mounted) setState(() => _names = n);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _choose(String name) async {
    setState(() => _busy = true);
    try {
      final key = await LinkIcons.downloadDashboardIcon(name);
      if (mounted) Navigator.of(context).pop(key);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(tr('links_logo_failed'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final q = _query.trim().toLowerCase();
    final results = (q.length < 2 || _names == null)
        ? <String>[]
        : _names!.where((n) => n.contains(q)).take(40).toList();

    Widget body;
    if (_failed) {
      body = Center(child: Text(tr('links_search_failed')));
    } else if (_names == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (q.length < 2) {
      body = Center(
        child: Text(
          tr('links_search_hint'),
          style: TextStyle(color: scheme.outline),
        ),
      );
    } else if (results.isEmpty) {
      body = Center(child: Text(tr('links_search_none')));
    } else {
      body = GridView.builder(
        padding: const EdgeInsets.all(12),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 0.85,
        ),
        itemCount: results.length,
        itemBuilder: (context, i) {
          final name = results[i];
          return InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: _busy ? null : () => _choose(name),
            child: Column(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Image.network(
                      LinkIcons.previewUrl(name),
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) =>
                          Icon(Icons.broken_image_outlined, color: scheme.outline),
                    ),
                  ),
                ),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10),
                ),
              ],
            ),
          );
        },
      );
    }

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: TextField(
                autofocus: true,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: tr('links_search_logo'),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}
