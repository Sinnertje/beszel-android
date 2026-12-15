import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/screens/system_detail_screen.dart';
import 'package:beszel_pro/services/favorites_service.dart';
import 'package:beszel_pro/utils/format.dart';
import 'package:beszel_pro/widgets/common.dart';
import 'package:beszel_pro/widgets/ring_gauge.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Home tab: three status tiles and a compact card with rings per server.
class OverviewTab extends StatelessWidget {
  final List<System> systems;

  /// Called with `up`, `down` or `paused` when a status tile is tapped.
  final void Function(String status) onTileTap;

  const OverviewTab({
    super.key,
    required this.systems,
    required this.onTileTap,
  });

  @override
  Widget build(BuildContext context) {
    final up = systems.where((s) => s.isUp).length;
    final paused = systems.where((s) => s.isPaused).length;
    final down = systems.where((s) => s.isDown).length;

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
        const SizedBox(height: 16),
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
            border: Border.all(color: scheme.outlineVariant),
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
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => SystemDetailScreen(system: s)),
          ),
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
                      ),
                      RingGauge(
                        percent: s.memoryPercent,
                        label: tr('ram'),
                        color: usageColor(s.memoryPercent),
                      ),
                      RingGauge(
                        percent: s.diskPercent,
                        label: tr('disk'),
                        color: usageColor(s.diskPercent),
                      ),
                      if (gpu != null)
                        RingGauge(
                          percent: gpu,
                          label: 'GPU',
                          color: usageColor(gpu),
                        ),
                      if (temp != null)
                        RingGauge(
                          percent: temp,
                          centerText: '${temp.round()}°',
                          label: tr('temp_short'),
                          color: tempColor(temp),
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
                        ),
                      _mini(
                        context,
                        Icons.network_check,
                        formatBytesRate(s.bandwidth),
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

  Widget _mini(BuildContext context, IconData icon, String text) {
    final color = Theme.of(context).colorScheme.outline;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Text(text, style: const TextStyle(fontSize: 12)),
      ],
    );
  }
}
