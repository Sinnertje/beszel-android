import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/screens/system_detail_screen.dart';
import 'package:beszel_pro/utils/format.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Infrastructure tab: global health, servers needing attention, top servers.
class InfraTab extends StatelessWidget {
  final List<System> systems;

  const InfraTab({super.key, required this.systems});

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

    final active = systems.where((s) => s.isUp).toList()
      ..sort((a, b) => b.cpuPercent.compareTo(a.cpuPercent));
    final top = active.take(5).toList();

    final healthy = total > 0 && attention.isEmpty;
    final healthColor = total == 0
        ? scheme.outline
        : (down > 0
            ? Colors.red
            : (attention.isNotEmpty ? Colors.orange : Colors.green));
    final pct = total == 0 ? 0 : ((up / total) * 100).round();

    return ListView(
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
        _section(context, tr('infra_top')),
        if (top.isEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              tr('no_systems'),
              style: TextStyle(color: scheme.outline),
            ),
          )
        else
          Card(
            elevation: 0,
            child: Column(
              children: [
                for (final s in top) _topRow(context, s),
              ],
            ),
          ),
      ],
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

  Widget _topRow(BuildContext context, System s) {
    final color = usageColor(s.cpuPercent);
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
                  '${s.cpuPercent.toStringAsFixed(1)}%',
                  style: TextStyle(fontWeight: FontWeight.bold, color: color),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (s.cpuPercent / 100).clamp(0.0, 1.0),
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
