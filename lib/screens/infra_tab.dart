import 'package:beszel_pro/widgets/backups_card.dart';
import 'package:beszel_pro/widgets/certificates_card.dart';
import 'package:beszel_pro/widgets/kuma_view.dart';
import 'package:beszel_pro/widgets/snapshots_view.dart';
import 'package:beszel_pro/widgets/update_manager_card.dart';
import 'package:beszel_pro/widgets/disk_forecast_list.dart';
import 'package:beszel_pro/models/records.dart';
import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/screens/analytics_view.dart';
import 'package:beszel_pro/screens/container_detail_screen.dart';
import 'package:beszel_pro/screens/dashboard_screen.dart' show describeHubAlert;
import 'package:beszel_pro/screens/system_detail_screen.dart';
import 'package:beszel_pro/services/beszel_api.dart';
import 'package:beszel_pro/services/infra_tabs_prefs.dart';
import 'package:beszel_pro/services/reboot_check.dart';
import 'package:beszel_pro/utils/format.dart';
import 'package:beszel_pro/widgets/common.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Infrastructure tab: global health, servers needing attention, top servers.
class InfraTab extends StatefulWidget {
  final List<System> systems;

  const InfraTab({super.key, required this.systems});

  @override
  State<InfraTab> createState() => _InfraTabState();

  /// A tab id to open (set by the "attention" card on Overview), then reset.
  static final ValueNotifier<int?> openView = ValueNotifier<int?>(null);

  /// Bumped when the order or visibility of the tabs changed.
  static final ValueNotifier<int> tabsChanged = ValueNotifier<int>(0);

  /// Opens the sheet to reorder and hide the tabs (three-dot menu).
  static Future<void> showOrderSheet(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _TabsOrderSheet(),
    );
  }
}

String _infraTabName(int id) {
  switch (id) {
    case 0:
      return tr('tab_overview');
    case 1:
      return tr('analytics');
    case 2:
      return tr('forecast_title');
    case 3:
      return tr('tab_backups');
    case 4:
      return tr('tab_certs');
    case 5:
      return tr('tab_updates');
    case 7:
      return tr('tab_snapshots');
    default:
      return tr('tab_kuma');
  }
}

class _InfraTabState extends State<InfraTab> {
  final _api = BeszelApi();
  List<ContainerInfo> _containers = [];
  List<HubAlertEvent> _events = [];
  int _view = 0; // tab id, see InfraTabsPrefs
  List<int> _tabs = List.of(InfraTabsPrefs.allIds);

  List<System> get systems => widget.systems;

  @override
  void initState() {
    super.initState();
    _load();
    _loadTabs(first: true);
    InfraTab.tabsChanged.addListener(_loadTabs);
    InfraTab.openView.addListener(_loadTabs);
  }

  @override
  void dispose() {
    InfraTab.tabsChanged.removeListener(_loadTabs);
    InfraTab.openView.removeListener(_loadTabs);
    super.dispose();
  }

  Future<void> _loadTabs({bool first = false}) async {
    final tabs = await InfraTabsPrefs.visible();
    if (!mounted) return;
    final want = InfraTab.openView.value;
    setState(() {
      _tabs = tabs;
      if (want != null && tabs.contains(want)) {
        _view = want;
      } else if (first || !tabs.contains(_view)) {
        _view = tabs.first;
      }
    });
    if (want != null) InfraTab.openView.value = null;
  }

  Future<void> _load() async {
    try {
      final c = await _api.fetchAllContainers();
      if (mounted) setState(() => _containers = c);
    } catch (e) {
      debugPrint('infra containers: $e');
    }
    try {
      final ev = await _api.fetchAlertHistory(perPage: 5);
      if (mounted) setState(() => _events = ev);
    } catch (e) {
      debugPrint('infra events: $e');
    }
  }

  /// Reasons why a server needs attention (empty = fine).
  List<String> _problems(System s) {
    if (s.isPaused) return const [];
    if (s.isDown) return [tr('infra_why_offline')];
    final out = <String>[];
    if (s.cpuPercent >= usageCrit) {
      out.add('${tr('cpu')} ${s.cpuPercent.round()}%');
    }
    if (s.memoryPercent >= usageCrit) {
      out.add('${tr('ram')} ${s.memoryPercent.round()}%');
    }
    if (s.diskPercent >= usageCrit) {
      out.add('${tr('disk')} ${s.diskPercent.round()}%');
    }
    final t = s.temperature;
    if (t != null && t >= 85) out.add('${t.round()}°C');
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            children: [
              for (final id in _tabs)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(_infraTabName(id)),
                    selected: _view == id,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _view = id),
                  ),
                ),
            ],
          ),
        ),
        Expanded(child: _body(context)),
      ],
    );
  }

  Widget _body(BuildContext context) {
    switch (_view) {
      case 1:
        return AnalyticsView(systems: systems);
      case 2:
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          children: [
            DiskForecastList(
              systems: systems.where((s) => s.isUp).toList(),
            ),
          ],
        );
      case 3:
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          children: const [BackupsCard()],
        );
      case 7:
        return SnapshotsView(systems: systems);
      case 6:
        return const KumaView();
      case 5:
        return _updates(context);
      case 4:
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          children: const [CertificatesCard()],
        );
      default:
        return _overview(context);
    }
  }

  /// Containers for which a newer image exists.
  Widget _containerUpdatesCard() {
    final byServer = <String, List<ContainerInfo>>{};
    for (final c in _containers.where((c) => c.updatable)) {
      byServer.putIfAbsent(c.systemId, () => []).add(c);
    }
    String nameOf(String id) {
      for (final s in systems) {
        if (s.id == id) return s.name;
      }
      return id;
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.system_update_alt, color: Colors.lightBlueAccent),
                const SizedBox(width: 10),
                Text(
                  tr('cont_updates_title'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (byServer.isEmpty)
              Text(tr('cont_updates_none'), style: const TextStyle(color: Colors.grey))
            else
              for (final e in byServer.entries) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    nameOf(e.key),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                for (final c in e.value)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '${c.name}  ·  ${c.image}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.grey, fontSize: 12.5),
                    ),
                  ),
              ],
          ],
        ),
      ),
    );
  }

  /// Servers that need a restart (asked over SSH, only works at home or on VPN).
  Widget _rebootCard() {
    return ValueListenableBuilder<Map<String, bool>>(
      valueListenable: RebootCheck.results,
      builder: (context, res, _) {
        final need = systems.where((s) => res[s.id] == true).toList();
        final checked = res.isNotEmpty;
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          elevation: 0,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.restart_alt, color: Colors.orangeAccent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        tr('reboot_title'),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        await RebootCheck.checkAll(systems, force: true);
                        if (mounted) setState(() {});
                      },
                      child: Text(tr('reboot_check_now')),
                    ),
                  ],
                ),
                if (need.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      checked ? tr('reboot_none') : tr('reboot_unknown'),
                      style: const TextStyle(color: Colors.grey),
                    ),
                  )
                else
                  for (final s in need)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(s.name),
                    ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _updates(BuildContext context) {
    final list = systems.where((s) => s.pendingUpdates.isNotEmpty).toList()
      ..sort((a, b) {
        int sec(System s) =>
            s.pendingUpdates.length > 1 ? s.pendingUpdates[1] : 0;
        final c = sec(b).compareTo(sec(a));
        return c != 0 ? c : b.pendingUpdates[0].compareTo(a.pendingUpdates[0]);
      });
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: [
        UpdateManagerCard(systems: systems),
        _rebootCard(),
        _containerUpdatesCard(),
        if (list.isEmpty)
          Text(tr('updates_none'), style: const TextStyle(color: Colors.grey))
        else
          Card(
            margin: EdgeInsets.zero,
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  for (final s in list)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(s.name, overflow: TextOverflow.ellipsis),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            tr('updates_count', args: ['${s.pendingUpdates[0]}']),
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: s.pendingUpdates.length > 1 &&
                                      s.pendingUpdates[1] > 0
                                  ? Colors.orange
                                  : Colors.green,
                            ),
                          ),
                          if (s.pendingUpdates.length > 1 &&
                              s.pendingUpdates[1] > 0)
                            Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: Text(
                                tr('updates_security', args: ['${s.pendingUpdates[1]}']),
                                style: const TextStyle(
                                  color: Colors.red,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 12),
        Text(tr('updates_hint'), style: const TextStyle(color: Colors.grey, fontSize: 12)),
      ],
    );
  }

  Widget _overview(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = systems.length;
    final up = systems.where((s) => s.isUp).length;
    final down = systems.where((s) => s.isDown).length;
    final paused = systems.where((s) => s.isPaused).length;

    final attention = <MapEntry<System, List<String>>>[];
    for (final s in systems) {
      final p = _problems(s);
      if (p.isNotEmpty) attention.add(MapEntry(s, p));
    }

    final active = systems.where((s) => s.isUp).toList();
    List<System> topBy(double Function(System) f) =>
        ([...active]..sort((a, b) => f(b).compareTo(f(a)))).take(3).toList();
    final topContainers = ([..._containers.where((c) => c.isRunning)]
          ..sort((a, b) => b.cpu.compareTo(a.cpu)))
        .take(5)
        .toList();

    final healthy = total > 0 && attention.isEmpty;
    final healthColor = total == 0
        ? scheme.outline
        : (down > 0
            ? Colors.red
            : (attention.isNotEmpty ? Colors.orange : Colors.green));
    final pct = total == 0 ? 0 : ((up / total) * 100).round();

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        _section(context, tr('infra_health')),
        Card(
          margin: const EdgeInsets.only(bottom: 16),
          elevation: 0,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      healthy ? Icons.check_circle : Icons.warning_amber_rounded,
                      color: healthColor,
                      size: 30,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        total == 0
                            ? tr('no_systems')
                            : (healthy
                                ? tr('infra_all_good')
                                : tr('infra_needs_look')),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Text(
                      '$pct%',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: healthColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: total == 0 ? 0 : up / total,
                    minHeight: 8,
                    color: healthColor,
                    backgroundColor: scheme.outlineVariant,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _count(context, tr('online'), up, Colors.green),
                    _count(context, tr('status_paused'), paused, Colors.blueGrey),
                    _count(context, tr('offline'), down, Colors.red),
                    _count(context, tr('infra_attention_short'),
                        attention.length, Colors.orange),
                  ],
                ),
              ],
            ),
          ),
        ),
        _section(context, tr('infra_attention')),
        if (attention.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 16, left: 4),
            child: Text(
              tr('infra_attention_none'),
              style: TextStyle(color: scheme.outline),
            ),
          )
        else
          for (final e in attention) _attentionTile(context, e.key, e.value),
        if (attention.isNotEmpty) const SizedBox(height: 8),
        _section(context, tr('infra_top_servers')),
        if (active.isEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 16),
            child: Text(
              tr('no_systems'),
              style: TextStyle(color: scheme.outline),
            ),
          )
        else
          Card(
            margin: const EdgeInsets.only(bottom: 16),
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _topGroup(context, tr('cpu'), Icons.memory,
                      topBy((s) => s.cpuPercent), (s) => s.cpuPercent),
                  const Divider(height: 24),
                  _topGroup(context, tr('ram'), Icons.storage,
                      topBy((s) => s.memoryPercent), (s) => s.memoryPercent),
                  const Divider(height: 24),
                  _topGroup(context, tr('disk'), Icons.disc_full,
                      topBy((s) => s.diskPercent), (s) => s.diskPercent),
                ],
              ),
            ),
          ),
        _section(context, tr('infra_top_containers')),
        if (topContainers.isEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 16),
            child: Text(
              tr('infra_containers_none'),
              style: TextStyle(color: scheme.outline),
            ),
          )
        else
          Card(
            margin: const EdgeInsets.only(bottom: 16),
            elevation: 0,
            child: Column(
              children: [for (final c in topContainers) _containerRow(context, c)],
            ),
          ),
        _section(context, tr('infra_events')),
        if (_events.isEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              tr('infra_events_none'),
              style: TextStyle(color: scheme.outline),
            ),
          )
        else
          Card(
            elevation: 0,
            child: Column(
              children: [for (final e in _events) _eventRow(context, e)],
            ),
          ),
      ],
      ),
    );
  }

  Widget _topGroup(
    BuildContext context,
    String title,
    IconData icon,
    List<System> list,
    double Function(System) value,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 16, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        const SizedBox(height: 8),
        for (final s in list) _topRow(context, s, value(s)),
      ],
    );
  }

  Widget _containerRow(BuildContext context, ContainerInfo c) {
    final scheme = Theme.of(context).colorScheme;
    System? system;
    for (final s in systems) {
      if (s.id == c.systemId) system = s;
    }
    return ListTile(
      leading: Icon(Icons.inventory_2_outlined, color: scheme.primary),
      title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.bold)),
      subtitle: Text('${system?.name ?? '-'} · ${c.status}'),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Pill(text: 'CPU ${formatPercent(c.cpu)}', color: Colors.blue),
          const SizedBox(height: 4),
          Pill(text: 'RAM ${formatMB(c.memory)}', color: Colors.orange),
        ],
      ),
      onTap: system == null
          ? null
          : () {
              final sys = system!;
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      ContainerDetailScreen(system: sys, container: c),
                ),
              );
            },
    );
  }

  Widget _eventRow(BuildContext context, HubAlertEvent e) {
    final scheme = Theme.of(context).colorScheme;
    final date = e.created == null
        ? ''
        : DateFormat('dd-MM HH:mm').format(e.created!.toLocal());
    return ListTile(
      leading: Icon(
        e.isActive ? Icons.warning_amber_rounded : Icons.check_circle_outline,
        color: e.isActive ? Colors.red : Colors.green,
      ),
      title: Text(e.systemName.isEmpty ? '-' : e.systemName),
      subtitle: Text(
        '${describeHubAlert(e)}\n$date',
        style: TextStyle(color: scheme.outline),
      ),
      isThreeLine: true,
    );
  }

  Widget _section(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          letterSpacing: 0.8,
          color: Theme.of(context).colorScheme.outline,
        ),
      ),
    );
  }

  Widget _count(BuildContext context, String label, int value, Color color) {
    return Column(
      children: [
        Text(
          '$value',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: Theme.of(context).colorScheme.outline,
          ),
        ),
      ],
    );
  }

  Widget _attentionTile(BuildContext context, System s, List<String> why) {
    final color = s.isDown ? Colors.red : Colors.orange;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      child: ListTile(
        leading: Icon(Icons.error_outline, color: color),
        title: Text(
          s.name,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(why.join(' · ')),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => SystemDetailScreen(system: s)),
        ),
      ),
    );
  }

  Widget _topRow(BuildContext context, System s, double percent) {
    final color = usageColor(percent);
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => SystemDetailScreen(system: s)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  '${percent.toStringAsFixed(1)}%',
                  style: TextStyle(fontWeight: FontWeight.bold, color: color),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (percent / 100).clamp(0.0, 1.0),
                minHeight: 6,
                color: color,
                backgroundColor: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}


/// Bottom sheet: drag tabs into the order you want, switch tabs off to hide.
class _TabsOrderSheet extends StatefulWidget {
  const _TabsOrderSheet();

  @override
  State<_TabsOrderSheet> createState() => _TabsOrderSheetState();
}

class _TabsOrderSheetState extends State<_TabsOrderSheet> {
  List<int> _order = List.of(InfraTabsPrefs.allIds);
  Set<int> _hidden = {};
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final o = await InfraTabsPrefs.order();
    final h = await InfraTabsPrefs.hidden();
    if (mounted) {
      setState(() {
        _order = o;
        _hidden = h;
        _loaded = true;
      });
    }
  }

  Future<void> _save() async {
    await InfraTabsPrefs.save(_order, _hidden);
    InfraTab.tabsChanged.value++;
  }

  Future<void> _reset() async {
    await InfraTabsPrefs.reset();
    InfraTab.tabsChanged.value++;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('infra_tabs_title'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              tr('infra_tabs_hint'),
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            if (!_loaded)
              const LinearProgressIndicator()
            else
              Flexible(
                child: ReorderableListView.builder(
                  shrinkWrap: true,
                  buildDefaultDragHandles: false,
                  itemCount: _order.length,
                  onReorder: (from, to) {
                    setState(() {
                      if (to > from) to -= 1;
                      _order.insert(to, _order.removeAt(from));
                    });
                    _save();
                  },
                  itemBuilder: (context, i) {
                    final id = _order[i];
                    final visible = !_hidden.contains(id);
                    return ListTile(
                      key: ValueKey(id),
                      contentPadding: EdgeInsets.zero,
                      leading: ReorderableDragStartListener(
                        index: i,
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(Icons.drag_handle, color: Colors.white54),
                        ),
                      ),
                      title: Text(
                        _infraTabName(id),
                        style: TextStyle(
                          color: visible ? null : scheme.onSurfaceVariant,
                        ),
                      ),
                      trailing: Switch(
                        value: visible,
                        onChanged: (v) {
                          final shown = _order
                              .where((e) => !_hidden.contains(e))
                              .length;
                          if (!v && shown <= 1) return; // keep at least one
                          setState(() {
                            if (v) {
                              _hidden.remove(id);
                            } else {
                              _hidden.add(id);
                            }
                          });
                          _save();
                        },
                      ),
                    );
                  },
                ),
              ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: TextButton.icon(
                onPressed: _reset,
                icon: const Icon(Icons.restart_alt),
                label: Text(tr('infra_tabs_reset')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
