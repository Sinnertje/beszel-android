import 'package:beszel_pro/models/stats.dart';

/// Simple straight-line forecast of how fast a disk fills up.
class DiskForecast {
  /// Current usage in percent.
  final double percentNow;

  /// Growth in percentage points per day (negative = shrinking).
  final double perDay;

  /// Days until 100%, or null when the disk is not filling up (or far away).
  final double? daysToFull;

  const DiskForecast(this.percentNow, this.perDay, this.daysToFull);
}

/// Fits a line through the disk usage of [points] (about 30 days of data).
/// Returns null when there is too little history to say anything.
DiskForecast? forecastDisk(List<StatsPoint> points) {
  final data = points.where((p) => p.diskPercent > 0).toList();
  if (data.length < 12) return null;
  final t0 = data.first.time;
  final spanDays = data.last.time.difference(t0).inMinutes / 1440.0;
  if (spanDays < 2) return null;

  final n = data.length;
  var sumX = 0.0, sumY = 0.0, sumXY = 0.0, sumXX = 0.0;
  for (final p in data) {
    final x = p.time.difference(t0).inMinutes / 1440.0;
    final y = p.diskPercent;
    sumX += x;
    sumY += y;
    sumXY += x * y;
    sumXX += x * x;
  }
  final denom = n * sumXX - sumX * sumX;
  if (denom.abs() < 1e-9) return null;
  final slope = (n * sumXY - sumX * sumY) / denom;
  final now = data.last.diskPercent;

  // Less than 0.05 points per day is "stable" for our purpose.
  if (slope < 0.05) return DiskForecast(now, slope, null);
  final days = (100 - now) / slope;
  if (days > 1500) return DiskForecast(now, slope, null);
  return DiskForecast(now, slope, days < 0 ? 0 : days);
}
