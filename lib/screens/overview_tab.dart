import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/screens/system_detail_screen.dart';
import 'package:beszel_pro/services/favorites_service.dart';
import 'package:beszel_pro/services/power_actions.dart';
import 'package:beszel_pro/utils/format.dart';
import 'package:beszel_pro/widgets/common.dart';
import 'package:beszel_pro/widgets/ring_gauge.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Home tab: three status tiles (they filter the list) and a card with rings per server.
class OverviewTab extends StatelessWidget {
  /// The servers to list (already filtered and sorted).
  final List<System> systems;

  /// All servers, for the numbers on the tiles.
  final List<System> allSystems;

  /// `up`, `down` or `paused` when that tile is the active filter.
  final String? selected;

  /// Lines under the tiles (bandwidth, traffic).
  final Widget? summary;

  /// The "attention" card between the tiles and the list.
  final Widget? attention;

  /// Called with `up`, `down` or `paused` when a status tile is tapped.
  final void Function(String status) onTileTap;

  const OverviewTab({
    super.key,
    required this.systems,
    required this.allSystems,
    required this.selected,
    required this.onTileTap,
    this.summary,
    this.attention,
  });

  @override
  Widget build(BuildContext context) {
    final up = allSystems.where((s) => s.isUp).length;
    final paused = allSystems.where((s) => s.isPaused).length;
    final down = allSystems.where((s) => s.isDown).length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        Row(
          children: [
            _tile(context, tr('online'), up, Colors.green, 'up'),
            const SizedBox(width: 10),
            _tile(context, tr('status_paused'), paused, Colors.blueGrey, 'paused'),
            const SizedBox(width: 10),
            _tile(context, tr('offline'), down, Colors.red, 'down'),
          ],
        ),
        const SizedBox(height: 12),
        if (attention != null) attention!,
        if (summary != null) summary!,
        if (systems.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 80),
            child: Center(child: Text(tr('no_systems'))),
          )
        else
          for (final s in systems) ServerCard(system: s),
      ],
    );
  }

  Widget _tile(
    BuildContext context,
    String label,
    int value,
    Color color,
    String status,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => onTileTap(status),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected == status ? color : scheme.outlineVariant,
              width: selected == status ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      label.toUpperCase(),
                      style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 0.6,
                        color: scheme.outline,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '$value',
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ServerCard extends StatelessWidget {
  final System system;

  const ServerCard({super.key, required this.system});

  void open(BuildContext context, [String? tab]) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SystemDetailScreen(system: system, initialTab: tab),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = system;
    final scheme = Theme.of(context).colorScheme;
    final inactive = !s.isUp;
    final temp = s.temperature;
    final gpu = s.gpuPercent;
    final la = s.loadAvg;

    return Opacity(
      opacity: s.isPaused ? 0.6 : 1,
      child: Card(
        margin: const EdgeInsets.only(bottom: 12),
        elevation: 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => open(context),
          onLongPress: () => PowerActions.show(context, system),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    osIcon(s.os),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.name,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            s.host,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.outline,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    ListenableBuilder(
                      listenable: FavoritesService(),
                      builder: (context, _) {
                        final fav = FavoritesService().isFavorite(s.id);
                        return IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          tooltip: tr('favorite'),
                          icon: Icon(
                            fav ? Icons.star : Icons.star_border,
                            size: 22,
                            color: fav ? Colors.amber : scheme.outline,
                          ),
                          onPressed: () => FavoritesService().toggle(s.id),
                        );
                      },
                    ),
                    const SizedBox(width: 8),
                    StatusBadge(status: s.status),
                  ],
                ),
                if (inactive && s.hasNoData)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      'status_${s.status}_hint'.tr(),
                      style: TextStyle(fontSize: 12, color: scheme.outline),
                    ),
                  )
                else ...[
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      RingGauge(
                        percent: s.cpuPercent,
                        label: tr('cpu'),
                        color: usageColor(s.cpuPercent),
                        onTap: () => open(context, 'cpu'),
                      ),
                      RingGauge(
                        percent: s.memoryPercent,
                        label: tr('ram'),
                        color: usageColor(s.memoryPercent),
                        onTap: () => open(context, 'memory'),
                      ),
                      RingGauge(
                        percent: s.diskPercent,
                        label: tr('disk'),
                        color: usageColor(s.diskPercent),
                        onTap: () => open(context, 'disk'),
                      ),
                      if (gpu != null)
                        RingGauge(
                          percent: gpu,
                          label: 'GPU',
                          color: usageColor(gpu),
                          onTap: () => open(context, 'gpu'),
                        ),
                      if (temp != null)
                        RingGauge(
                          percent: temp,
                          centerText: '${temp.round()}°',
                          label: tr('temp_short'),
                          color: tempColor(temp),
                          onTap: () => open(context, 'sensors'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 16,
                    runSpacing: 4,
                    children: [
                      if (la.isNotEmpty)
                        _mini(
                          context,
                          Icons.speed,
                          la.map((v) => v.toStringAsFixed(2)).join(' '),
                          onTap: () => open(context, 'cpu'),
                        ),
                      _mini(
                        context,
                        Icons.network_check,
                        formatBytesRate(s.bandwidth),
                        onTap: () => open(context, 'network'),
                      ),
                      _mini(context, Icons.schedule, formatUptime(s.uptime)),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _mini(
    BuildContext context,
    IconData icon,
    String text, {
    VoidCallback? onTap,
  }) {
    final color = Theme.of(context).colorScheme.outline;
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Text(text, style: const TextStyle(fontSize: 12)),
      ],
    );
    if (onTap == null) return row;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: row),
    );
  }
}
