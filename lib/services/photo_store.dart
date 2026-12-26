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
import 'package:trideta_v2/services/supabase_config.dart';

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
  static const kindPublic = 'public_media';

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

  /// For guest screens and public posts: photos a listed school shows publicly.
  static ImageProvider? publicImage(String? value) {
    if (value == null || value.isEmpty) return null;
    if (isR2(value)) return R2Image(value, public: true);
    if (value.startsWith('http')) return NetworkImage(value);
    return null;
  }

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
  static int _memoryBytes = 0;
  static const _memoryBudget = 40 * 1024 * 1024;
  static final Map<String, Future<Uint8List?>> _inFlight = {};

  /// One connection pool for every photo call, so the phone does not open a
  /// fresh secure connection to R2 (or to the photo function) for each photo.
  static final http.Client _http = http.Client();

  /// At most this many photos download at once; the rest wait their turn,
  /// newest first, so the photos on screen now come before ones scrolled past.
  static const _maxDownloads = 6;
  static int _downloading = 0;
  static final List<(String?, Completer<void>)> _waiting = [];
  static final Map<String, Completer<String?>> _pendingLinks = {};
  static final Map<String, Completer<String?>> _pendingPublic = {};
  static Timer? _batchTimer;
  static Timer? _publicTimer;

  /// The photo's bytes: from memory, then the phone, then R2.
  /// [public] asks as a guest: only photos a listed school shows publicly.
  static Future<Uint8List?> bytesOf(String key, {bool public = false}) {
    final hit = _memory[key];
    if (hit != null) return Future.value(hit);
    final going = _inFlight[key];
    if (going != null) {
      _bump(key);
      return going;
    }
    return _inFlight[key] = _load(key, public).whenComplete(() => _inFlight.remove(key));
  }

  static Future<Uint8List?> _load(String key, bool public) async {
    final file = await _cacheFile(key);
    if (file != null && await file.exists()) {
      final b = await file.readAsBytes();
      _remember(key, b);
      return b;
    }
    final link = await _linkFor(key, public);
    if (link == null) return null;
    // Old passports can be 300-500 KB and mobile data is often slow, so each
    // photo gets 90 seconds once its turn comes (time spent waiting in the
    // queue does not count), and one more try if the first is cut off.
    Future<http.Response> fetch() => _inTurn(
          () => _http.get(Uri.parse(link)).timeout(const Duration(seconds: 90)),
          key: key,
        );
    http.Response res;
    try {
      res = await fetch();
    } catch (_) {
      res = await fetch();
    }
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

  /// Tests only: puts a photo in memory, as if it had been downloaded.
  @visibleForTesting
  static void debugRemember(String key, Uint8List bytes) => _remember(key, bytes);

  /// Tests only: runs [job] through the download queue.
  @visibleForTesting
  static Future<T> debugInTurn<T>(Future<T> Function() job) => _inTurn(job);

  /// Runs [job] once a download slot is free (see [_maxDownloads]).
  static Future<T> _inTurn<T>(Future<T> Function() job, {String? key}) async {
    if (_downloading < _maxDownloads) {
      _downloading++;
    } else {
      final turn = Completer<void>();
      _waiting.add((key, turn));
      await turn.future; // the slot is handed over, so the count stays as it is
    }
    try {
      return await job();
    } finally {
      if (_waiting.isNotEmpty) {
        _waiting.removeLast().$2.complete();
      } else {
        _downloading--;
      }
    }
  }

  /// A photo asked for again while it waits (shown somewhere new, such as a
  /// profile) goes to the front of the line.
  static void _bump(String key) {
    final i = _waiting.indexWhere((w) => w.$1 == key);
    if (i >= 0 && i != _waiting.length - 1) _waiting.add(_waiting.removeAt(i));
  }

  /// Keeps recent photos in memory, up to [_memoryBudget] bytes in all.
  static void _remember(String key, Uint8List b) {
    final old = _memory.remove(key);
    if (old != null) _memoryBytes -= old.length;
    while (_memory.isNotEmpty && _memoryBytes + b.length > _memoryBudget) {
      final first = _memory.keys.first;
      _memoryBytes -= _memory.remove(first)!.length;
    }
    _memory[key] = b;
    _memoryBytes += b.length;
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

  // ------------------------------------------------------------ small copies

  /// Avatars and logos are shown small, so a small copy of each photo is kept
  /// beside the full one. After the first load a list then reads and decodes
  /// a few KB per photo instead of the whole passport (old ones are
  /// 300-500 KB), so the photos show at once. Made once per photo; the full
  /// photo stays as it is for profiles, ID cards and reports.
  static const _thumbSides = {96, 192};
  static Future<void> _thumbQueue = Future.value();
  static final Set<String> _thumbing = {};

  static Future<File?> _thumbFile(String key, int side) async {
    final full = await _cacheFile(key);
    if (full == null) return null;
    final name = full.path.split(RegExp(r'[\\/]')).last;
    return File('${full.parent.path}/small/${side}_$name');
  }

  /// The kept small copy of [key] for [side], or null if there is none yet.
  static Future<Uint8List?> thumbOf(String key, int side) async {
    if (!_thumbSides.contains(side)) return null;
    try {
      final f = await _thumbFile(key, side);
      if (f != null && await f.exists()) return await f.readAsBytes();
    } catch (_) {}
    return null;
  }

  /// Removes a small copy that could not be shown (the full photo is used).
  static Future<void> dropThumb(String key, int side) async {
    try {
      final f = await _thumbFile(key, side);
      if (f != null && await f.exists()) await f.delete();
    } catch (_) {}
  }

  /// Makes the small copy from the [full] photo, one photo at a time and
  /// after it has been shown, so it never slows the screen down.
  static void saveThumb(String key, int side, Uint8List full) {
    if (kIsWeb || !_thumbSides.contains(side) || !_thumbing.add('$side:$key')) return;
    _thumbQueue = _thumbQueue.then((_) async {
      // Lets the photo on screen decode first.
      await Future<void>.delayed(const Duration(milliseconds: 250));
      try {
        final f = await _thumbFile(key, side);
        if (f == null || await f.exists()) return;
        var shrunk = false;
        final codec = await ui.instantiateImageCodecWithSize(
          await ui.ImmutableBuffer.fromUint8List(full),
          getTargetSize: (int w, int h) {
            if (w <= side || h <= side) return const ui.TargetImageSize();
            shrunk = true;
            return w <= h ? ui.TargetImageSize(width: side) : ui.TargetImageSize(height: side);
          },
        );
        final frame = await codec.getNextFrame();
        codec.dispose();
        final png = shrunk ? await frame.image.toByteData(format: ui.ImageByteFormat.png) : null;
        frame.image.dispose();
        // Kept only when it is smaller than the photo itself.
        if (png == null || png.lengthInBytes >= full.length) return;
        await f.parent.create(recursive: true);
        await f.writeAsBytes(png.buffer.asUint8List(), flush: true);
      } catch (_) {
      } finally {
        _thumbing.remove('$side:$key');
      }
    });
  }

  /// Keys asked for within 40 ms go to the server in one call.
  static Future<String?> _linkFor(String key, bool public) {
    if (public) {
      final c = _pendingPublic.putIfAbsent(key, () => Completer<String?>());
      _publicTimer ??= Timer(const Duration(milliseconds: 40), () => _flush(true));
      return c.future;
    }
    final c = _pendingLinks.putIfAbsent(key, () => Completer<String?>());
    _batchTimer ??= Timer(const Duration(milliseconds: 40), () => _flush(false));
    return c.future;
  }

  static Future<void> _flush(bool public) async {
    final pending = public ? _pendingPublic : _pendingLinks;
    if (public) {
      _publicTimer = null;
    } else {
      _batchTimer = null;
    }
    final batch = Map.of(pending);
    pending.clear();
    final keys = batch.keys.toList();
    for (var i = 0; i < keys.length; i += 100) {
      final part = keys.sublist(i, i + 100 > keys.length ? keys.length : i + 100);
      Map<String, dynamic> urls = {};
      try {
        Future<http.Response> ask() async => _http
            .post(
              Uri.parse(_endpoint(public ? 'public_view' : 'view')),
              headers: public
                  ? _guestHeaders()
                  : await _freshHeaders(contentType: 'application/json'),
              body: jsonEncode({'keys': part}),
            )
            .timeout(const Duration(seconds: 20));
        var res = await ask();
        // The sign-in expired while the app was in the background: renew it
        // and ask once more instead of leaving the photos blank.
        if (!public && res.statusCode == 401) {
          await _renewSession();
          res = await ask();
        }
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

  /// A picture for the school's public page or a post (R2 only: there is no
  /// old bucket for these). Admins only; returns the R2 key.
  static Future<String> uploadPublic({required Uint8List bytes, required String schoolId, int maxSide = 1200}) async {
    final data = compress(bytes, maxSide: maxSide);
    final http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('${_endpoint('upload')}&kind=$kindPublic&school_id=$schoolId'),
            headers: _headers(contentType: 'image/jpeg'),
            body: data,
          )
          .timeout(const Duration(seconds: 60));
    } catch (_) {
      throw PhotoStoreException('Could not reach the server. Check your connection.');
    }
    if (res.statusCode == 200) {
      final key = (jsonDecode(res.body) as Map)['key']?.toString();
      if (isR2(key)) {
        _remember(key!, data);
        return key;
      }
    }
    throw PhotoStoreException(_message(res));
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

  /// Guests have no session: the public key is enough for public_view.
  static Map<String, String> _guestHeaders() {
    final key = supabaseAnonKey;
    return {
      'Authorization': 'Bearer $key',
      'apikey': key,
      'Content-Type': 'application/json',
    };
  }

  static Future<void>? _renewing;

  /// Renews the sign-in once, even when many photos ask at the same time.
  static Future<void> _renewSession() {
    return _renewing ??= () async {
      try {
        await _client.auth.refreshSession().timeout(const Duration(seconds: 15));
      } catch (_) {
      } finally {
        _renewing = null;
      }
    }();
  }

  /// Like [_headers], but renews a sign-in that has run out first.
  static Future<Map<String, String>> _freshHeaders({String? contentType}) async {
    final s = _client.auth.currentSession;
    if (s == null || s.isExpired) await _renewSession();
    return _headers(contentType: contentType);
  }

  static Map<String, String> _headers({String? contentType}) {
    final token = _client.auth.currentSession?.accessToken;
    if (token == null) throw PhotoStoreException('Please sign in again.');
    return {
      'Authorization': 'Bearer $token',
      'apikey': supabaseAnonKey,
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
///
/// It is decoded only as large as the space it is shown in (rounded up to a
/// few fixed steps), so a 48-pixel avatar does not decode a full-size photo.
/// The bytes kept on the phone are the full photo, whatever size is shown.
@immutable
class R2Image extends ImageProvider<R2Image> {
  final String key;
  final bool public;

  /// Shortest side to decode to, in pixels; null decodes the photo as it is.
  final int? decodeSide;
  const R2Image(this.key, {this.public = false, this.decodeSide});

  static const _steps = [96, 192, 384, 768];

  @override
  Future<R2Image> obtainKey(ImageConfiguration configuration) {
    if (decodeSide != null) return SynchronousFuture<R2Image>(this);
    final size = configuration.size;
    int? side;
    if (size != null && !size.isEmpty && size.isFinite) {
      final px = size.shortestSide * (configuration.devicePixelRatio ?? 1.0);
      for (final s in _steps) {
        if (px <= s) {
          side = s;
          break;
        }
      }
    }
    return SynchronousFuture<R2Image>(
      side == null ? this : R2Image(key, public: public, decodeSide: side),
    );
  }

  @override
  ImageStreamCompleter loadImage(R2Image key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      // [key] is what obtainKey returned: it carries the decode size.
      codec: key._codec(decode),
      scale: 1.0,
      debugLabel: key.key,
    );
  }

  Future<ui.Codec> _codec(ImageDecoderCallback decode) async {
    final side = decodeSide;
    // Shown small: use the kept small copy when there is one.
    if (side != null) {
      final small = await PhotoStore.thumbOf(key, side);
      if (small != null) {
        try {
          return await decode(await ui.ImmutableBuffer.fromUint8List(small));
        } catch (_) {
          await PhotoStore.dropThumb(key, side); // damaged: use the full photo
        }
      }
    }
    final bytes = await PhotoStore.bytesOf(key, public: public);
    if (bytes == null) {
      throw StateError('Photo not available: $key');
    }
    if (side != null) PhotoStore.saveThumb(key, side, bytes);
    return decode(
      await ui.ImmutableBuffer.fromUint8List(bytes),
      getTargetSize: side == null
          ? null
          : (int w, int h) {
              // Only ever shrink, keeping the shape: the shorter side becomes
              // [side], which covers the space whether it is cropped or fitted.
              if (w <= side || h <= side) return const ui.TargetImageSize();
              return w <= h ? ui.TargetImageSize(width: side) : ui.TargetImageSize(height: side);
            },
    );
  }

  @override
  bool operator ==(Object other) =>
      other is R2Image && other.key == key && other.public == public && other.decodeSide == decodeSide;

  @override
  int get hashCode => Object.hash(key, public, decodeSide);
}
