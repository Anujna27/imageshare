import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:workmanager/workmanager.dart';

import '../config.dart';

const String kSyncTaskName = 'circleroll_periodic_sync';
const String kSyncUniqueName = 'circleroll_periodic_sync_unique';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      try {
        Supabase.instance.client;
      } catch (_) {
        await Supabase.initialize(
          url: supabaseUrl,
          publishableKey: supabaseAnonKey,
        );
      }

      if (Supabase.instance.client.auth.currentUser == null) {
        debugPrint('[MediaSync] Background sync skipped: no signed-in user.');
        return true;
      }

      await MediaSyncService.instance.syncAllEnabledAlbums();
      return true;
    } catch (e) {
      debugPrint('[MediaSync] Workmanager sync error: $e');
      return false;
    }
  });
}

class AlbumSyncSettings {
  final bool masterEnabled;
  final Map<String, bool> sources;
  final bool wifiOnly;
  final DateTime? syncStartedAt;
  final DateTime? lastSyncedAt;
  final int pendingQueueCount;

  const AlbumSyncSettings({
    required this.masterEnabled,
    required this.sources,
    required this.wifiOnly,
    this.syncStartedAt,
    this.lastSyncedAt,
    this.pendingQueueCount = 0,
  });
}

class SyncResult {
  final int uploadedCount;
  final int queuedCount;
  final String? error;

  const SyncResult({
    required this.uploadedCount,
    this.queuedCount = 0,
    this.error,
  });
}

class _PendingMediaItem {
  final String assetId;
  final String source;
  final String localPath;
  final String mediaType;
  final String createdAtIso;

  const _PendingMediaItem({
    required this.assetId,
    required this.source,
    required this.localPath,
    required this.mediaType,
    required this.createdAtIso,
  });

  Map<String, dynamic> toJson() => {
        'assetId': assetId,
        'source': source,
        'localPath': localPath,
        'mediaType': mediaType,
        'createdAtIso': createdAtIso,
      };

  factory _PendingMediaItem.fromJson(Map<String, dynamic> json) {
    return _PendingMediaItem(
      assetId: json['assetId'] as String,
      source: json['source'] as String,
      localPath: json['localPath'] as String,
      mediaType: json['mediaType'] as String,
      createdAtIso: json['createdAtIso'] as String,
    );
  }
}

class MediaSyncService {
  MediaSyncService._();
  static final MediaSyncService instance = MediaSyncService._();

  static const String _enabledAlbumsKey = 'circleroll_enabled_albums';

  static const Map<String, List<String>> _sourceFolderMap = {
    'camera': ['camera', 'dcim'],
    'whatsapp': ['whatsapp images', 'whatsapp video'],
    'snapchat': ['snapchat'],
    'instagram': ['instagram'],
  };

  String _key(String albumId, String suffix) => 'album_${albumId}_$suffix';

  Future<bool> requestMediaPermissions() async {
    if (kIsWeb) return false;

    final photosStatus = await Permission.photos.request();
    final videosStatus = await Permission.videos.request();
    debugPrint(
      '[MediaSync] Permission status -> photos: $photosStatus, videos: $videosStatus',
    );

    if (!photosStatus.isGranted &&
        !photosStatus.isLimited &&
        !videosStatus.isGranted &&
        !videosStatus.isLimited) {
      final storageStatus = await Permission.storage.request();
      debugPrint('[MediaSync] Fallback storage permission: $storageStatus');
    }

    final pmState = await PhotoManager.requestPermissionExtend();
    debugPrint(
      '[MediaSync] PhotoManager permission -> isAuth: ${pmState.isAuth}, hasAccess: ${pmState.hasAccess}',
    );
    return pmState.hasAccess;
  }

  Future<AlbumSyncSettings> getSettings(String albumId) async {
    final prefs = await SharedPreferences.getInstance();
    final masterEnabled = prefs.getBool(_key(albumId, 'master')) ?? false;
    final wifiOnly = prefs.getBool(_key(albumId, 'wifi_only')) ?? true;

    final sources = <String, bool>{
      'camera': prefs.getBool(_key(albumId, 'src_camera')) ?? true,
      'whatsapp': prefs.getBool(_key(albumId, 'src_whatsapp')) ?? false,
      'snapchat': prefs.getBool(_key(albumId, 'src_snapchat')) ?? false,
      'instagram': prefs.getBool(_key(albumId, 'src_instagram')) ?? false,
    };

    final startedStr = prefs.getString(_key(albumId, 'sync_started_at'));
    final lastStr = prefs.getString(_key(albumId, 'last_synced_at'));
    final queueRaw = prefs.getStringList(_key(albumId, 'pending_queue')) ?? [];

    return AlbumSyncSettings(
      masterEnabled: masterEnabled,
      sources: sources,
      wifiOnly: wifiOnly,
      syncStartedAt: startedStr != null ? DateTime.tryParse(startedStr) : null,
      lastSyncedAt: lastStr != null ? DateTime.tryParse(lastStr) : null,
      pendingQueueCount: queueRaw.length,
    );
  }

  Future<void> setMasterEnabled(String albumId, bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key(albumId, 'master'), enabled);

    if (enabled && prefs.getString(_key(albumId, 'sync_started_at')) == null) {
      await prefs.setString(
        _key(albumId, 'sync_started_at'),
        DateTime.now().toUtc().toIso8601String(),
      );
    }

    final enabledAlbums = prefs.getStringList(_enabledAlbumsKey) ?? [];
    if (enabled && !enabledAlbums.contains(albumId)) {
      enabledAlbums.add(albumId);
    } else if (!enabled) {
      enabledAlbums.remove(albumId);
    }
    await prefs.setStringList(_enabledAlbumsKey, enabledAlbums);

    if (enabled) {
      await registerPeriodicSync();
    }
  }

  Future<void> setSourceEnabled(
    String albumId,
    String sourceKey,
    bool enabled,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key(albumId, 'src_$sourceKey'), enabled);
  }

  Future<void> setWifiOnly(String albumId, bool wifiOnly) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key(albumId, 'wifi_only'), wifiOnly);
  }

  Future<void> registerPeriodicSync() async {
    if (kIsWeb || !Platform.isAndroid) return;
    await Workmanager().registerPeriodicTask(
      kSyncUniqueName,
      kSyncTaskName,
      frequency: const Duration(minutes: 15),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      constraints: Constraints(
        networkType: NetworkType.connected,
      ),
    );
  }

  Future<void> syncAllEnabledAlbums() async {
    final prefs = await SharedPreferences.getInstance();
    final enabledAlbums = prefs.getStringList(_enabledAlbumsKey) ?? [];
    for (final albumId in enabledAlbums) {
      await syncAlbumNow(albumId);
    }
  }

  Future<bool> _hasInternetConnection() async {
    try {
      final result = await InternetAddress.lookup('supabase.co')
          .timeout(const Duration(seconds: 4));
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _isLikelyOnWifi() async {
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.any,
      );
      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        if (name.contains('wlan') || name.contains('wifi') || name.contains('en')) {
          return true;
        }
      }
      return false;
    } catch (_) {
      return true;
    }
  }

  Future<void> _uploadItem({
    required String albumId,
    required String userId,
    required File file,
    required String sourceKey,
    required String mediaType,
    required String createdAtIso,
  }) async {
    final filename = file.uri.pathSegments.last;
    final storagePath = '$albumId/$sourceKey/$filename';

    await Supabase.instance.client.storage.from('album-media').upload(
          storagePath,
          file,
          fileOptions: const FileOptions(upsert: true),
        );

    await Supabase.instance.client.from('media').insert({
      'album_id': albumId,
      'owner_id': userId,
      'file_path': storagePath,
      'media_type': mediaType,
      'source': sourceKey,
      'created_at': createdAtIso,
    });
  }

  Future<SyncResult> syncAlbumNow(String albumId) async {
    final settings = await getSettings(albumId);
    if (!settings.masterEnabled) {
      debugPrint('[MediaSync] Album $albumId: master sync is disabled.');
      return const SyncResult(uploadedCount: 0);
    }

    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) {
      debugPrint('[MediaSync] Album $albumId: user not signed in.');
      return const SyncResult(uploadedCount: 0, error: 'Not signed in.');
    }

    final pmState = await PhotoManager.requestPermissionExtend();
    if (!pmState.hasAccess) {
      debugPrint('[MediaSync] Album $albumId: media permission denied.');
      return SyncResult(
        uploadedCount: 0,
        queuedCount: settings.pendingQueueCount,
        error: 'Media permission is required.',
      );
    }

    final syncStartedAt = settings.syncStartedAt ?? DateTime.now().toUtc();
    final prefs = await SharedPreferences.getInstance();
    final uploadedIds =
        (prefs.getStringList(_key(albumId, 'uploaded_ids')) ?? []).toSet();

    final queueRaw = prefs.getStringList(_key(albumId, 'pending_queue')) ?? [];
    final pendingQueue = queueRaw
        .map((e) => _PendingMediaItem.fromJson(jsonDecode(e) as Map<String, dynamic>))
        .toList();

    final isOnline = await _hasInternetConnection();
    final onWifi = settings.wifiOnly ? await _isLikelyOnWifi() : true;

    int uploadedCount = 0;

    // 1. Retry queued items first if online
    if (isOnline && pendingQueue.isNotEmpty) {
      debugPrint('[MediaSync] Retrying ${pendingQueue.length} queued item(s)...');
      final remaining = <_PendingMediaItem>[];
      for (final item in pendingQueue) {
        final file = File(item.localPath);
        if (!await file.exists()) continue;
        try {
          await _uploadItem(
            albumId: albumId,
            userId: user.id,
            file: file,
            sourceKey: item.source,
            mediaType: item.mediaType,
            createdAtIso: item.createdAtIso,
          );
          uploadedIds.add(item.assetId);
          uploadedCount++;
        } catch (e) {
          debugPrint('[MediaSync] Queued upload failed for ${item.assetId}: $e');
          remaining.add(item);
        }
      }
      pendingQueue
        ..clear()
        ..addAll(remaining);
    }

    // 2. Scan device albums for new media
    try {
      final filter = FilterOptionGroup(
        orders: [
          OrderOption(type: OrderOptionType.createDate, asc: false),
        ],
      );
      final paths = await PhotoManager.getAssetPathList(
        type: RequestType.common,
        filterOption: filter,
      );
      debugPrint(
        '[MediaSync] Found ${paths.length} device album(s): ${paths.map((p) => p.name).toList()}',
      );

      int scanned = 0;
      int skippedAlreadyUploaded = 0;
      int skippedBeforeStart = 0;

      for (final entry in settings.sources.entries) {
        final sourceKey = entry.key;
        if (!entry.value) continue;

        final targetNames = _sourceFolderMap[sourceKey] ?? [];
        final matchingPaths = paths.where(
          (p) => targetNames.contains(p.name.trim().toLowerCase()),
        );

        for (final path in matchingPaths) {
          final assets = await path.getAssetListRange(start: 0, end: 100);
          debugPrint(
            '[MediaSync] Scanning "${path.name}" ($sourceKey): ${assets.length} asset(s)',
          );

          for (final asset in assets) {
            scanned++;
            if (uploadedIds.contains(asset.id) ||
                pendingQueue.any((q) => q.assetId == asset.id)) {
              skippedAlreadyUploaded++;
              continue;
            }
            if (!asset.createDateTime.toUtc().isAfter(syncStartedAt)) {
              skippedBeforeStart++;
              continue;
            }

            final isVideo = asset.type == AssetType.video;
            if (isVideo && settings.wifiOnly && !onWifi) {
              continue;
            }

            final file = await asset.file;
            if (file == null || !await file.exists()) continue;

            final mediaType = isVideo ? 'video' : 'image';
            final createdAtIso = asset.createDateTime.toUtc().toIso8601String();

            if (!isOnline) {
              pendingQueue.add(
                _PendingMediaItem(
                  assetId: asset.id,
                  source: sourceKey,
                  localPath: file.path,
                  mediaType: mediaType,
                  createdAtIso: createdAtIso,
                ),
              );
              continue;
            }

            try {
              await _uploadItem(
                albumId: albumId,
                userId: user.id,
                file: file,
                sourceKey: sourceKey,
                mediaType: mediaType,
                createdAtIso: createdAtIso,
              );
              uploadedIds.add(asset.id);
              uploadedCount++;
            } catch (e) {
              debugPrint('[MediaSync] Upload failed, queueing ${asset.id}: $e');
              pendingQueue.add(
                _PendingMediaItem(
                  assetId: asset.id,
                  source: sourceKey,
                  localPath: file.path,
                  mediaType: mediaType,
                  createdAtIso: createdAtIso,
                ),
              );
            }
          }
        }
      }

      debugPrint(
        '[MediaSync] Summary -> scanned: $scanned, skippedUploaded: $skippedAlreadyUploaded, '
        'skippedBeforeStart: $skippedBeforeStart, uploaded: $uploadedCount, queued: ${pendingQueue.length}',
      );

      await prefs.setStringList(
        _key(albumId, 'uploaded_ids'),
        uploadedIds.toList(),
      );
      await prefs.setStringList(
        _key(albumId, 'pending_queue'),
        pendingQueue.map((e) => jsonEncode(e.toJson())).toList(),
      );
      await prefs.setString(
        _key(albumId, 'last_synced_at'),
        DateTime.now().toUtc().toIso8601String(),
      );

      return SyncResult(
        uploadedCount: uploadedCount,
        queuedCount: pendingQueue.length,
      );
    } catch (e) {
      debugPrint('[MediaSync] Sync error: $e');
      return SyncResult(
        uploadedCount: uploadedCount,
        queuedCount: pendingQueue.length,
        error: e.toString(),
      );
    }
  }
}
