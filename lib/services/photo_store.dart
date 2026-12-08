import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, File;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart' show networkImage;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Photos (student passports, staff photos, school logos).
///
/// A photo column holds either an old public Supabase link ("https://...")
/// or, once moved, a private Cloudflare R2 key ("r2:photos/..."). Everything
/// that shows or uploads a photo goes through here, so both kinds work.
/// R2 photos are fetched through the 'photo-storage' function (which checks
/// who may see them) and kept on the phone, keyed by the R2 key. A key is
/// never reused, so a kept photo never goes stale.
class PhotoStore {
  PhotoStore._();

  static const kindStudent = 'student_passports';
  static const kindStaff = 'staff_passports';
  static const kindLogo = 'school_logos';

  static bool isR2(String? v) => v != null && v.startsWith('r2:photos/');
  static bool isUsable(String? v) =>
      v != null && (v.startsWith('http') || isR2(v));

  /// The provider to show [value] with, or null when there is no photo.
  static ImageProvider? provider(String? value) {
    if (value == null || value.isEmpty) return null;
    if (isR2(value)) return R2Image(value);
    if (value.startsWith('http')) return NetworkImage(value);
    return null;
  }

  /// Same as [provider] for a value already known to be there.
  static ImageProvider image(String value) =>
      isR2(value) ? R2Image(value) : NetworkImage(value);

  /// A photo for PDF documents (report sheets, ID cards). Null if it can't load.
  static Future<pw.ImageProvider?> pdfImage(String? value) async {
    if (value == null || value.isEmpty) return null;
    try {
      if (isR2(value)) {
        final bytes = await bytesOf(value);
        return bytes == null ? null : pw.MemoryImage(bytes);
      }
      if (value.startsWith('http')) return await networkImage(value);
    } catch (_) {}
    return null;
  }

  // ------------------------------------------------------------------ view

  static final Map<String, Uint8List> _memory = {};
  static final Map<String, Future<Uint8List?>> _inFlight = {};
  static final Map<String, Completer<String?>> _pendingLinks = {};
  static Timer? _batchTimer;

  /// The photo's bytes: from memory, then the phone, then R2.
  static Future<Uint8List?> bytesOf(String key) {
    final hit = _memory[key];
    if (hit != null) return Future.value(hit);
    return _inFlight[key] ??= _load(key).whenComplete(() => _inFlight.remove(key));
  }

  static Future<Uint8List?> _load(String key) async {
    final file = await _cacheFile(key);
    if (file != null && await file.exists()) {
      final b = await file.readAsBytes();
      _remember(key, b);
      return b;
    }
    final link = await _linkFor(key);
    if (link == null) return null;
    final res = await http.get(Uri.parse(link)).timeout(const Duration(seconds: 30));
    if (res.statusCode != 200 || res.bodyBytes.isEmpty) return null;
    final b = res.bodyBytes;
    _remember(key, b);
    if (file != null) {
      try {
        await file.parent.create(recursive: true);
        await file.writeAsBytes(b, flush: true);
      } catch (_) {}
    }
    return b;
  }

  static void _remember(String key, Uint8List b) {
    if (_memory.length > 300) _memory.remove(_memory.keys.first);
    _memory[key] = b;
  }

  static Directory? _dir;
  static Future<File?> _cacheFile(String key) async {
    if (kIsWeb) return null;
    try {
      _dir ??= Directory('${(await getApplicationCacheDirectory()).path}/trideta_photos');
      final name = key.substring(3).replaceAll('/', '_');
      return File('${_dir!.path}/$name');
    } catch (_) {
      return null;
    }
  }

  /// Keys asked for within 40 ms go to the server in one call.
  static Future<String?> _linkFor(String key) {
    final c = _pendingLinks.putIfAbsent(key, () => Completer<String?>());
    _batchTimer ??= Timer(const Duration(milliseconds: 40), _flush);
    return c.future;
  }

  static Future<void> _flush() async {
    _batchTimer = null;
    final batch = Map.of(_pendingLinks);
    _pendingLinks.clear();
    final keys = batch.keys.toList();
    for (var i = 0; i < keys.length; i += 100) {
      final part = keys.sublist(i, i + 100 > keys.length ? keys.length : i + 100);
      Map<String, dynamic> urls = {};
      try {
        final res = await http
            .post(
              Uri.parse(_endpoint('view')),
              headers: _headers(contentType: 'application/json'),
              body: jsonEncode({'keys': part}),
            )
            .timeout(const Duration(seconds: 20));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          if (data is Map && data['urls'] is Map) urls = Map<String, dynamic>.from(data['urls']);
        }
      } catch (_) {}
      for (final k in part) {
        batch[k]!.complete(urls[k]?.toString());
      }
    }
  }

  // ---------------------------------------------------------------- upload

  /// Shrinks a photo to at most [maxSide] px, JPEG quality 70 (about 30–60 KB).
  static Uint8List compress(Uint8List raw, {int maxSide = 600, bool png = false}) {
    try {
      final decoded = img.decodeImage(raw);
      if (decoded == null) return raw;
      final fixed = img.bakeOrientation(decoded);
      final long = fixed.width > fixed.height ? fixed.width : fixed.height;
      final out = long > maxSide
          ? img.copyResize(
              fixed,
              width: fixed.width >= fixed.height ? maxSide : null,
              height: fixed.height > fixed.width ? maxSide : null,
              interpolation: img.Interpolation.average,
            )
          : fixed;
      // Logos keep PNG so a transparent background stays transparent.
      return Uint8List.fromList(png ? img.encodePng(out, level: 9) : img.encodeJpg(out, quality: 70));
    } catch (_) {
      return raw;
    }
  }

  /// Stores a photo and returns what to save in the database.
  ///
  /// Goes to R2 when Trideta has switched R2 photo uploads on; until then
  /// (or if R2 can't be reached) it goes to the old Supabase bucket at
  /// [legacyPath], exactly as before, and returns its public link.
  static Future<String> upload({
    required Uint8List bytes,
    required String kind,
    required String schoolId,
    required String legacyPath,
    bool legacyUpsert = false,
  }) async {
    final png = kind == kindLogo;
    final data = compress(bytes, png: png);
    final contentType = png ? 'image/png' : 'image/jpeg';
    try {
      final res = await http
          .post(
            Uri.parse('${_endpoint('upload')}&kind=$kind&school_id=$schoolId'),
            headers: _headers(contentType: contentType),
            body: data,
          )
          .timeout(const Duration(seconds: 60));
      if (res.statusCode == 200) {
        final key = (jsonDecode(res.body) as Map)['key']?.toString();
        if (isR2(key)) {
          _remember(key!, data);
          return key;
        }
      } else if (res.statusCode == 403 || res.statusCode == 413 || res.statusCode == 415) {
        throw PhotoStoreException(_message(res));
      }
      // 409 R2_UPLOADS_OFF, 503 not configured, or a server hiccup: old path.
    } on PhotoStoreException {
      rethrow;
    } catch (_) {
      // Network trouble talking to the function: fall back to the old bucket.
    }
    final client = Supabase.instance.client;
    await client.storage.from(kind).uploadBinary(
          legacyPath,
          data,
          fileOptions: FileOptions(contentType: contentType, upsert: legacyUpsert),
        );
    return client.storage.from(kind).getPublicUrl(legacyPath);
  }

  static String _message(http.Response res) {
    try {
      final d = jsonDecode(res.body);
      if (d is Map && d['error'] != null) {
        switch (d['error']) {
          case 'Not allowed':
            return 'You are not allowed to change this photo.';
          case 'The photo is too large':
            return 'The photo is too large.';
          case 'Only JPEG or PNG photos are accepted':
            return 'Only JPEG or PNG photos are accepted.';
        }
        return d['error'].toString();
      }
    } catch (_) {}
    return 'The photo could not be saved. Please try again.';
  }

  static SupabaseClient get _client => Supabase.instance.client;

  static String _endpoint(String action) =>
      '${Uri.parse(_client.rest.url).replace(path: '/functions/v1/photo-storage')}?action=$action';

  static Map<String, String> _headers({String? contentType}) {
    final token = _client.auth.currentSession?.accessToken;
    if (token == null) throw PhotoStoreException('Please sign in again.');
    return {
      'Authorization': 'Bearer $token',
      'apikey': _client.rest.headers['apikey']!,
      'Content-Type': ?contentType,
    };
  }
}

class PhotoStoreException implements Exception {
  final String message;
  PhotoStoreException(this.message);
  @override
  String toString() => message;
}

/// An R2 photo, loaded through [PhotoStore] and kept on the phone.
@immutable
class R2Image extends ImageProvider<R2Image> {
  final String key;
  const R2Image(this.key);

  @override
  Future<R2Image> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<R2Image>(this);

  @override
  ImageStreamCompleter loadImage(R2Image key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      codec: _codec(decode),
      scale: 1.0,
      debugLabel: key.key,
    );
  }

  Future<ui.Codec> _codec(ImageDecoderCallback decode) async {
    final bytes = await PhotoStore.bytesOf(key);
    if (bytes == null) {
      throw StateError('Photo not available: $key');
    }
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) => other is R2Image && other.key == key;

  @override
  int get hashCode => key.hashCode;
}
