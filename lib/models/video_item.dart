import 'package:video_compress/video_compress.dart';

/// Compression presets mapped to [VideoQuality].
enum CompressionPreset {
  high(
    label: 'High',
    subtitle: 'Best detail · ~30–45% smaller',
    quality: VideoQuality.Res1280x720Quality,
  ),
  balanced(
    label: 'Balanced',
    subtitle: 'Recommended · ~50–65% smaller',
    quality: VideoQuality.MediumQuality,
  ),
  compact(
    label: 'Compact',
    subtitle: 'Smallest size · ~70–80% smaller',
    quality: VideoQuality.LowQuality,
  );

  const CompressionPreset({
    required this.label,
    required this.subtitle,
    required this.quality,
  });

  final String label;
  final String subtitle;
  final VideoQuality quality;
}

enum VideoJobStatus { idle, compressing, done, saved, error }

/// Snapshot of the original video's real MediaStore metadata captured before
/// copying to cache or compressing.
class VideoMetadata {
  const VideoMetadata({
    required this.lastModified,
    this.originalContentUri,
    this.dateTakenMs,
    this.dateModifiedSec,
    this.dateAddedSec,
    this.relativePath,
    this.durationMs,
    this.width,
    this.height,
    this.orientation,
    this.title,
    this.author,
  });

  final DateTime lastModified;
  final String? originalContentUri;
  final int? dateTakenMs;
  final int? dateModifiedSec;
  final int? dateAddedSec;
  final String? relativePath;
  final double? durationMs;
  final int? width;
  final int? height;
  final int? orientation;
  final String? title;
  final String? author;
}

/// Represents a single video queued for compression.
class VideoItem {
  VideoItem({
    required this.id,
    required this.sourcePath,
    required this.fileName,
    required this.originalSizeBytes,
    required this.metadata,
    this.compressedPath,
    this.compressedSizeBytes,
    this.status = VideoJobStatus.idle,
    this.progress = 0,
    this.errorMessage,
    this.timestampPreserved = false,
    this.originalDeleted = false,
  });

  final String id;
  final String sourcePath;
  final String fileName;
  final int originalSizeBytes;
  final VideoMetadata metadata;

  String? compressedPath;
  int? compressedSizeBytes;
  VideoJobStatus status;
  double progress;
  String? errorMessage;
  bool timestampPreserved;
  bool originalDeleted;

  int get savedBytes {
    if (compressedSizeBytes == null) return 0;
    final diff = originalSizeBytes - compressedSizeBytes!;
    return diff > 0 ? diff : 0;
  }

  double get savedPercent {
    if (originalSizeBytes <= 0 || compressedSizeBytes == null) return 0;
    return (savedBytes / originalSizeBytes) * 100;
  }
}
