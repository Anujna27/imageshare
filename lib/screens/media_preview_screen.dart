import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:intl/intl.dart';

import '../services/supabase_service.dart';
import '../theme.dart';

class MediaPreviewScreen extends StatefulWidget {
  final MediaItem media;

  const MediaPreviewScreen({super.key, required this.media});

  @override
  State<MediaPreviewScreen> createState() => _MediaPreviewScreenState();
}

class _MediaPreviewScreenState extends State<MediaPreviewScreen> {
  String? _signedUrl;
  bool _isLoadingUrl = true;
  bool _isDownloading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadSignedUrl();
  }

  Future<void> _loadSignedUrl() async {
    try {
      final url =
          await SupabaseService.instance.getSignedMediaUrl(widget.media.filePath);
      if (mounted) {
        setState(() {
          _signedUrl = url;
          _isLoadingUrl = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoadingUrl = false;
        });
      }
    }
  }

  String _formatSource(String source) {
    if (source.isEmpty) return 'Unknown';
    if (source.toLowerCase() == 'whatsapp') return 'WhatsApp';
    return source[0].toUpperCase() + source.substring(1).toLowerCase();
  }

  Future<void> _downloadToGallery() async {
    if (_signedUrl == null || _isDownloading) return;

    setState(() => _isDownloading = true);

    try {
      final uri = Uri.parse(_signedUrl!);
      final client = HttpClient();
      final request = await client.getUrl(uri);
      final response = await request.close();
      final bytes = await consolidateHttpClientResponseBytes(response);
      client.close();

      final filename = widget.media.filePath.split('/').last;
      final tempFile = File('${Directory.systemTemp.path}/$filename');
      await tempFile.writeAsBytes(bytes);

      if (widget.media.isVideo) {
        await Gal.putVideo(tempFile.path);
      } else {
        await Gal.putImage(tempFile.path);
      }

      if (await tempFile.exists()) {
        await tempFile.delete();
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Saved to your gallery.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Download failed: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isDownloading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final formattedDate =
        DateFormat('MMM d, yyyy • h:mm a').format(widget.media.createdAt.toLocal());
    final filename = widget.media.filePath.split('/').last;

    return Scaffold(
      backgroundColor: CircleRollColors.primaryText,
      appBar: AppBar(
        backgroundColor: CircleRollColors.primaryText,
        foregroundColor: CircleRollColors.background,
        title: Text(
          _formatSource(widget.media.source),
          style: const TextStyle(
            color: CircleRollColors.background,
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: _isLoadingUrl
                  ? const CircularProgressIndicator(
                      color: CircleRollColors.accent,
                    )
                  : _error != null
                      ? Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Could not load media: $_error',
                            style: const TextStyle(
                              color: CircleRollColors.background,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        )
                      : widget.media.isVideo
                          ? Container(
                              margin: const EdgeInsets.all(24),
                              padding: const EdgeInsets.all(24),
                              decoration: BoxDecoration(
                                color: CircleRollColors.surface,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.videocam_outlined,
                                    size: 48,
                                    color: CircleRollColors.accent,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    filename,
                                    style: Theme.of(context).textTheme.titleMedium,
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Video file. Tap Download below to save to your gallery.',
                                    style: Theme.of(context).textTheme.bodyMedium,
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            )
                          : InteractiveViewer(
                              child: Image.network(
                                _signedUrl!,
                                fit: BoxFit.contain,
                                loadingBuilder: (context, child, progress) {
                                  if (progress == null) return child;
                                  return const CircularProgressIndicator(
                                    color: CircleRollColors.accent,
                                  );
                                },
                              ),
                            ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            decoration: const BoxDecoration(
              color: CircleRollColors.background,
              borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _formatSource(widget.media.source),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        formattedDate,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton.icon(
                  onPressed: (_signedUrl == null || _isDownloading)
                      ? null
                      : _downloadToGallery,
                  icon: _isDownloading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.download_outlined, size: 18),
                  label: Text(_isDownloading ? 'Saving...' : 'Download'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
