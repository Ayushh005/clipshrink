import 'dart:io';

import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:video_compress/video_compress.dart';

import '../models/video_item.dart';

/// Handles picking videos, compressing them, preserving original timestamps
/// and metadata snapshots, and saving results back to the device gallery.
class VideoCompressionService {
  VideoCompressionService({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  /// Subscribes to compression progress updates from 0 to 100.
  Subscription subscribeProgress(void Function(double progress) onProgress) =>
      VideoCompress.compressProgress$.subscribe(onProgress);

  /// Opens the gallery to select one or more videos and captures their
  /// original file timestamps and media metadata before any processing.
  Future<List<VideoItem>> pickVideos() async {
    final pickedFiles = await _picker.pickMultipleMedia();
    final items = <VideoItem>[];

    for (final xFile in pickedFiles) {
      final path = xFile.path;
      if (!_isVideoPath(path)) continue;

      final file = File(path);
      if (!await file.exists()) continue;

      final stat = await file.stat();
      final mediaInfo = await VideoCompress.getMediaInfo(path);

      items.add(
        VideoItem(
          id: '${DateTime.now().microsecondsSinceEpoch}_${items.length}',
          sourcePath: path,
          fileName: p.basename(path),
          originalSizeBytes: stat.size,
          metadata: VideoMetadata(
            lastModified: stat.modified,
            durationMs: mediaInfo.duration,
            width: mediaInfo.width,
            height: mediaInfo.height,
            orientation: mediaInfo.orientation,
            title: mediaInfo.title,
            author: mediaInfo.author,
          ),
        ),
      );
    }

    return items;
  }

  /// Compresses [item] using [preset] and reapplies the original file's
  /// `lastModified` timestamp to the compressed output so ordering stays intact.
  Future<void> compress(
    VideoItem item,
    CompressionPreset preset,
  ) async {
    item.status = VideoJobStatus.compressing;
    item.progress = 0;
    item.errorMessage = null;

    try {
      final mediaInfo = await VideoCompress.compressVideo(
        item.sourcePath,
        quality: preset.quality,
        deleteOrigin: false,
        includeAudio: true,
      );

      final outputPath = mediaInfo?.file?.path;
      if (outputPath == null) {
        throw Exception('Compression returned no output file.');
      }

      final outputFile = File(outputPath);

      // Reapply the original file modification timestamp so chronological
      // ordering matches the source video.
      var timestampRestored = false;
      try {
        await outputFile.setLastModified(item.metadata.lastModified);
        timestampRestored = true;
      } catch (_) {
        // Some sandboxed/scoped storage locations may reject mtime changes.
        timestampRestored = false;
      }

      final compressedSize = await outputFile.length();
      item.compressedPath = outputPath;
      item.compressedSizeBytes = compressedSize;
      item.timestampPreserved = timestampRestored;
      item.progress = 100;
      item.status = VideoJobStatus.done;
    } catch (e) {
      item.status = VideoJobStatus.error;
      item.errorMessage = e.toString();
      rethrow;
    }
  }

  /// Saves a compressed video back to the device gallery inside a dedicated
  /// "ClipShrink" album.
  Future<void> saveToGallery(VideoItem item) async {
    final outputPath = item.compressedPath;
    if (outputPath == null) {
      throw Exception('Video has not been compressed yet.');
    }

    final hasAccess = await Gal.hasPermission(toAlbum: true);
    if (!hasAccess) {
      final granted = await Gal.requestPermission(toAlbum: true);
      if (!granted) {
        throw Exception('Gallery permission was denied.');
      }
    }

    await Gal.putVideo(outputPath, album: 'ClipShrink');
    item.status = VideoJobStatus.saved;
  }

  Future<void> cancel() => VideoCompress.cancelCompression();

  Future<void> clearCache() => VideoCompress.deleteAllCache();

  bool _isVideoPath(String path) {
    final ext = p.extension(path).toLowerCase();
    return const {
      '.mp4',
      '.mov',
      '.m4v',
      '.avi',
      '.mkv',
      '.webm',
      '.3gp',
    }.contains(ext);
  }
}
