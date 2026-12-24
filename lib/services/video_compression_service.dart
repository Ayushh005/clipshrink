import 'dart:io';

import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:video_compress/video_compress.dart';

import '../models/video_item.dart';

/// Handles picking videos with real Android MediaStore metadata, compressing
/// them, saving back in the exact same folder & date position, and optionally
/// deleting the original large video via Android's system confirmation dialog.
class VideoCompressionService {
  VideoCompressionService({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  static const MethodChannel _mediaChannel =
      MethodChannel('com.clipshrink.clipshrink/media');

  final ImagePicker _picker;

  /// Subscribes to compression progress updates from 0 to 100.
  Subscription subscribeProgress(void Function(double progress) onProgress) =>
      VideoCompress.compressProgress$.subscribe(onProgress);

  /// Opens the gallery **videos-only** picker. On Android, uses the native
  /// MediaStore picker so we read the TRUE original `DATE_TAKEN`,
  /// `DATE_MODIFIED`, `DATE_ADDED`, and `RELATIVE_PATH` before copying to cache.
  Future<List<VideoItem>> pickVideos() async {
    if (Platform.isAndroid) {
      final result = await _mediaChannel
          .invokeMapMethod<String, dynamic>('pickVideoWithMetadata');
      if (result == null) return [];

      final tempPath = result['tempPath'] as String?;
      if (tempPath == null) return [];

      final contentUri = result['contentUri'] as String?;
      final displayName =
          (result['displayName'] as String?) ?? p.basename(tempPath);
      final dateTakenMs = (result['dateTakenMs'] as int?) ??
          DateTime.now().millisecondsSinceEpoch;
      final dateModifiedSec =
          (result['dateModifiedSec'] as int?) ?? (dateTakenMs ~/ 1000);
      final dateAddedSec =
          (result['dateAddedSec'] as int?) ?? (dateTakenMs ~/ 1000);
      final relativePath = result['relativePath'] as String?;
      final sizeBytes =
          (result['sizeBytes'] as int?) ?? await File(tempPath).length();

      final mediaInfo = await VideoCompress.getMediaInfo(tempPath);

      return [
        VideoItem(
          id: '${DateTime.now().microsecondsSinceEpoch}',
          sourcePath: tempPath,
          fileName: displayName,
          originalSizeBytes: sizeBytes,
          metadata: VideoMetadata(
            lastModified: DateTime.fromMillisecondsSinceEpoch(dateTakenMs),
            originalContentUri: contentUri,
            dateTakenMs: dateTakenMs,
            dateModifiedSec: dateModifiedSec,
            dateAddedSec: dateAddedSec,
            relativePath: relativePath,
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

    // Fallback for iOS / non-Android platforms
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
          dateTakenMs: stat.modified.millisecondsSinceEpoch,
          dateModifiedSec: stat.modified.millisecondsSinceEpoch ~/ 1000,
          dateAddedSec: stat.modified.millisecondsSinceEpoch ~/ 1000,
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

  /// Compresses [item] using [preset] and reapplies the original timestamp.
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

      var timestampRestored = false;
      try {
        await outputFile.setLastModified(item.metadata.lastModified);
        timestampRestored = true;
      } catch (_) {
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

  /// Saves the compressed video into the **same folder** with the **exact
  /// original MediaStore dates** so it stays in the original gallery position.
  Future<void> saveToGallery(VideoItem item) async {
    final outputPath = item.compressedPath;
    if (outputPath == null) {
      throw Exception('Video has not been compressed yet.');
    }

    if (Platform.isAndroid) {
      final baseName = p.basenameWithoutExtension(item.fileName);
      final displayName = '${baseName}_compressed.mp4';
      final meta = item.metadata;
      await _mediaChannel.invokeMethod<String>('saveVideoWithDate', {
        'path': outputPath,
        'dateTakenMs':
            meta.dateTakenMs ?? meta.lastModified.millisecondsSinceEpoch,
        'dateModifiedSec': meta.dateModifiedSec ??
            (meta.lastModified.millisecondsSinceEpoch ~/ 1000),
        'dateAddedSec': meta.dateAddedSec ??
            (meta.lastModified.millisecondsSinceEpoch ~/ 1000),
        'relativePath': meta.relativePath,
        'displayName': displayName,
      });
    } else {
      final hasAccess = await Gal.hasPermission(toAlbum: true);
      if (!hasAccess) {
        final granted = await Gal.requestPermission(toAlbum: true);
        if (!granted) {
          throw Exception('Gallery permission was denied.');
        }
      }
      await Gal.putVideo(outputPath, album: 'ClipShrink');
    }

    item.status = VideoJobStatus.saved;
  }

  /// Shows Android's system confirmation dialog to delete the original large
  /// video after the compressed copy has been saved.
  Future<bool> deleteOriginal(VideoItem item) async {
    if (!Platform.isAndroid) return false;
    final uri = item.metadata.originalContentUri;
    if (uri == null || uri.isEmpty) return false;

    final deleted = await _mediaChannel.invokeMethod<bool>(
      'deleteOriginalVideo',
      {'contentUri': uri},
    );
    if (deleted == true) {
      item.originalDeleted = true;
      return true;
    }
    return false;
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
