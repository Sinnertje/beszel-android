import 'package:beszel_pro/models/stats.dart';
import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/services/beszel_api.dart';
import 'package:beszel_pro/utils/forecast.dart';
import 'package:beszel_pro/utils/format.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Per server: how many days until the disk is full, based on the last 30 days.
class DiskForecastList extends StatefulWidget {
  final List<System> systems;

  const DiskForecastList({super.key, required this.systems});

  @override
  State<DiskForecastList> createState() => _DiskForecastListState();
}

class _DiskForecastListState extends State<DiskForecastList> {
  final _api = BeszelApi();
  final Map<String, DiskForecast?> _results = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    for (final s in widget.systems) {
      try {
        final points = await _api.fetchStats(s.id, ChartRange.month);
        _results[s.id] = forecastDisk(points);
      } catch (_) {
        _results[s.id] = null;
      }
      if (!mounted) return;
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.only(bottom: 16),
        child: LinearProgressIndicator(),
      );
    }
    final rows = <Widget>[];
    for (final s in widget.systems) {
      final f = _results[s.id];
      if (f == null) continue;
      final days = f.daysToFull;
      final String text;
      Color color = scheme.outline;
      if (days == null) {
        text = tr('forecast_stable');
      } else {
        final d = days.round();
        text = tr('forecast_full_in', args: ['$d']);
        color = d <= 30 ? Colors.red : (d <= 90 ? Colors.orange : scheme.outline);
      }
      rows.add(
        ListTile(
          leading: Icon(Icons.trending_up, color: color),
          title: Text(s.name),
          subtitle: Text(text, style: TextStyle(color: color)),
          trailing: Text(formatPercent(f.percentNow, decimals: 0)),
        ),
      );
    }
    if (rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 16),
        child: Text(
          tr('forecast_none'),
          style: TextStyle(color: scheme.outline),
        ),
      );
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      elevation: 0,
      child: Column(children: rows),
    );
  }
}
