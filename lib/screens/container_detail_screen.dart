import 'package:beszel_pro/models/records.dart';
import 'package:beszel_pro/models/stats.dart';
import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/services/beszel_api.dart';
import 'package:beszel_pro/services/container_actions.dart';
import 'package:beszel_pro/utils/format.dart';
import 'package:beszel_pro/widgets/common.dart';
import 'package:beszel_pro/widgets/ring_gauge.dart';
import 'package:beszel_pro/widgets/time_series_chart.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// One container: rings, time range buttons, charts, details and logs.
class ContainerDetailScreen extends StatefulWidget {
  final System system;
  final ContainerInfo container;

  const ContainerDetailScreen({
    super.key,
    required this.system,
    required this.container,
  });

  @override
  State<ContainerDetailScreen> createState() => _ContainerDetailScreenState();
}

class _ContainerDetailScreenState extends State<ContainerDetailScreen> {
  final _api = BeszelApi();

  late ContainerInfo _c = widget.container;
  ChartRange _range = ChartRange.hour;
  List<(DateTime, Map<String, dynamic>)> _points = [];
  bool _loading = true;
  String? _error;
  bool _showLogs = false;
  Future<String>? _logs;
  final _logSearch = TextEditingController();
  String _logQuery = '';
  bool _logErrorsOnly = false;
  int _request = 0;

  static const _ranges = [
    ChartRange.hour,
    ChartRange.halfDay,
    ChartRange.day,
    ChartRange.week,
    ChartRange.month,
  ];

  @override
  void dispose() {
    _logSearch.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await _api.fetchContainerStats(widget.system.id, _range);
      final out = <(DateTime, Map<String, dynamic>)>[];
      for (final (time, list) in raw) {
        for (final m in list) {
          if (m['n'] == _c.name) {
            out.add((time, m));
            break;
          }
        }
      }
      if (!mounted || request != _request) return;
      setState(() => _points = out);
    } catch (e) {
      if (mounted && request == _request) setState(() => _error = e.toString());
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _restart() async {
    final ok = await ContainerActions.restart(context, widget.system, _c.name);
    if (ok && mounted) _reload();
  }

  Future<void> _reload() async {
    try {
      final list = await _api.fetchContainers(widget.system.id);
      for (final c in list) {
        if (c.id == _c.id) {
          if (mounted) setState(() => _c = c);
          break;
        }
      }
    } catch (_) {}
    await _loadHistory();
    if (_showLogs) {
      setState(() => _logs = _api.containerLogs(widget.system.id, _c.id));
    }
  }

  void _setRange(ChartRange r) {
    if (r == _range) return;
    setState(() {
      _range = r;
      _points = [];
    });
    _loadHistory();
  }

  void _toggleLogs(bool logs) {
    setState(() {
      _showLogs = logs;
      if (logs) _logs ??= _api.containerLogs(widget.system.id, _c.id);
    });
  }

  double? _net(Map<String, dynamic> m) {
    final b = asDoubleList(m['b']);
    if (b.length >= 2) return b[0] + b[1];
    if (m['ns'] != null || m['nr'] != null) {
      return (toDouble(m['ns']) + toDouble(m['nr'])) * 1024 * 1024;
    }
    return null;
  }

  Color get _healthColor {
    if (!_c.isRunning) return Colors.grey;
    switch (_c.health) {
      case 3:
        return Colors.red;
      case 1:
        return Colors.amber;
      default:
        return Colors.green;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(_c.name, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            icon: const Icon(Icons.restart_alt),
            tooltip: tr('restart_do'),
            onPressed: _restart,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Pill(
                  text: _c.isRunning ? tr('c_running') : tr('c_stopped'),
                  color: _healthColor,
                  icon: Icons.circle,
                ),
                if (_c.health == 3)
                  Pill(text: tr('unhealthy'), color: Colors.red),
                if (_c.updatable)
                  Pill(
                    text: tr('update_available'),
                    color: Colors.blue,
                    icon: Icons.upgrade,
                  ),
              ],
            ),
            if (_c.image.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _c.image,
                  style: TextStyle(color: scheme.outline, fontSize: 13),
                ),
              ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RingGauge(
                  percent: _c.cpu,
                  label: tr('cpu'),
                  color: usageColor(_c.cpu),
                  size: 76,
                  strokeWidth: 7,
                  centerText: formatPercent(_c.cpu, decimals: 1),
                ),
                _iconCell(Icons.memory, formatMB(_c.memory), tr('memory')),
                _iconCell(
                  Icons.swap_vert,
                  formatBytesRate(_c.net),
                  tr('network'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: false, label: Text(tr('details'))),
                  ButtonSegment(value: true, label: Text(tr('logs'))),
                ],
                selected: {_showLogs},
                onSelectionChanged: (v) => _toggleLogs(v.first),
              ),
            ),
            const SizedBox(height: 12),
            if (_showLogs) _logsView() else ..._detailsView(),
          ],
        ),
      ),
    );
  }

  Widget _iconCell(IconData icon, String value, String label) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: scheme.surfaceContainerHigh,
          ),
          child: Icon(icon, color: scheme.primary),
        ),
        const SizedBox(height: 6),
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        ),
        Text(label, style: TextStyle(fontSize: 11, color: scheme.outline)),
      ],
    );
  }

  List<Widget> _detailsView() {
    final system = widget.system;
    final cpu = ChartSeries(
      label: tr('cpu'),
      color: Colors.blue,
      points: [for (final (t, m) in _points) (t, toDoubleOrNull(m['c']))],
    );
    var cpuMax = 0.0;
    for (final (_, m) in _points) {
      final v = toDoubleOrNull(m['c']);
      if (v != null && v > cpuMax) cpuMax = v;
    }
    final cpuTop = cpuMax * 1.15 < 5.0 ? 5.0 : cpuMax * 1.15;
    final mem = ChartSeries(
      label: tr('memory'),
      color: Colors.orange,
      points: [for (final (t, m) in _points) (t, toDoubleOrNull(m['m']))],
    );
    final net = ChartSeries(
      label: tr('network'),
      color: Colors.teal,
      points: [for (final (t, m) in _points) (t, _net(m))],
    );
    return [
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
        title: tr('cpu'),
        icon: Icons.memory,
        child: TimeSeriesChart(
          series: [cpu],
          range: _range,
          formatValue: (v) => formatPercent(v, decimals: 2),
          maxY: cpuTop,
        ),
      ),
      SectionCard(
        title: tr('memory'),
        icon: Icons.storage,
        child: TimeSeriesChart(
          series: [mem],
          range: _range,
          formatValue: formatMB,
        ),
      ),
      SectionCard(
        title: tr('network'),
        icon: Icons.swap_vert,
        child: TimeSeriesChart(
          series: [net],
          range: _range,
          formatValue: formatBytesRate,
        ),
      ),
      SectionCard(
        title: tr('c_details'),
        icon: Icons.info_outline,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            KeyValueGrid(
              items: [
                (tr('status'), _c.status),
                (tr('network'), formatBytesRate(_c.net)),
                if (_c.ports.isNotEmpty) (tr('c_ports'), _c.ports),
                (tr('c_image'), _c.image),
                (tr('c_system'), system.name),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.data_object),
              label: Text(tr('c_full_info')),
              onPressed: () => showTextSheet(
                context,
                title: _c.name,
                load: () => _api.containerInfo(system.id, _c.id),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  static final _errorWords = RegExp(
    r'error|fail|fatal|exception|panic|critical|warn',
    caseSensitive: false,
  );

  /// Logs with a search box. Only lines with the search text are shown, and the
  /// "Errors" chip keeps only lines that look like errors or warnings.
  Widget _logsView() {
    return FutureBuilder<String>(
      future: _logs,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        if (snap.hasError) {
          return Text(
            '${snap.error}',
            style: const TextStyle(color: Colors.red),
          );
        }
        final text = snap.data ?? '';
        final all = text.split('\n');
        final q = _logQuery.trim().toLowerCase();
        final filtering = q.isNotEmpty || _logErrorsOnly;
        final lines = !filtering
            ? all
            : all.where((l) {
                if (_logErrorsOnly && !_errorWords.hasMatch(l)) return false;
                if (q.isNotEmpty && !l.toLowerCase().contains(q)) return false;
                return true;
              }).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _logSearch,
              autocorrect: false,
              decoration: InputDecoration(
                hintText: tr('logs_search'),
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _logQuery.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _logSearch.clear();
                          setState(() => _logQuery = '');
                        },
                      ),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _logQuery = v),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                FilterChip(
                  label: Text(tr('logs_errors')),
                  selected: _logErrorsOnly,
                  showCheckmark: false,
                  onSelected: (v) => setState(() => _logErrorsOnly = v),
                ),
                const SizedBox(width: 12),
                if (filtering)
                  Text(
                    tr('logs_matches', args: ['${lines.length}']),
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.outline,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Card(
              elevation: 0,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: double.infinity,
                  child: lines.isEmpty || text.isEmpty
                      ? Text(filtering ? tr('logs_none') : '-')
                      : SelectableText.rich(
                          TextSpan(
                            children: _highlight(lines.join('\n'), q),
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                            ),
                          ),
                        ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Splits [text] so that every occurrence of [q] gets a yellow background.
  List<TextSpan> _highlight(String text, String q) {
    if (q.isEmpty) return [TextSpan(text: text)];
    final lower = text.toLowerCase();
    final spans = <TextSpan>[];
    var i = 0;
    while (true) {
      final j = lower.indexOf(q, i);
      if (j < 0) {
        spans.add(TextSpan(text: text.substring(i)));
        break;
      }
      if (j > i) spans.add(TextSpan(text: text.substring(i, j)));
      spans.add(
        TextSpan(
          text: text.substring(j, j + q.length),
          style: const TextStyle(
            backgroundColor: Color(0x66FFD54F),
            color: Colors.white,
          ),
        ),
      );
      i = j + q.length;
    }
    return spans;
  }
}
