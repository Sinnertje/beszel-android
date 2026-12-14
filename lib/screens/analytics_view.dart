import 'package:beszel_pro/models/stats.dart';
import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/services/beszel_api.dart';
import 'package:beszel_pro/utils/format.dart';
import 'package:beszel_pro/widgets/common.dart';
import 'package:beszel_pro/widgets/time_series_chart.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Averages over all servers: summary tiles plus resource and traffic trends.
class AnalyticsView extends StatefulWidget {
  final List<System> systems;

  const AnalyticsView({super.key, required this.systems});

  @override
  State<AnalyticsView> createState() => _AnalyticsViewState();
}

class _Bucket {
  final DateTime time;
  final double cpu;
  final double ram;
  final double net;

  _Bucket(this.time, this.cpu, this.ram, this.net);
}

class _AnalyticsViewState extends State<AnalyticsView> {
  static const _ranges = [
    ChartRange.hour,
    ChartRange.halfDay,
    ChartRange.day,
    ChartRange.week,
    ChartRange.month,
  ];

  final _api = BeszelApi();
  ChartRange _range = ChartRange.halfDay;
  List<_Bucket> _buckets = [];
  bool _loading = true;
  String? _error;
  int _request = 0;

  List<System> get _active => widget.systems.where((s) => !s.isPaused).toList();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final lists = await Future.wait([
        for (final s in _active) _api.fetchStats(s.id, _range),
      ]);
      final step = _range.expectedInterval.inMilliseconds;
      // bucket -> system index -> points
      final map = <int, Map<int, List<StatsPoint>>>{};
      for (var i = 0; i < lists.length; i++) {
        for (final p in lists[i]) {
          final key = p.time.millisecondsSinceEpoch ~/ step;
          map.putIfAbsent(key, () => {}).putIfAbsent(i, () => []).add(p);
        }
      }
      final keys = map.keys.toList()..sort();
      final out = <_Bucket>[];
      for (final k in keys) {
        final perSystem = map[k]!.values.toList();
        double cpu = 0, ram = 0, net = 0;
        for (final pts in perSystem) {
          cpu += pts.map((p) => p.cpu).reduce((a, b) => a + b) / pts.length;
          ram +=
              pts.map((p) => p.memPercent).reduce((a, b) => a + b) /
              pts.length;
          net +=
              pts.map((p) {
                final n = p.network;
                return n.length >= 2 ? n[0] + n[1] : 0.0;
              }).reduce((a, b) => a + b) /
              pts.length;
        }
        out.add(
          _Bucket(
            DateTime.fromMillisecondsSinceEpoch(k * step),
            cpu / perSystem.length,
            ram / perSystem.length,
            net,
          ),
        );
      }
      if (!mounted || request != _request) return;
      setState(() => _buckets = out);
    } catch (e) {
      if (mounted && request == _request) setState(() => _error = '$e');
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  void _setRange(ChartRange r) {
    if (r == _range) return;
    setState(() {
      _range = r;
      _buckets = [];
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final systems = widget.systems;
    final up = systems.where((s) => s.isUp).toList();
    final avgCpu = up.isEmpty
        ? 0.0
        : up.map((s) => s.cpuPercent).reduce((a, b) => a + b) / up.length;
    final avgRam = up.isEmpty
        ? 0.0
        : up.map((s) => s.memoryPercent).reduce((a, b) => a + b) / up.length;
    final net = up.fold<double>(0, (a, s) => a + s.bandwidth);

    final cpuSeries = ChartSeries(
      label: tr('cpu'),
      color: Colors.blue,
      points: [for (final b in _buckets) (b.time, b.cpu)],
    );
    final ramSeries = ChartSeries(
      label: tr('ram'),
      color: Colors.orange,
      points: [for (final b in _buckets) (b.time, b.ram)],
    );
    final netSeries = ChartSeries(
      label: tr('network'),
      color: Colors.teal,
      points: [for (final b in _buckets) (b.time, b.net)],
    );

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        children: [
          SizedBox(
            height: 40,
            child: Row(
              children: [
                Expanded(
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final r in _ranges)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            showCheckmark: false,
                            label: Text('range_${r.label}'.tr()),
                            selected: _range == r,
                            onSelected: (_) => _setRange(r),
                          ),
                        ),
                    ],
                  ),
                ),
                if (_loading)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            ),
          SectionCard(
            title: tr('analytics'),
            icon: Icons.analytics_outlined,
            subtitle:
                '${tr('avg_cpu')} ${formatPercent(avgCpu)} · ${tr('avg_ram')} ${formatPercent(avgRam)}',
            child: Row(
              children: [
                _stat(
                  context,
                  '${up.length}/${systems.length}',
                  tr('online'),
                  Colors.green,
                ),
                _stat(context, formatPercent(avgCpu), tr('avg_cpu'), Colors.blue),
                _stat(
                  context,
                  formatPercent(avgRam),
                  tr('avg_ram'),
                  Colors.orange,
                ),
                _stat(context, formatBytesRate(net), tr('network'), Colors.teal),
              ],
            ),
          ),
          SectionCard(
            title: tr('resource_trends'),
            icon: Icons.show_chart,
            subtitle: '${_active.length} ${tr('analytics_servers')}',
            child: TimeSeriesChart(
              series: [cpuSeries, ramSeries],
              range: _range,
              formatValue: formatPercent,
              maxY: 100,
            ),
          ),
          SectionCard(
            title: tr('network_traffic'),
            icon: Icons.swap_vert,
            subtitle: '${_active.length} ${tr('analytics_servers')}',
            child: TimeSeriesChart(
              series: [netSeries],
              range: _range,
              formatValue: formatBytesRate,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              tr('analytics_hint'),
              style: TextStyle(fontSize: 11, color: scheme.outline),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stat(BuildContext context, String value, String label, Color color) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: color,
            ),
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              color: Theme.of(context).colorScheme.outline,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
