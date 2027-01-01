import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/media_sync_service.dart';
import '../services/supabase_service.dart';
import '../theme.dart';
import 'media_preview_screen.dart';

class AlbumDetailScreen extends StatefulWidget {
  final AlbumItem album;

  const AlbumDetailScreen({super.key, required this.album});

  @override
  State<AlbumDetailScreen> createState() => _AlbumDetailScreenState();
}

class _AlbumDetailScreenState extends State<AlbumDetailScreen> {
  AlbumSyncSettings? _settings;
  bool _isSyncing = false;
  int? _lastSyncCount;
  String _selectedFilter = 'All';

  static const List<String> _filters = [
    'All',
    'Camera',
    'WhatsApp',
    'Snapchat',
    'Instagram',
  ];

  bool get _isOwner =>
      SupabaseService.instance.currentUser?.id == widget.album.ownerId;

  @override
  void initState() {
    super.initState();
    if (_isOwner) {
      _loadSettings();
    }
  }

  Future<void> _loadSettings() async {
    final settings = await MediaSyncService.instance.getSettings(widget.album.id);
    if (mounted) {
      setState(() => _settings = settings);
    }
  }

  Future<void> _toggleMaster(bool value) async {
    if (value) {
      final granted = await MediaSyncService.instance.requestMediaPermissions();
      if (!granted && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Media permission is required for auto-sync.'),
          ),
        );
        return;
      }
    }

    await MediaSyncService.instance.setMasterEnabled(widget.album.id, value);
    await _loadSettings();
  }

  Future<void> _toggleSource(String sourceKey, bool value) async {
    await MediaSyncService.instance.setSourceEnabled(
      widget.album.id,
      sourceKey,
      value,
    );
    await _loadSettings();
  }

  Future<void> _toggleWifiOnly(bool value) async {
    await MediaSyncService.instance.setWifiOnly(widget.album.id, value);
    await _loadSettings();
  }

  Future<void> _syncNow() async {
    setState(() => _isSyncing = true);
    final result = await MediaSyncService.instance.syncAlbumNow(widget.album.id);
    await _loadSettings();

    if (!mounted) return;
    setState(() {
      _isSyncing = false;
      _lastSyncCount = result.uploadedCount;
    });

    final message = result.error != null
        ? 'Sync finished with error: ${result.error}'
        : result.queuedCount > 0
            ? 'Uploaded ${result.uploadedCount} item(s). ${result.queuedCount} waiting for connection.'
            : 'Uploaded ${result.uploadedCount} new item(s).';

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.album.name),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Share Code: ${widget.album.shareCode}',
              style: textTheme.bodyMedium?.copyWith(
                color: CircleRollColors.accent,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            if (_isOwner && _settings != null) ...[
              _buildAutoSyncCard(context, _settings!),
              const SizedBox(height: 20),
            ],
            _buildFilterChips(),
            const SizedBox(height: 16),
            _buildSharedGallery(),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChips() {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _filters.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final label = _filters[index];
          final selected = _selectedFilter == label;
          return ChoiceChip(
            label: Text(label),
            selected: selected,
            selectedColor: CircleRollColors.accent,
            backgroundColor: CircleRollColors.surface,
            labelStyle: TextStyle(
              color: selected ? Colors.white : CircleRollColors.primaryText,
              fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                color: selected
                    ? CircleRollColors.accent
                    : CircleRollColors.border,
              ),
            ),
            onSelected: (_) => setState(() => _selectedFilter = label),
          );
        },
      ),
    );
  }

  Widget _buildSharedGallery() {
    return StreamBuilder<List<MediaItem>>(
      stream: SupabaseService.instance.streamAlbumMedia(widget.album.id),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasError) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'Error loading gallery: ${snapshot.error}',
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          );
        }

        final allItems = snapshot.data ?? [];
        final items = _selectedFilter == 'All'
            ? allItems
            : allItems
                .where(
                  (item) =>
                      item.source.toLowerCase() ==
                      _selectedFilter.toLowerCase(),
                )
                .toList();

        if (items.isEmpty) {
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'No photos or videos synced yet.',
                style: Theme.of(context).textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
            ),
          );
        }

        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: items.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
          ),
          itemBuilder: (context, index) {
            final item = items[index];
            return _MediaTile(
              item: item,
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => MediaPreviewScreen(media: item),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildAutoSyncCard(BuildContext context, AlbumSyncSettings settings) {
    final textTheme = Theme.of(context).textTheme;
    final lastSyncedText = settings.lastSyncedAt != null
        ? DateFormat('MMM d, h:mm a').format(settings.lastSyncedAt!.toLocal())
        : 'Never';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Auto-Sync', style: textTheme.titleMedium),
                Switch(
                  value: settings.masterEnabled,
                  activeThumbColor: CircleRollColors.accent,
                  onChanged: _toggleMaster,
                ),
              ],
            ),
            const Divider(color: CircleRollColors.border, height: 20),
            _buildSourceSwitch('Camera', 'camera', settings),
            _buildSourceSwitch('WhatsApp', 'whatsapp', settings),
            _buildSourceSwitch('Snapchat', 'snapchat', settings),
            _buildSourceSwitch('Instagram', 'instagram', settings),
            const Divider(color: CircleRollColors.border, height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Wi-Fi Only (Videos)', style: textTheme.bodyLarge),
                Switch(
                  value: settings.wifiOnly,
                  activeThumbColor: CircleRollColors.accent,
                  onChanged: _toggleWifiOnly,
                ),
              ],
            ),
            if (settings.pendingQueueCount > 0) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: CircleRollColors.background,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: CircleRollColors.accent),
                ),
                child: Text(
                  'Waiting for connection (${settings.pendingQueueCount} queued)',
                  style: textTheme.bodyMedium?.copyWith(
                    color: CircleRollColors.accent,
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: (_isSyncing || !settings.masterEnabled) ? null : _syncNow,
              child: _isSyncing
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      settings.pendingQueueCount > 0
                          ? 'Sync Now (${settings.pendingQueueCount} queued)'
                          : 'Sync Now',
                    ),
            ),
            const SizedBox(height: 10),
            Text(
              _lastSyncCount != null
                  ? 'Last sync: $lastSyncedText ($_lastSyncCount uploaded)'
                  : 'Last sync: $lastSyncedText',
              style: textTheme.bodyMedium?.copyWith(fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSourceSwitch(
    String label,
    String key,
    AlbumSyncSettings settings,
  ) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodyLarge),
        Switch(
          value: settings.sources[key] ?? false,
          activeThumbColor: CircleRollColors.accent,
          onChanged: settings.masterEnabled
              ? (val) => _toggleSource(key, val)
              : null,
        ),
      ],
    );
  }
}

class _MediaTile extends StatelessWidget {
  final MediaItem item;
  final VoidCallback onTap;

  const _MediaTile({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Container(
          color: CircleRollColors.surface,
          child: item.isVideo
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    Container(
                      color: CircleRollColors.surface,
                      child: const Center(
                        child: Icon(
                          Icons.videocam_outlined,
                          color: CircleRollColors.accent,
                          size: 32,
                        ),
                      ),
                    ),
                    Positioned(
                      left: 6,
                      right: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: CircleRollColors.primaryText.withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          item.source,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ],
                )
              : FutureBuilder<String>(
                  future:
                      SupabaseService.instance.getSignedMediaUrl(item.filePath),
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) {
                      return const Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      );
                    }
                    return Image.network(
                      snapshot.data!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const Center(
                        child: Icon(
                          Icons.broken_image_outlined,
                          color: CircleRollColors.secondaryText,
                        ),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}
