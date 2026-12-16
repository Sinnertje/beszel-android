import 'package:beszel_pro/models/records.dart';
import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/screens/container_detail_screen.dart';
import 'package:beszel_pro/screens/system_detail_screen.dart';
import 'package:beszel_pro/services/beszel_api.dart';
import 'package:beszel_pro/services/links_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// One search box for servers, containers and links.
class GlobalSearchScreen extends StatefulWidget {
  final List<System> systems;

  const GlobalSearchScreen({super.key, required this.systems});

  @override
  State<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends State<GlobalSearchScreen> {
  final BeszelApi _api = BeszelApi();
  String _query = '';
  List<ContainerInfo> _containers = [];

  @override
  void initState() {
    super.initState();
    LinksService().load().then((_) {
      if (mounted) setState(() {});
    });
    _api
        .fetchAllContainers()
        .then((c) {
          if (mounted) setState(() => _containers = c);
        })
        .catchError((_) {});
  }

  bool _match(String a, [String b = '']) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return false;
    return a.toLowerCase().contains(q) || b.toLowerCase().contains(q);
  }

  System? _systemOf(String id) {
    for (final s in widget.systems) {
      if (s.id == id) return s;
    }
    return null;
  }

  Future<void> _openLink(LinkItem item) async {
    var u = item.url.trim();
    if (!u.contains('://')) u = 'https://$u';
    final uri = Uri.tryParse(u);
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

  Widget _header(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 0, 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          letterSpacing: 1.2,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final servers = widget.systems
        .where((s) => _match(s.name, s.host))
        .toList();
    final containers = _containers
        .where((c) => _match(c.name, c.image))
        .take(30)
        .toList();
    final links = LinksService().items
        .where((l) => _match(l.name, l.url))
        .toList();
    final empty =
        servers.isEmpty && containers.isEmpty && links.isEmpty;
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true,
          decoration: InputDecoration(
            hintText: tr('gsearch_hint'),
            border: InputBorder.none,
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          if (_query.trim().isNotEmpty && empty)
            Padding(
              padding: const EdgeInsets.only(top: 48),
              child: Center(child: Text(tr('gsearch_none'))),
            ),
          if (servers.isNotEmpty) _header(tr('nav_servers').toUpperCase()),
          for (final s in servers)
            ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: Text(s.name),
              subtitle: Text(s.host),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SystemDetailScreen(system: s),
                ),
              ),
            ),
          if (containers.isNotEmpty) _header(tr('gsearch_containers')),
          for (final c in containers)
            ListTile(
              leading: const Icon(Icons.widgets_outlined),
              title: Text(c.name),
              subtitle: Text(
                _systemOf(c.systemId)?.name ?? c.image,
              ),
              onTap: () {
                final sys = _systemOf(c.systemId);
                if (sys == null) return;
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        ContainerDetailScreen(system: sys, container: c),
                  ),
                );
              },
            ),
          if (links.isNotEmpty) _header(tr('nav_links').toUpperCase()),
          for (final l in links)
            ListTile(
              leading: const Icon(Icons.link),
              title: Text(l.name),
              subtitle: Text(l.url),
              onTap: () => _openLink(l),
            ),
        ],
      ),
    );
  }
}
