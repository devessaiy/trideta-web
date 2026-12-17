import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Progress of an update download.
class DownloadProgress {
  final int received;
  final int? total;
  const DownloadProgress(this.received, this.total);
  double? get fraction => (total == null || total == 0) ? null : (received / total!).clamp(0.0, 1.0);
}

class ApkDownloadException implements Exception {
  final String message;

  /// The server's answer when it refused the file (such as 404), else null.
  final int? status;
  const ApkDownloadException(this.message, {this.status});
  @override
  String toString() => message;
}

/// Downloads the update APK into [dir] so it survives the app being closed:
///
/// * the file is written to `trideta-<build>.apk.part` and only renamed to
///   `trideta-<build>.apk` once every byte has arrived, so a half download is
///   never mistaken for a whole one;
/// * a later call continues a half download with an HTTP Range request (saves
///   the parents' data), and starts over if the server ignores the range;
/// * a finished file is reused straight away (no second download);
/// * redirects (GitHub's latest/download link) are followed by hand so the
///   Range header is kept on the final request.
///
/// Pure Dart (no Flutter), so it can be tested with a local server.
class ApkDownloader {
  final Directory dir;
  final http.Client Function() clientFactory;
  final Duration stallTimeout;

  ApkDownloader(this.dir, {http.Client Function()? clientFactory, this.stallTimeout = const Duration(seconds: 40)})
    : clientFactory = clientFactory ?? http.Client.new;

  File apkFor(int build) => File('${dir.path}${Platform.pathSeparator}trideta-$build.apk');
  File _partFor(int build) => File('${apkFor(build).path}.part');
  File _metaFor(int build) => File('${dir.path}${Platform.pathSeparator}trideta-$build.json');

  /// Which address a half download came from, so it is only ever continued
  /// from that same file (a phone-type APK and the one-for-all APK differ).
  File _partUrlFor(int build) => File('${dir.path}${Platform.pathSeparator}trideta-$build.part.json');

  Future<String?> _partUrl(int build) async {
    try {
      final m = jsonDecode(await _partUrlFor(build).readAsString());
      return m is Map ? m['url']?.toString() : null;
    } catch (_) {
      return null;
    }
  }

  /// The finished download for [build], if there is one.
  Future<File?> completed(int build) async {
    final f = apkFor(build);
    if (!await f.exists()) return null;
    try {
      final meta = jsonDecode(await _metaFor(build).readAsString()) as Map<String, dynamic>;
      final total = (meta['total'] as num?)?.toInt();
      if (total != null && await f.length() != total) {
        await _delete(build);
        return null;
      }
    } catch (_) {
      // No record of the size: the file was renamed only after a full
      // download, so it is still complete.
    }
    return f;
  }

  /// Bytes already on the phone for [build] (finished or half done).
  Future<int> bytesSoFar(int build) async {
    final done = await completed(build);
    if (done != null) return done.length();
    final part = _partFor(build);
    return await part.exists() ? part.length() : 0;
  }

  Future<File> download(String url, int build, {void Function(DownloadProgress)? onProgress}) async {
    final existing = await completed(build);
    if (existing != null) {
      final n = await existing.length();
      onProgress?.call(DownloadProgress(n, n));
      return existing;
    }
    await dir.create(recursive: true);
    await removeOthers(keep: build);

    final part = _partFor(build);
    int have = await part.exists() ? await part.length() : 0;
    if (have > 0 && await _partUrl(build) != url) {
      // Half of a different file (or of unknown origin): never mix the two.
      await part.delete().catchError((_) => part);
      have = 0;
    }
    await _partUrlFor(build).writeAsString(jsonEncode({'url': url}));

    final client = clientFactory();
    try {
      var uri = Uri.parse(url);
      http.StreamedResponse? res;
      for (var hop = 0; hop < 8; hop++) {
        final req = http.Request('GET', uri)..followRedirects = false;
        if (have > 0) req.headers['Range'] = 'bytes=$have-';
        res = await client.send(req).timeout(const Duration(seconds: 30));
        if (res.statusCode >= 300 && res.statusCode < 400 && res.headers['location'] != null) {
          await res.stream.drain<void>();
          uri = uri.resolve(res.headers['location']!);
          res = null;
          continue;
        }
        break;
      }
      if (res == null) throw const ApkDownloadException('The download link kept redirecting.');

      int? total;
      bool append = false;
      if (res.statusCode == 206) {
        // Content-Range: bytes 1000-36999999/37000000
        final cr = res.headers['content-range'] ?? '';
        final m = RegExp(r'bytes (\d+)-\d+/(\d+)').firstMatch(cr);
        if (m == null || int.parse(m.group(1)!) != have) {
          // Not the part we asked for: start again cleanly.
          await res.stream.drain<void>();
          await part.delete().catchError((_) => part);
          return await download(url, build, onProgress: onProgress);
        }
        total = int.parse(m.group(2)!);
        append = true;
      } else if (res.statusCode == 200) {
        total = res.contentLength;
        have = 0; // The server sent the whole file: start over.
      } else if (res.statusCode == 416 && have > 0) {
        // The half file is bigger than the server's file: start again.
        await res.stream.drain<void>();
        await part.delete().catchError((_) => part);
        return await download(url, build, onProgress: onProgress);
      } else {
        await res.stream.drain<void>();
        throw ApkDownloadException('The update server answered ${res.statusCode}.', status: res.statusCode);
      }

      final sink = part.openWrite(mode: append ? FileMode.append : FileMode.write);
      var received = have;
      onProgress?.call(DownloadProgress(received, total));
      var lastReport = DateTime.now();
      try {
        await for (final chunk in res.stream.timeout(stallTimeout)) {
          sink.add(chunk);
          received += chunk.length;
          final now = DateTime.now();
          if (now.difference(lastReport).inMilliseconds > 120) {
            lastReport = now;
            onProgress?.call(DownloadProgress(received, total));
          }
        }
      } on TimeoutException {
        throw const ApkDownloadException('The connection stopped. Tap Try again to continue where it stopped.');
      } finally {
        await sink.flush();
        await sink.close();
      }

      final got = await part.length();
      if (total != null && got != total) {
        throw const ApkDownloadException('The download was cut off. Tap Try again to continue where it stopped.');
      }
      final apk = apkFor(build);
      if (await apk.exists()) await apk.delete();
      await part.rename(apk.path);
      await _metaFor(build).writeAsString(jsonEncode({'total': got, 'url': url}));
      try {
        await _partUrlFor(build).delete();
      } catch (_) {}
      onProgress?.call(DownloadProgress(got, got));
      return apk;
    } on SocketException {
      throw const ApkDownloadException('No internet connection. Tap Try again when you are back online.');
    } on HttpException {
      throw const ApkDownloadException('The connection stopped. Tap Try again to continue where it stopped.');
    } on http.ClientException {
      throw const ApkDownloadException('The connection stopped. Tap Try again to continue where it stopped.');
    } on TimeoutException {
      throw const ApkDownloadException('The update server is not answering. Tap Try again.');
    } finally {
      client.close();
    }
  }

  /// Throws away a download that turned out to be bad.
  Future<void> discard(int build) => _delete(build);

  /// Deletes downloads for every build except [keep] (pass null to delete all).
  Future<void> removeOthers({int? keep}) async {
    if (!await dir.exists()) return;
    await for (final e in dir.list()) {
      final name = e.uri.pathSegments.isEmpty ? '' : e.uri.pathSegments.last;
      final m = RegExp(r'^trideta-(\d+)\.(apk|apk\.part|json|part\.json)$').firstMatch(name);
      if (m == null) continue;
      if (keep != null && int.parse(m.group(1)!) == keep) continue;
      try {
        await e.delete();
      } catch (_) {}
    }
  }

  /// After an update, removes downloads for this build and older ones.
  Future<void> cleanUpTo(int currentBuild) async {
    if (!await dir.exists()) return;
    await for (final e in dir.list()) {
      final name = e.uri.pathSegments.isEmpty ? '' : e.uri.pathSegments.last;
      final m = RegExp(r'^trideta-(\d+)\.').firstMatch(name);
      if (m != null && int.parse(m.group(1)!) <= currentBuild) {
        try {
          await e.delete();
        } catch (_) {}
      }
    }
  }

  Future<void> _delete(int build) async {
    for (final f in [apkFor(build), _partFor(build), _metaFor(build), _partUrlFor(build)]) {
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }
}

/// The update files to try for this phone, best first.
///
/// Each release has one APK per phone type (`trideta-arm64-v8a.apk` for
/// 64-bit phones, `trideta-armeabi-v7a.apk` for 32-bit ones, about half the
/// size) and the one-for-all `trideta.apk`. The phone type is the one the
/// app is running as now ([platform] is `Platform.version`, which ends in
/// `on "android_arm64"` or `on "android_arm"`), so the file always fits.
/// If the type is unknown, or [url] is not a `.../trideta.apk` link, only
/// [url] is tried. All files of a release carry the same build number.
List<String> updateUrlsFor(String url, {String? platform}) {
  final v = platform ?? Platform.version;
  final String? abi = v.contains('"android_arm64"')
      ? 'arm64-v8a'
      : v.contains('"android_arm"')
          ? 'armeabi-v7a'
          : null;
  final u = Uri.tryParse(url);
  if (abi == null || u == null || u.hasQuery || u.pathSegments.isEmpty || u.pathSegments.last != 'trideta.apk') {
    return [url];
  }
  final segs = [...u.pathSegments]..[u.pathSegments.length - 1] = 'trideta-$abi.apk';
  return [u.replace(pathSegments: segs).toString(), url];
}
