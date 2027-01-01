import 'dart:math';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';

class AlbumItem {
  final String id;
  final String name;
  final String shareCode;
  final String ownerId;
  final DateTime createdAt;
  final DateTime syncStartedAt;

  const AlbumItem({
    required this.id,
    required this.name,
    required this.shareCode,
    required this.ownerId,
    required this.createdAt,
    required this.syncStartedAt,
  });

  factory AlbumItem.fromMap(Map<String, dynamic> map) {
    return AlbumItem(
      id: map['id'] as String,
      name: map['name'] as String,
      shareCode: map['share_code'] as String,
      ownerId: map['owner_id'] as String,
      createdAt: DateTime.parse(map['created_at'] as String),
      syncStartedAt: DateTime.parse(map['sync_started_at'] as String),
    );
  }
}

class MediaItem {
  final String id;
  final String albumId;
  final String ownerId;
  final String filePath;
  final String mediaType;
  final String source;
  final DateTime createdAt;

  const MediaItem({
    required this.id,
    required this.albumId,
    required this.ownerId,
    required this.filePath,
    required this.mediaType,
    required this.source,
    required this.createdAt,
  });

  bool get isVideo => mediaType == 'video';

  factory MediaItem.fromMap(Map<String, dynamic> map) {
    return MediaItem(
      id: map['id'] as String,
      albumId: map['album_id'] as String,
      ownerId: map['owner_id'] as String,
      filePath: map['file_path'] as String,
      mediaType: map['media_type'] as String,
      source: map['source'] as String,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}

class SupabaseService {
  SupabaseService._();
  static final SupabaseService instance = SupabaseService._();

  SupabaseClient get client => Supabase.instance.client;
  User? get currentUser => client.auth.currentUser;

  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) async {
    return client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
  }

  Future<AuthResponse> signUp({
    required String email,
    required String password,
  }) async {
    return client.auth.signUp(
      email: email.trim(),
      password: password,
    );
  }

  Future<void> signOut() async {
    await client.auth.signOut();
    try {
      final googleSignIn = GoogleSignIn();
      await googleSignIn.signOut();
      await googleSignIn.disconnect();
    } catch (_) {
      // Ignore if not signed in with Google
    }
  }

  Future<AuthResponse> signInWithGoogle() async {
    final googleSignIn = GoogleSignIn(serverClientId: googleWebClientId);
    try {
      await googleSignIn.signOut();
    } catch (_) {
      // Ignore if no cached Google session
    }
    final googleUser = await googleSignIn.signIn();
    if (googleUser == null) {
      throw Exception('Google sign-in was cancelled.');
    }
    final googleAuth = await googleUser.authentication;
    final idToken = googleAuth.idToken;
    if (idToken == null) {
      throw Exception('No Google ID token returned.');
    }
    return client.auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: idToken,
      accessToken: googleAuth.accessToken,
    );
  }

  Future<List<AlbumItem>> getMyAlbums() async {
    final rows = await client
        .from('albums')
        .select()
        .order('created_at', ascending: false);
    return (rows as List<dynamic>)
        .map((row) => AlbumItem.fromMap(row as Map<String, dynamic>))
        .toList();
  }

  String _generateShareCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rand = Random.secure();
    return List.generate(6, (_) => chars[rand.nextInt(chars.length)]).join();
  }

  Future<AlbumItem> createAlbum(String title) async {
    final user = currentUser;
    if (user == null) {
      throw Exception('You must be signed in to create an album.');
    }

    final shareCode = _generateShareCode();
    final inserted = await client
        .from('albums')
        .insert({
          'name': title.trim(),
          'share_code': shareCode,
          'owner_id': user.id,
        })
        .select()
        .single();

    final album = AlbumItem.fromMap(inserted);

    await client.from('album_members').upsert({
      'album_id': album.id,
      'user_id': user.id,
    });

    return album;
  }

  Future<AlbumItem> joinAlbumByCode(String code) async {
    final response = await client.rpc(
      'join_album_by_code',
      params: {'p_share_code': code.trim().toUpperCase()},
    );
    return AlbumItem.fromMap(response as Map<String, dynamic>);
  }

  Stream<List<MediaItem>> streamAlbumMedia(String albumId) {
    return client
        .from('media')
        .stream(primaryKey: ['id'])
        .eq('album_id', albumId)
        .order('created_at', ascending: false)
        .map(
          (rows) => rows.map((row) => MediaItem.fromMap(row)).toList(),
        );
  }

  Future<String> getSignedMediaUrl(String filePath) async {
    return client.storage.from('album-media').createSignedUrl(filePath, 3600);
  }
}
