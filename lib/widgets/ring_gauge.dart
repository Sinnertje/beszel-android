import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A thin ring that fills up to [percent] (0-100) with a value in the middle
/// and a small caption underneath.
class RingGauge extends StatelessWidget {
  final double percent;
  final String label;
  final Color color;
  final double size;
  final double strokeWidth;

  /// Text in the middle; defaults to the rounded percentage.
  final String? centerText;

  /// Optional tap action (for example: open the matching tab).
  final VoidCallback? onTap;

  const RingGauge({
    super.key,
    required this.percent,
    required this.label,
    required this.color,
    this.size = 58,
    this.strokeWidth = 6,
    this.centerText,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final p = percent.isNaN ? 0.0 : math.min(100.0, math.max(0.0, percent));
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _RingPainter(
              fraction: p / 100,
              color: color,
              track: scheme.outlineVariant,
              strokeWidth: strokeWidth,
            ),
            child: Center(
              child: Text(
                centerText ?? '${p.round()}%',
                style: TextStyle(
                  fontSize: size * 0.24,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(fontSize: 11, color: scheme.outline),
        ),
      ],
    );
    if (onTap == null) return body;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.all(4), child: body),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double fraction;
  final Color color;
  final Color track;
  final double strokeWidth;

  _RingPainter({
    required this.fraction,
    required this.color,
    required this.track,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(strokeWidth / 2);
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = track;
    canvas.drawArc(rect, 0, 2 * math.pi, false, trackPaint);
    if (fraction <= 0) return;
    final fill = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * fraction, false, fill);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction ||
      old.color != color ||
      old.track != track ||
      old.strokeWidth != strokeWidth;
}
