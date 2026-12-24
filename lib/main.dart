import 'package:flutter/material.dart';
import 'package:video_compress/video_compress.dart';

import 'models/video_item.dart';
import 'services/video_compression_service.dart';
import 'utils/formatters.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ClipShrinkApp());
}

class ClipShrinkApp extends StatelessWidget {
  const ClipShrinkApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ClipShrink',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF0F766E),
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF14B8A6),
        brightness: Brightness.dark,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final VideoCompressionService _service = VideoCompressionService();
  final List<VideoItem> _items = [];

  CompressionPreset _selectedPreset = CompressionPreset.balanced;
  bool _isBatchRunning = false;
  VideoItem? _activeItem;
  Subscription? _progressSub;

  @override
  void initState() {
    super.initState();
    _progressSub = _service.subscribeProgress((progress) {
      final active = _activeItem;
      if (active != null && mounted) {
        setState(() {
          active.progress = progress.clamp(0, 100);
        });
      }
    });
  }

  @override
  void dispose() {
    _progressSub?.unsubscribe();
    super.dispose();
  }

  int get _totalOriginalBytes =>
      _items.fold(0, (sum, item) => sum + item.originalSizeBytes);

  int get _totalSavedBytes =>
      _items.fold(0, (sum, item) => sum + item.savedBytes);

  bool get _hasPending =>
      _items.any((item) => item.status == VideoJobStatus.idle || item.status == VideoJobStatus.error);

  bool get _hasUnsavedDone =>
      _items.any((item) => item.status == VideoJobStatus.done);

  Future<void> _pickVideos() async {
    try {
      final picked = await _service.pickVideos();
      if (picked.isEmpty) return;
      setState(() {
        _items.addAll(picked);
      });
    } catch (e) {
      _showSnack('Could not pick videos: $e', isError: true);
    }
  }

  Future<void> _compressAll() async {
    if (_isBatchRunning) return;
    setState(() => _isBatchRunning = true);

    for (final item in _items) {
      if (item.status == VideoJobStatus.done || item.status == VideoJobStatus.saved) {
        continue;
      }
      _activeItem = item;
      setState(() {});
      try {
        await _service.compress(item, _selectedPreset);
      } catch (e) {
        _showSnack('Failed to compress ${item.fileName}: $e', isError: true);
      }
      if (mounted) setState(() {});
    }

    _activeItem = null;
    if (mounted) {
      setState(() => _isBatchRunning = false);
      if (_totalSavedBytes > 0) {
        _showSnack('Done! Saved ${formatBytes(_totalSavedBytes)} total.');
      }
    }
  }

  Future<void> _saveItem(VideoItem item) async {
    try {
      await _service.saveToGallery(item);
      final deleted = await _service.deleteOriginal(item);
      if (mounted) {
        setState(() {});
        _showSnack(
          deleted
              ? 'Replaced ${item.fileName} at its original date & folder.'
              : 'Saved ${item.fileName} at its original date & folder.',
        );
      }
    } catch (e) {
      _showSnack('Save failed: $e', isError: true);
    }
  }

  Future<void> _saveAll() async {
    var count = 0;
    for (final item in _items) {
      if (item.status != VideoJobStatus.done) continue;
      try {
        await _service.saveToGallery(item);
        await _service.deleteOriginal(item);
        count++;
      } catch (e) {
        _showSnack('Failed to save ${item.fileName}: $e', isError: true);
      }
      if (mounted) setState(() {});
    }
    if (count > 0 && mounted) {
      _showSnack('Saved $count video${count == 1 ? '' : 's'} at original date & folder.');
    }
  }

  void _removeItem(VideoItem item) {
    if (_activeItem == item) return;
    setState(() {
      _items.remove(item);
    });
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('ClipShrink'),
        centerTitle: false,
        actions: [
          if (_items.isNotEmpty)
            IconButton(
              tooltip: 'Clear cache',
              icon: const Icon(Icons.cleaning_services_outlined),
              onPressed: _isBatchRunning
                  ? null
                  : () async {
                      await _service.clearCache();
                      _showSnack('Temporary cache cleared.');
                    },
            ),
        ],
      ),
      body: Column(
        children: [
          _SummaryHeader(
            totalOriginalBytes: _totalOriginalBytes,
            totalSavedBytes: _totalSavedBytes,
            selectedPreset: _selectedPreset,
            onPresetChanged: _isBatchRunning
                ? null
                : (preset) => setState(() => _selectedPreset = preset),
          ),
          Expanded(
            child: _items.isEmpty
                ? _EmptyState(onPick: _pickVideos)
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
                    itemCount: _items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final item = _items[index];
                      return _VideoItemCard(
                        item: item,
                        onSave: item.status == VideoJobStatus.done
                            ? () => _saveItem(item)
                            : null,
                        onRemove: _isBatchRunning
                            ? null
                            : () => _removeItem(item),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: _items.isEmpty
          ? FloatingActionButton.extended(
              onPressed: _pickVideos,
              icon: const Icon(Icons.video_library_outlined),
              label: const Text('Pick Videos'),
            )
          : null,
      bottomNavigationBar: _items.isEmpty
          ? null
          : SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  border: Border(
                    top: BorderSide(color: colorScheme.outlineVariant),
                  ),
                ),
                child: Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: _isBatchRunning ? null : _pickVideos,
                      icon: const Icon(Icons.add),
                      label: const Text('Add'),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _hasUnsavedDone && !_hasPending
                          ? FilledButton.icon(
                              onPressed: _isBatchRunning ? null : _saveAll,
                              icon: const Icon(Icons.save_alt),
                              label: const Text('Save All to Gallery'),
                            )
                          : FilledButton.icon(
                              onPressed: (_isBatchRunning || !_hasPending)
                                  ? null
                                  : _compressAll,
                              icon: _isBatchRunning
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.compress),
                              label: Text(
                                _isBatchRunning
                                    ? 'Compressing...'
                                    : 'Compress (${_items.length})',
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _SummaryHeader extends StatelessWidget {
  const _SummaryHeader({
    required this.totalOriginalBytes,
    required this.totalSavedBytes,
    required this.selectedPreset,
    required this.onPresetChanged,
  });

  final int totalOriginalBytes;
  final int totalSavedBytes;
  final CompressionPreset selectedPreset;
  final ValueChanged<CompressionPreset>? onPresetChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Icon(Icons.shield_outlined, color: colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Metadata & date order preserved',
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        totalSavedBytes > 0
                            ? 'Saved ${formatBytes(totalSavedBytes)} of ${formatBytes(totalOriginalBytes)}'
                            : 'Original file timestamps are reapplied after compression.',
                        style: textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SegmentedButton<CompressionPreset>(
            segments: CompressionPreset.values
                .map(
                  (preset) => ButtonSegment<CompressionPreset>(
                    value: preset,
                    label: Text(preset.label),
                  ),
                )
                .toList(),
            selected: {selectedPreset},
            onSelectionChanged: onPresetChanged == null
                ? null
                : (selection) => onPresetChanged!(selection.first),
          ),
          const SizedBox(height: 4),
          Text(
            selectedPreset.subtitle,
            textAlign: TextAlign.center,
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onPick});

  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.video_settings_outlined,
              size: 72,
              color: colorScheme.primary.withValues(alpha: 0.7),
            ),
            const SizedBox(height: 16),
            Text(
              'Free up phone storage',
              style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              'Pick one or more videos to shrink their size while keeping original dates and ordering intact.',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: onPick,
                  icon: const Icon(Icons.videocam_outlined),
                  label: const Text('Select Videos'),
                ),
                OutlinedButton.icon(
                  onPressed: onPick,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Photos (Coming Soon)'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoItemCard extends StatelessWidget {
  const _VideoItemCard({
    required this.item,
    this.onSave,
    this.onRemove,
  });

  final VideoItem item;
  final VoidCallback? onSave;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final meta = item.metadata;
    final resolution = (meta.width != null && meta.height != null)
        ? '${meta.width}×${meta.height}'
        : null;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.movie_outlined, color: colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item.fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (onRemove != null)
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    tooltip: 'Remove',
                    visualDensity: VisualDensity.compact,
                    onPressed: onRemove,
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                Text(
                  formatTimestamp(meta.lastModified),
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  formatDuration(meta.durationMs),
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                if (resolution != null)
                  Text(
                    resolution,
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  formatBytes(item.originalSizeBytes),
                  style: textTheme.bodyMedium,
                ),
                if (item.compressedSizeBytes != null) ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6),
                    child: Icon(Icons.arrow_forward, size: 14),
                  ),
                  Text(
                    formatBytes(item.compressedSizeBytes!),
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '-${item.savedPercent.toStringAsFixed(0)}%',
                      style: textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                _StatusBadge(item: item),
              ],
            ),
            if (item.status == VideoJobStatus.compressing) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(value: item.progress / 100),
            ],
            if (item.status == VideoJobStatus.done && onSave != null) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  if (item.timestampPreserved)
                    Row(
                      children: [
                        Icon(
                          Icons.check_circle_outline,
                          size: 16,
                          color: colorScheme.primary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Date kept',
                          style: textTheme.labelSmall,
                        ),
                      ],
                    ),
                  const Spacer(),
                  FilledButton.tonalIcon(
                    onPressed: onSave,
                    icon: const Icon(Icons.save_alt, size: 18),
                    label: const Text('Save'),
                  ),
                ],
              ),
            ],
            if (item.status == VideoJobStatus.error && item.errorMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                item.errorMessage!,
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.error,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.item});

  final VideoItem item;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final (label, color) = switch (item.status) {
      VideoJobStatus.idle => ('Ready', colorScheme.onSurfaceVariant),
      VideoJobStatus.compressing => (
          '${item.progress.toStringAsFixed(0)}%',
          colorScheme.primary,
        ),
      VideoJobStatus.done => ('Done', colorScheme.primary),
      VideoJobStatus.saved => ('Saved', Colors.green.shade700),
      VideoJobStatus.error => ('Error', colorScheme.error),
    };

    return Text(
      label,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: color,
            fontWeight: FontWeight.w600,
          ),
    );
  }
}
