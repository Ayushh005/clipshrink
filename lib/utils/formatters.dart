import 'package:intl/intl.dart';

/// Formats a byte count into a human-readable string (e.g. `42.5 MB`).
String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unitIndex = 0;
  while (value >= 1024 && unitIndex < units.length - 1) {
    value /= 1024;
    unitIndex++;
  }
  final decimals = value >= 100 || unitIndex == 0 ? 0 : 1;
  return '${value.toStringAsFixed(decimals)} ${units[unitIndex]}';
}

/// Formats a duration in milliseconds into `m:ss` or `h:mm:ss`.
String formatDuration(double? durationMs) {
  if (durationMs == null || durationMs <= 0) return '--:--';
  final totalSeconds = (durationMs / 1000).round();
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final s = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    final m = minutes.toString().padLeft(2, '0');
    return '$hours:$m:$s';
  }
  return '$minutes:$s';
}

/// Formats a date/time concisely for metadata display.
String formatTimestamp(DateTime dateTime) {
  return DateFormat('MMM d, yyyy · h:mm a').format(dateTime);
}
