import 'dart:async';
import 'dart:async';

import 'package:beszel_pro/models/records.dart';
import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/services/alert_prefs.dart';
import 'package:beszel_pro/services/reboot_check.dart';
import 'package:beszel_pro/widgets/attention_card.dart';
import 'package:beszel_pro/screens/alerts_screen.dart';
import 'package:beszel_pro/screens/global_search_screen.dart';
import 'package:beszel_pro/screens/infra_tab.dart';
import 'package:beszel_pro/services/native_bridge.dart';
import 'package:beszel_pro/screens/links_tab.dart';
import 'package:beszel_pro/screens/notification_settings_screen.dart';
import 'package:beszel_pro/screens/overview_tab.dart';
import 'package:beszel_pro/screens/settings_tab.dart';
import 'package:beszel_pro/screens/setup_screen.dart';
import 'package:beszel_pro/screens/terminal_tab.dart';
import 'package:beszel_pro/screens/system_detail_screen.dart';
import 'package:beszel_pro/services/alert_manager.dart';
import 'package:beszel_pro/services/beszel_api.dart';
import 'package:beszel_pro/services/cert_service.dart';
import 'package:beszel_pro/services/biometric_service.dart';
import 'package:beszel_pro/services/favorites_service.dart';
import 'package:beszel_pro/services/notification_service.dart';
import 'package:beszel_pro/services/pin_service.dart';
import 'package:beszel_pro/services/pocketbase_service.dart';
import 'package:provider/provider.dart';
import 'package:beszel_pro/utils/format.dart';
import 'package:beszel_pro/widgets/common.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum SortOption { name, status, cpu, ram, disk }

enum StatusFilter { all, up, down, paused }

/// Signs the user out and returns to the server setup screen.
Future<void> performLogout(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('logout')),
      content: Text(tr('logout_confirm')),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(tr('cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(tr('logout')),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  final navigator = Navigator.of(context, rootNavigator: true);
  try {
    await PocketBaseService().logout();
    await PinService().removePin();
    await BiometricService().setBiometricEnabled(false);
    await AlertManager().clearAlerts();
  } catch (e) {
    debugPrint('Logout cleanup error: $e');
  }
  navigator.pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const SetupScreen()),
    (route) => false,
  );
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver {
  static const _sortKey = 'dashboard_sort';

  final _api = BeszelApi();
  List<System> _systems = [];
  Map<String, List<double>> _cumulativeTraffic = {}; // systemId -> [sent, recv]
  bool _isLoading = true;
  bool _isOffline = false;

  /// Number of background refreshes in a row that failed (hub not reachable).
  int _pollFails = 0;
  bool get _hubDown => _pollFails >= 2;
  String? _error;
  SortOption _currentSort = SortOption.name;
  StatusFilter _statusFilter = StatusFilter.all;
  int _tab = 0; // 0 overview (servers), 1 infrastructure, 2 links, 3 terminal
  Timer? _pollingTimer;
  UnsubscribeFunc? _systemsUnsub;
  UnsubscribeFunc? _alertsUnsub;
  int _activeHubAlerts = 0;

  /// Keys (`systemId:type`) of local threshold alerts currently raised,
  /// so each condition notifies once until it clears again.
  final Set<String> _raised = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final prefs = await SharedPreferences.getInstance();
      final sort = prefs.getString(_sortKey);
      _currentSort = SortOption.values.firstWhere(
        (s) => s.name == sort,
        orElse: () => SortOption.name,
      );
      NotificationService().initialize();
      _applyStartTab();
      Maintenance.refresh();
      AlertManager().loadAlerts();
      await Future.wait([OwnAlerts.load(), DiskAlarms.load()]);
      NativeBridge.scheduleHealthCheck();
      FavoritesService().addListener(_onFavoritesChanged);
      FavoritesService().load();
      await _fetchSystems();
      RebootCheck.checkAll(_systems);
      _lastCertCheck = DateTime.now();
      CertService.checkAndNotify().catchError((_) {});
      _subscribeToRealtime();
      _subscribeToHubAlerts();
      _pollingTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => _pollSystems(),
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FavoritesService().removeListener(_onFavoritesChanged);
    _pollingTimer?.cancel();
    _unsubscribe(_systemsUnsub);
    _unsubscribe(_alertsUnsub);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _switchIfNeeded(reload: true);
      _applyStartTab();
    }
  }

  /// Opens the tab a home-screen shortcut asked for.
  Future<void> _applyStartTab() async {
    final name = await NativeBridge.getStartTab();
    final sid = await NativeBridge.getStartSystem();
    if (!mounted) return;
    if (name.isNotEmpty) {
      const tabs = {'overview': 0, 'servers': 0, 'infra': 1, 'links': 2, 'terminal': 3};
      final i = tabs[name];
      if (i != null) _selectTab(i);
    }
    if (sid.isNotEmpty) {
      _pendingSystem = sid;
      _openPendingSystem();
    }
  }

  /// A server asked for by a widget row; opened as soon as the servers are loaded.
  String? _pendingSystem;

  void _openPendingSystem() {
    final sid = _pendingSystem;
    if (sid == null || !mounted) return;
    final i = _systems.indexWhere((s) => s.id == sid);
    if (i < 0) return;
    _pendingSystem = null;
    _openSystem(_systems[i]);
  }

  /// Re-checks home/away and, when the address changed, reconnects.
  Future<void> _switchIfNeeded({bool reload = false}) async {
    bool changed = false;
    try {
      changed = await PocketBaseService().recheckMode();
    } catch (_) {}
    if (!changed || !mounted) return;
    _unsubscribe(_systemsUnsub);
    _unsubscribe(_alertsUnsub);
    _systemsUnsub = null;
    _alertsUnsub = null;
    if (reload) await _fetchSystems();
    _subscribeToRealtime();
    _subscribeToHubAlerts();
  }

  Future<void> _refresh() async {
    await _switchIfNeeded();
    await _fetchSystems();
    AttentionCard.reload.value++;
    RebootCheck.checkAll(_systems);
  }

  void _unsubscribe(UnsubscribeFunc? f) {
    if (f == null) return;
    f().catchError((_) {});
  }

  // ---------------------------------------------------------------- data

  void _onFavoritesChanged() {
    if (!mounted) return;
    setState(_sortSystems);
  }

  void _sortSystems() {
    int byName(System a, System b) =>
        a.name.toLowerCase().compareTo(b.name.toLowerCase());
    switch (_currentSort) {
      case SortOption.name:
        _systems.sort(byName);
      case SortOption.status:
        const order = {'down': 0, 'pending': 1, 'up': 2, 'paused': 3};
        _systems.sort((a, b) {
          final c = (order[a.status] ?? 9).compareTo(order[b.status] ?? 9);
          return c != 0 ? c : byName(a, b);
        });
      case SortOption.cpu:
        _systems.sort((a, b) => b.cpuPercent.compareTo(a.cpuPercent));
      case SortOption.ram:
        _systems.sort((a, b) => b.memoryPercent.compareTo(a.memoryPercent));
      case SortOption.disk:
        _systems.sort((a, b) => b.diskPercent.compareTo(a.diskPercent));
    }
    // Starred servers always come first (the order inside each group is kept).
    final fav = FavoritesService();
    final starred = _systems.where((s) => fav.isFavorite(s.id)).toList();
    if (starred.isNotEmpty) {
      _systems = [
        ...starred,
        ..._systems.where((s) => !fav.isFavorite(s.id)),
      ];
    }
  }

  List<System> get _visibleSystems {
    return _systems.where((s) {
      if (_statusFilter == StatusFilter.up && !s.isUp) return false;
      if (_statusFilter == StatusFilter.down && !s.isDown) return false;
      if (_statusFilter == StatusFilter.paused && !s.isPaused) return false;
      return true;
    }).toList();
  }

  DateTime? _lastCertCheck;

  Future<void> _pollSystems() async {
    Maintenance.refresh();
    final last = _lastCertCheck;
    if (last == null || DateTime.now().difference(last).inHours >= 6) {
      _lastCertCheck = DateTime.now();
      CertService.checkAndNotify().catchError((_) {});
    }
    try {
      final newSystems = await _api.fetchSystems();
      if (!mounted) return;
      setState(() {
        for (final s in newSystems) {
          _checkAlerts(s);
        }
        _pollFails = 0;
        _systems = newSystems;
        _sortSystems();
      });
      _fetchActiveHubAlerts();
    } catch (_) {
      if (mounted) setState(() => _pollFails++);
    }
  }

  Future<void> _fetchSystems({bool retried = false}) async {
    unawaited(PocketBaseService().refreshAuth());
    if (mounted) {
      setState(() {
        _isOffline = false;
        _error = null;
      });
    }

    try {
      final systems = await _api.fetchSystems();
      if (!mounted) return;
      setState(() {
        _pollFails = 0;
        _systems = systems;
        _sortSystems();
        for (final s in _systems) {
          _checkAlerts(s);
        }
        _isLoading = false;
      });
      _fetchCumulativeTraffic();
      _fetchActiveHubAlerts();
      _openPendingSystem();
    } catch (e) {
      if (!mounted) return;
      final errString = e.toString();
      debugPrint('Fetch error: $errString');
      if (!retried &&
          e is ClientException &&
          (e.statusCode == 401 || e.statusCode == 403)) {
        // Session expired or revoked - try to refresh the auth token once.
        var refreshed = false;
        try {
          await PocketBaseService().pb.collection('users').authRefresh();
          refreshed = true;
        } catch (_) {}
        if (refreshed) return _fetchSystems(retried: true);
      }
      setState(() {
        if (e is ClientException && e.statusCode == 0) {
          _isOffline = true;
          _pollFails = 2;
        } else {
          _error = '${tr('failed_load_systems')}\n$e';
        }
        _isLoading = false;
      });
    }
  }

  Future<void> _fetchActiveHubAlerts() async {
    try {
      final pb = PocketBaseService().pb;
      final res = await pb
          .collection('alerts_history')
          .getList(page: 1, perPage: 1, filter: 'resolved = null', fields: 'id');
      if (mounted) setState(() => _activeHubAlerts = res.totalItems);
    } catch (_) {}
  }

  Future<void> _fetchCumulativeTraffic() async {
    final pb = PocketBaseService().pb;
    final Map<String, List<double>> trafficMap = {};
    for (final system in List<System>.of(_systems)) {
      if (!system.isUp) continue;
      try {
        final res = await pb
            .collection('system_stats')
            .getList(
              page: 1,
              perPage: 1,
              filter: pb.filter('system = {:id} && type = "1m"', {
                'id': system.id,
              }),
              sort: '-created',
              fields: 'stats.ni',
            );
        if (res.items.isEmpty) continue;
        final ni = asMap(asMap(res.items.first.data['stats'])['ni']);
        double sent = 0, recv = 0;
        for (final v in ni.values) {
          final l = asDoubleList(v);
          if (l.length >= 4) {
            sent += l[2];
            recv += l[3];
          }
        }
        trafficMap[system.id] = [sent, recv];
      } catch (e) {
        debugPrint('Failed to fetch stats for ${system.name}: $e');
      }
    }
    if (mounted) setState(() => _cumulativeTraffic = trafficMap);
  }

  Future<void> _subscribeToRealtime() async {
    try {
      _systemsUnsub = await PocketBaseService().pb
          .collection('systems')
          .subscribe('*', (e) {
            if (!mounted || e.record == null) return;
            final sys = System.fromRecord(e.record!);
            setState(() {
              final index = _systems.indexWhere((s) => s.id == sys.id);
              if (e.action == 'delete') {
                _systems.removeWhere((s) => s.id == sys.id);
              } else if (index == -1) {
                _systems.add(sys);
              } else {
                _checkAlerts(sys);
                _systems[index] = sys;
              }
              _sortSystems();
            });
          });
    } catch (e) {
      debugPrint('Realtime subscription failed: $e');
    }
  }

  /// Hub alerts (configured in the Beszel web UI) arrive as
  /// `alerts_history` records - surface them as notifications.
  Future<void> _subscribeToHubAlerts() async {
    try {
      _alertsUnsub = await PocketBaseService().pb
          .collection('alerts_history')
          .subscribe('*', (e) {
            if (!mounted || e.record == null) return;
            _fetchActiveHubAlerts();
            if (e.action != 'create') return;
            final event = HubAlertEvent.fromRecord(e.record!);
            final system = _systems.where((s) => s.id == event.systemId);
            final systemName = system.isNotEmpty
                ? system.first.name
                : event.systemName;
            final title = tr('hub_alert_title', args: [systemName]);
            final body = describeHubAlert(event);
            if (OwnAlerts.isOn('hub')) {
              NotificationService().showNotification(
                id: event.id.hashCode,
                title: title,
                body: body,
                critical: event.name == 'Status',
                systemId: event.systemId,
              );
            }
            AlertManager().addAlert(title, body, 'error', systemName);
          });
    } catch (e) {
      debugPrint('Alert subscription failed: $e');
    }
  }

  // -------------------------------------------------------- local alerts

  void _checkAlerts(System s) {
    if (s.isPaused || s.isPending) {
      _raised.removeWhere((k) => k.startsWith('${s.id}:'));
      return;
    }
    _evaluate(
      s,
      'down',
      s.isDown && OwnAlerts.isOn('down'),
      tr('alert_system_down_title'),
      tr('alert_system_down_body', args: [s.name]),
      'error',
    );
    if (!s.isUp) return;
    _evaluate(
      s,
      'cpu',
      s.cpuPercent > 80 && OwnAlerts.isOn('load'),
      tr('alert_high_cpu_title'),
      tr('alert_high_cpu_body', args: [s.name, s.cpuPercent.toStringAsFixed(1)]),
      'warning',
    );
    _evaluate(
      s,
      'ram',
      s.memoryPercent > 80 && OwnAlerts.isOn('load'),
      tr('alert_high_ram_title'),
      tr(
        'alert_high_ram_body',
        args: [s.name, s.memoryPercent.toStringAsFixed(1)],
      ),
      'warning',
    );
    final diskLimit = DiskAlarms.limit(s.id);
    if (OwnAlerts.isOn('disk') && diskLimit > 0) _checkDisk(s, diskLimit);
  }

  /// Disk alarm with a limit per server. The background check uses the same
  /// "already told" marker, so you get one notification, not two.
  void _checkDisk(System s, int limit) {
    final active = DiskAlarms.isActive(s.id);
    if (s.diskPercent >= limit && !active) {
      DiskAlarms.setActive(s.id, true);
      final title = tr('alert_high_disk_title');
      final body = tr(
        'alert_high_disk_body',
        args: [s.name, s.diskPercent.toStringAsFixed(1)],
      );
      NotificationService().showNotification(
        id: '${s.id}:disk'.hashCode,
        title: title,
        body: body,
        systemId: s.id,
      );
      AlertManager().addAlert(title, body, 'warning', s.name);
    } else if (s.diskPercent < limit - 2 && active) {
      DiskAlarms.setActive(s.id, false);
    }
  }

  void _evaluate(
    System s,
    String type,
    bool condition,
    String title,
    String body,
    String level,
  ) {
    final key = '${s.id}:$type';
    if (!condition) {
      _raised.remove(key);
      return;
    }
    if (!_raised.add(key)) return;
    NotificationService().showNotification(
      id: key.hashCode,
      title: title,
      body: body,
      critical: level == 'error',
      systemId: s.id,
    );
    AlertManager().addAlert(title, body, level, s.name);
  }

  // ------------------------------------------------------------------ ui

  Widget _buildOfflineWidget() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.signal_wifi_off, size: 64, color: Colors.grey),
          const SizedBox(height: 16),
          Text(
            tr('no_internet'),
            style: const TextStyle(fontSize: 18, color: Colors.grey),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: () {
              setState(() => _isLoading = true);
              _fetchSystems();
            },
            icon: const Icon(Icons.refresh),
            label: Text(tr('refresh')),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _openVpn,
            icon: const Icon(Icons.vpn_lock),
            label: Text(tr('open_vpn')),
          ),
        ],
      ),
    );
  }

  /// Opens the WireGuard app (to switch the VPN on when not at home).
  Future<void> _openVpn() async {
    final ok = await NativeBridge.openApp('com.wireguard.android');
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('vpn_not_found'))),
      );
    }
  }

  Widget _awayBanner() {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Icon(Icons.wifi_off, size: 20, color: scheme.onSecondaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                tr('away_banner'),
                style: TextStyle(color: scheme.onSecondaryContainer, fontSize: 13),
              ),
            ),
            TextButton(onPressed: _openVpn, child: Text(tr('open_vpn'))),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorWidget() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _error!,
              style: const TextStyle(color: Colors.red),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () {
                setState(() => _isLoading = true);
                _fetchSystems();
              },
              icon: const Icon(Icons.refresh),
              label: Text(tr('refresh')),
            ),
            TextButton(
              onPressed: () => performLogout(context),
              child: Text(tr('logout')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTrafficLines(BuildContext context) {
    double totalBandwidth = 0;
    for (final sys in _systems) {
      totalBandwidth += sys.bandwidth;
    }
    double totalSent = 0, totalRecv = 0;
    for (final t in _cumulativeTraffic.values) {
      totalSent += t[0];
      totalRecv += t[1];
    }
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.network_check, size: 16, color: scheme.outline),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${tr('bandwidth')}: ${formatBytesRate(totalBandwidth)}',
                  style: TextStyle(fontSize: 13, color: scheme.outline),
                ),
              ),
            ],
          ),
          if (_cumulativeTraffic.isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(Icons.data_usage, size: 16, color: scheme.outline),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${tr('traffic')}: ↑${formatBytes(totalSent)} / ↓${formatBytes(totalRecv)}',
                    style: TextStyle(fontSize: 13, color: scheme.outline),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  void _showSortSheet() {
    showModalBottomSheet(
      context: context,
      builder: (context) {
        Widget option(SortOption o, IconData icon, String label) => ListTile(
          leading: Icon(icon),
          title: Text(label),
          trailing: _currentSort == o ? const Icon(Icons.check) : null,
          onTap: () async {
            setState(() {
              _currentSort = o;
              _sortSystems();
            });
            Navigator.pop(context);
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(_sortKey, o.name);
          },
        );
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              option(SortOption.name, Icons.sort_by_alpha, tr('sort_name')),
              option(SortOption.status, Icons.traffic, tr('status')),
              option(SortOption.cpu, Icons.memory, tr('sort_cpu')),
              option(SortOption.ram, Icons.storage, tr('sort_ram')),
              option(SortOption.disk, Icons.donut_large, tr('disk')),
            ],
          ),
        );
      },
    );
  }

  void _openSystem(System s) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SystemDetailScreen(system: s)),
    );
  }

  void _selectTab(int i) {
    if (i != 2) LinksTab.editMode.value = false;
    setState(() => _tab = i);
  }

  void _showMaintenance() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const NotificationSettingsScreen()),
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(tr('nav_settings'))),
          body: SettingsTab(systems: _systems),
        ),
      ),
    );
  }

  /// The menu with three dots: sorting (Overview only) and Settings.
  Widget _menuButton({
    bool sort = false,
    bool sshKey = false,
    bool infraTabs = false,
  }) {
    Widget item(IconData icon, String label) => Row(
      children: [Icon(icon, size: 20), const SizedBox(width: 12), Text(label)],
    );
    return PopupMenuButton<String>(
      tooltip: tr('menu_more'),
      onSelected: (v) {
        if (v == 'sort') _showSortSheet();
        if (v == 'sshkey') TerminalTab.showKeySheet(context);
        if (v == 'infratabs') InfraTab.showOrderSheet(context);
        if (v == 'settings') _openSettings();
      },
      itemBuilder: (_) => [
        if (sort) PopupMenuItem(value: 'sort', child: item(Icons.sort, tr('sort_by'))),
        if (infraTabs)
          PopupMenuItem(
            value: 'infratabs',
            child: item(Icons.swap_vert, tr('infra_tabs_menu')),
          ),
        if (sshKey)
          PopupMenuItem(
            value: 'sshkey',
            child: item(Icons.vpn_key_outlined, tr('term_key_menu')),
          ),
        PopupMenuItem(
          value: 'settings',
          child: item(Icons.settings_outlined, tr('nav_settings')),
        ),
      ],
    );
  }

  Widget _alertsButton() {
    return Consumer<AlertManager>(
      builder: (context, alertManager, child) {
        final count = alertManager.alerts.length + _activeHubAlerts;
        return IconButton(
          icon: Badge(
            isLabelVisible: count > 0,
            label: _activeHubAlerts > 0 ? Text('$_activeHubAlerts') : null,
            smallSize: 10,
            child: const Icon(Icons.notifications),
          ),
          tooltip: tr('alerts'),
          onPressed: () async {
            await Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => AlertsScreen(systems: _systems)),
            );
            _fetchActiveHubAlerts();
          },
        );
      },
    );
  }

  PreferredSizeWidget _buildAppBar() {
    switch (_tab) {
      case 0:
        return AppBar(
          title: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('app_title')),
              ValueListenableBuilder<String>(
                valueListenable: PocketBaseService().mode,
                builder: (_, m, _) => Tooltip(
                  message: m == 'home' ? tr('conn_home') : tr('conn_away'),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        m == 'home' ? Icons.home_outlined : Icons.public,
                        size: 14,
                        color: m == 'home' ? Colors.greenAccent : Colors.white54,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        m == 'home' ? tr('conn_home') : tr('conn_away'),
                        style: TextStyle(
                          fontSize: 12,
                          color: m == 'home' ? Colors.greenAccent : Colors.white54,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.search),
              tooltip: tr('search'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => GlobalSearchScreen(systems: _systems),
                ),
              ),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: Maintenance.active,
              builder: (_, on, _) => on
                  ? IconButton(
                      icon: const Icon(
                        Icons.build_circle_outlined,
                        color: Colors.orangeAccent,
                      ),
                      tooltip: tr('maint_title'),
                      onPressed: _showMaintenance,
                    )
                  : const SizedBox.shrink(),
            ),
            _alertsButton(),
            _menuButton(sort: true),
          ],
        );
      case 1:
        return AppBar(
          title: Text(tr('nav_infra')),
          actions: [_menuButton(infraTabs: true)],
        );
      case 2:
        return AppBar(
          title: Text(tr('nav_links')),
          actions: [
            ValueListenableBuilder<bool>(
              valueListenable: LinksTab.editMode,
              builder: (context, editing, _) => IconButton(
                icon: Icon(editing ? Icons.check : Icons.edit_outlined),
                tooltip: editing ? tr('links_done') : tr('links_edit_mode'),
                onPressed: () => LinksTab.editMode.value = !editing,
              ),
            ),
            _menuButton(),
          ],
        );
      default:
        return AppBar(
          title: Text(tr('nav_terminal')),
          actions: [_menuButton(sshKey: true)],
        );
    }
  }

  Widget _buildBody() {
    if (_tab == 3) return TerminalTab(systems: _systems);
    if (_tab == 2) return const LinksTab();
    if (_tab == 1) return InfraTab(systems: _systems);
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    if (_isOffline) return _buildOfflineWidget();
    if (_error != null) return _buildErrorWidget();
    return RefreshIndicator(
      onRefresh: _refresh,
      child: OverviewTab(
        systems: _visibleSystems,
        allSystems: _systems,
        selected: switch (_statusFilter) {
          StatusFilter.up => 'up',
          StatusFilter.down => 'down',
          StatusFilter.paused => 'paused',
          StatusFilter.all => null,
        },
        summary: _buildTrafficLines(context),
        attention: AttentionCard(
          systems: _systems,
          onOpenInfra: (tab) {
            InfraTab.openView.value = tab;
            _selectTab(1);
          },
          onOpenSystem: _openSystem,
        ),
        onTileTap: (status) {
          final wanted = switch (status) {
            'up' => StatusFilter.up,
            'down' => StatusFilter.down,
            'paused' => StatusFilter.paused,
            _ => StatusFilter.all,
          };
          setState(() {
            _statusFilter = _statusFilter == wanted ? StatusFilter.all : wanted;
          });
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _buildAppBar(),
      body: Column(
        children: [
          if (_hubDown && !_isOffline) _awayBanner(),
          Expanded(child: _buildBody()),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _selectTab,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.space_dashboard_outlined),
            selectedIcon: const Icon(Icons.space_dashboard),
            label: tr('nav_overview'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.insights_outlined),
            selectedIcon: const Icon(Icons.insights),
            label: tr('nav_infra'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.link_outlined),
            selectedIcon: const Icon(Icons.link),
            label: tr('nav_links'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.terminal_outlined),
            selectedIcon: const Icon(Icons.terminal),
            label: tr('nav_terminal'),
          ),
        ],
      ),
    );
  }
}

/// Human readable text for an `alerts_history` entry. Except for network
/// monitors (actual loss), `value` is the configured threshold.
String describeHubAlert(HubAlertEvent e) {
  final v = e.value;
  final name = e.name;
  String value;
  switch (name) {
    case 'CPU':
    case 'Memory':
    case 'Disk':
    case 'GPU':
    case 'CPUIOWait':
    case 'CPUSteal':
      value = '> ${formatPercent(v)}';
    case 'Battery':
      value = '< ${formatPercent(v)}';
    case 'NetworkMonitorLoss':
      value = formatPercent(v);
    case 'Temperature':
      value = '> ${formatTemp(v)}';
    case 'Bandwidth':
      value = '> ${v.toStringAsFixed(2)} MB/s';
    case 'LoadAvg1':
    case 'LoadAvg5':
    case 'LoadAvg15':
      value = '> ${v.toStringAsFixed(2)}';
    default:
      value = '';
  }
  final key = 'alert_name_$name';
  var label = key.tr();
  if (label == key) label = name;
  if (e.monitorName.isNotEmpty) label = '$label · ${e.monitorName}';
  if (value.isEmpty) return label;
  return name == 'NetworkMonitorLoss' ? '$label: $value' : '$label $value';
}

class SystemCard extends StatelessWidget {
  final System system;
  final bool isDetailed;
  final List<double>? cumulativeTraffic; // [sent, recv]

  const SystemCard({
    super.key,
    required this.system,
    this.isDetailed = false,
    this.cumulativeTraffic,
  });

  void _open(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SystemDetailScreen(system: system)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final inactive = !system.isUp;
    return Opacity(
      opacity: system.isPaused ? 0.6 : 1,
      child: Card(
        margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
        elevation: 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _open(context),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(context),
                if (inactive && system.hasNoData)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'status_${system.status}_hint'.tr(),
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.outline,
                      ),
                    ),
                  )
                else if (isDetailed)
                  ..._buildDetailed(context)
                else
                  ..._buildSimple(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final failedServices = system.services.length >= 2
        ? system.services[1]
        : 0;
    return Row(
      children: [
        osIcon(system.os),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                system.name,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
                overflow: TextOverflow.ellipsis,
              ),
              if (!isDetailed)
                Text(
                  system.host,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.outline,
                    fontSize: 12,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
        if (failedServices > 0) ...[
          Pill(
            text: '$failedServices',
            color: Colors.red,
            icon: Icons.miscellaneous_services,
          ),
          const SizedBox(width: 6),
        ],
        if (system.pendingUpdates.isNotEmpty && system.pendingUpdates[0] > 0) ...[
          Pill(
            text: '${system.pendingUpdates[0]}',
            color: Colors.orange,
            icon: Icons.system_update_alt,
          ),
          const SizedBox(width: 6),
        ],
        StatusBadge(status: system.status),
      ],
    );
  }

  List<Widget> _buildSimple(BuildContext context) {
    final temp = system.temperature;
    final gpu = system.gpuPercent;
    return [
      const Divider(height: 24),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _stat(tr('cpu'), formatPercent(system.cpuPercent), Icons.memory,
              usageColor(system.cpuPercent)),
          _stat(tr('ram'), formatPercent(system.memoryPercent), Icons.storage,
              usageColor(system.memoryPercent)),
          _stat(tr('disk'), formatPercent(system.diskPercent),
              Icons.donut_large, usageColor(system.diskPercent)),
          if (gpu != null)
            _stat('GPU', formatPercent(gpu), Icons.videogame_asset_outlined,
                usageColor(gpu)),
          if (temp != null)
            _stat(tr('temp_short'), '${temp.toStringAsFixed(0)}°',
                Icons.thermostat, tempColor(temp)),
        ],
      ),
    ];
  }

  Widget _stat(String label, String value, IconData icon, Color color) {
    return Column(
      children: [
        Icon(icon, color: color, size: 22),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey)),
      ],
    );
  }

  List<Widget> _buildDetailed(BuildContext context) {
    final la = system.loadAvg;
    final services = system.services;
    final battery = system.battery;
    String traffic = '-';
    if (cumulativeTraffic != null && cumulativeTraffic!.length >= 2) {
      traffic =
          '↑${formatBytes(cumulativeTraffic![0])} / ↓${formatBytes(cumulativeTraffic![1])}';
    }

    return [
      const SizedBox(height: 14),
      UsageBar(label: 'CPU', percent: system.cpuPercent, icon: Icons.memory),
      const SizedBox(height: 8),
      UsageBar(
        label: tr('ram'),
        percent: system.memoryPercent,
        icon: Icons.storage,
      ),
      const SizedBox(height: 8),
      UsageBar(
        label: system.rootDiskName ?? tr('disk'),
        percent: system.diskPercent,
        icon: Icons.donut_large,
      ),
      for (final e in system.extraFs.entries) ...[
        const SizedBox(height: 8),
        UsageBar(label: e.key, percent: e.value, icon: Icons.donut_large),
      ],
      if (system.gpuPercent != null) ...[
        const SizedBox(height: 8),
        UsageBar(
          label: 'GPU',
          percent: system.gpuPercent!,
          icon: Icons.videogame_asset_outlined,
        ),
      ],
      const SizedBox(height: 12),
      if (la.isNotEmpty)
        _infoRow(
          Icons.speed,
          tr('load'),
          la.map((v) => v.toStringAsFixed(2)).join(' '),
        ),
      _infoRow(Icons.network_check, tr('network'), formatBytesRate(system.bandwidth)),
      if (cumulativeTraffic != null)
        _infoRow(Icons.data_usage, tr('traffic'), traffic),
      if (system.temperature != null)
        _infoRow(Icons.thermostat, tr('temperature'), formatTemp(system.temperature)),
      if (battery != null)
        _infoRow(
          Icons.battery_std,
          tr('battery'),
          '${battery.$1}% · ${tr('battery_${battery.$2.name}')}',
        ),
      _infoRow(Icons.schedule, tr('uptime'), formatUptime(system.uptime)),
      if (services.length >= 2 && services[0] > 0)
        _infoRow(
          Icons.miscellaneous_services,
          tr('services'),
          '${services[0]} (${tr('failed')}: ${services[1]})',
        ),
      if (system.agentVersion != null)
        _infoRow(Icons.sell_outlined, tr('agent_version'), system.agentVersion!),
    ];
  }

  Widget _infoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Icon(icon, size: 16, color: Colors.grey),
          const SizedBox(width: 8),
          Text('$label: ', style: const TextStyle(color: Colors.grey)),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.bold),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
