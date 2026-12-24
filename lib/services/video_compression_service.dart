import 'dart:io';

import 'package:flutter/services.dart';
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

  static const MethodChannel _mediaChannel =
      MethodChannel('com.clipshrink.clipshrink/media');

  final ImagePicker _picker;

  /// Subscribes to compression progress updates from 0 to 100.
  Subscription subscribeProgress(void Function(double progress) onProgress) =>
      VideoCompress.compressProgress$.subscribe(onProgress);

  /// Opens the gallery **videos-only** picker so photos and videos never mix,
  /// and captures original file timestamps and metadata before compression.
  Future<List<VideoItem>> pickVideos() async {
    final xFile = await _picker.pickVideo(source: ImageSource.gallery);
    if (xFile == null) return [];

    final path = xFile.path;
    if (!_isVideoPath(path)) return [];

    final file = File(path);
    if (!await file.exists()) return [];

    final stat = await file.stat();
    final mediaInfo = await VideoCompress.getMediaInfo(path);

    return [
      VideoItem(
        id: '${DateTime.now().microsecondsSinceEpoch}',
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
    ];
  }

  /// Opens the gallery **photos-only** picker.
  Future<List<XFile>> pickPhotos() async {
    return _picker.pickMultiImage();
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

    if (Platform.isAndroid) {
      final baseName = p.basenameWithoutExtension(item.fileName);
      final displayName = '${baseName}_compressed.mp4';
      await _mediaChannel.invokeMethod<String>('saveVideoWithDate', {
        'path': outputPath,
        'dateTakenMs': item.metadata.lastModified.millisecondsSinceEpoch,
        'displayName': displayName,
      });
    } else {
      await Gal.putVideo(outputPath, album: 'ClipShrink');
    }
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
