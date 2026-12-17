import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:trideta_v2/services/apk_downloader.dart';

/// A tiny stand-in for GitHub's release link: /latest redirects to /file,
/// which honours Range requests. Switches let a test drop the connection
/// half way or ignore Range.
class FakeServer {
  late HttpServer server;
  final Uint8List body;
  int dropAfter = -1; // when >= 0, the next /file response stops after this many bytes
  bool ignoreRange = false;
  int status = 200;
  final List<String?> ranges = [];
  int fileHits = 0;

  FakeServer(this.body);

  String get latest => 'http://127.0.0.1:${server.port}/latest';

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final res = req.response;
      if (req.uri.path == '/latest') {
        res.statusCode = 302;
        res.headers.set('location', '/file');
        await res.close();
        return;
      }
      fileHits++;
      final range = req.headers.value('range');
      ranges.add(range);
      if (status != 200) {
        res.statusCode = status;
        await res.close();
        return;
      }
      var start = 0;
      if (range != null && !ignoreRange) {
        start = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
        if (start >= body.length) {
          res.statusCode = 416;
          await res.close();
          return;
        }
        res.statusCode = 206;
        res.headers.set('content-range', 'bytes $start-${body.length - 1}/${body.length}');
      }
      final slice = body.sublist(start);
      res.contentLength = slice.length;
      if (dropAfter >= 0) {
        final cut = dropAfter;
        dropAfter = -1;
        final sock = await res.detachSocket();
        sock.add(slice.sublist(0, cut));
        await sock.flush();
        sock.destroy();
        return;
      }
      res.add(slice);
      await res.close();
    });
  }

  Future<void> stop() => server.close(force: true);
}

void main() {
  late Directory tmp;
  late FakeServer srv;
  final body = Uint8List.fromList(List.generate(300000, (i) => (i * 7 + 3) % 256));

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('apkdl');
    srv = FakeServer(body);
    await srv.start();
  });

  tearDown(() async {
    await srv.stop();
    await tmp.delete(recursive: true);
  });

  test('downloads through the redirect and keeps every byte', () async {
    final d = ApkDownloader(tmp);
    final progress = <double?>[];
    final f = await d.download(srv.latest, 16, onProgress: (p) => progress.add(p.fraction));
    expect(await f.readAsBytes(), body);
    expect(f.path.endsWith('trideta-16.apk'), isTrue);
    expect(progress.last, 1.0);
    expect(await File('${f.path}.part').exists(), isFalse);
  });

  test('a dropped connection keeps the half file and the next try resumes it', () async {
    final d = ApkDownloader(tmp);
    srv.dropAfter = 120000;
    await expectLater(d.download(srv.latest, 16), throwsA(isA<ApkDownloadException>()));
    expect(await d.completed(16), isNull, reason: 'a half download must never count as finished');
    expect(await d.bytesSoFar(16), 120000);

    // App closed and opened again: a new downloader on the same folder.
    final again = ApkDownloader(tmp);
    final f = await again.download(srv.latest, 16);
    expect(srv.ranges.last, 'bytes=120000-');
    expect(await f.readAsBytes(), body);
  });

  test('if the server ignores the resume request it starts over cleanly', () async {
    final d = ApkDownloader(tmp);
    srv.dropAfter = 50000;
    await expectLater(d.download(srv.latest, 16), throwsA(isA<ApkDownloadException>()));
    srv.ignoreRange = true;
    final f = await d.download(srv.latest, 16);
    expect(await f.readAsBytes(), body);
  });

  test('a finished download is reused without downloading again', () async {
    final d = ApkDownloader(tmp);
    await d.download(srv.latest, 16);
    final hits = srv.fileHits;
    final f = await ApkDownloader(tmp).download(srv.latest, 16);
    expect(srv.fileHits, hits);
    expect(await f.readAsBytes(), body);
  });

  test('a finished file with the wrong size is thrown away and downloaded again', () async {
    final d = ApkDownloader(tmp);
    final f = await d.download(srv.latest, 16);
    await f.writeAsBytes(body.sublist(0, 1000)); // damaged on the phone
    expect(await d.completed(16), isNull);
    final again = await d.download(srv.latest, 16);
    expect(await again.readAsBytes(), body);
  });

  test('a server error is reported, not saved', () async {
    srv.status = 404;
    final d = ApkDownloader(tmp);
    await expectLater(d.download(srv.latest, 16), throwsA(isA<ApkDownloadException>()));
    expect(await d.completed(16), isNull);
  });

  test('old downloads are cleaned up', () async {
    final d = ApkDownloader(tmp);
    await d.download(srv.latest, 15);
    await d.download(srv.latest, 16); // a newer build replaces the older file
    expect(await d.apkFor(15).exists(), isFalse);
    await d.cleanUpTo(16); // after updating to 16
    expect(await d.apkFor(16).exists(), isFalse);
  });

  test('a half download is never continued from a different file', () async {
    final d = ApkDownloader(tmp);
    srv.dropAfter = 120000;
    await expectLater(d.download(srv.latest, 16), throwsA(isA<ApkDownloadException>()));
    expect(await d.bytesSoFar(16), 120000);
    // Same build, another address (the one-for-all file after the phone-type one).
    final other = 'http://127.0.0.1:${srv.server.port}/file';
    final f = await d.download(other, 16);
    expect(srv.ranges.last, isNull, reason: 'must start over, not resume');
    expect(await f.readAsBytes(), body);
  });

  test('a refused file reports the server answer', () async {
    final d = ApkDownloader(tmp);
    srv.status = 404;
    await expectLater(
      d.download(srv.latest, 16),
      throwsA(isA<ApkDownloadException>().having((e) => e.status, 'status', 404)),
    );
  });

  group('updateUrlsFor', () {
    const url = 'https://github.com/devessaiy/trideta-web/releases/latest/download/trideta.apk';
    test('64-bit phone: its own file first, then the one-for-all file', () {
      expect(updateUrlsFor(url, platform: '3.10.0 (stable) on "android_arm64"'), [
        'https://github.com/devessaiy/trideta-web/releases/latest/download/trideta-arm64-v8a.apk',
        url,
      ]);
    });
    test('32-bit phone: its own file first, then the one-for-all file', () {
      expect(updateUrlsFor(url, platform: '3.10.0 (stable) on "android_arm"'), [
        'https://github.com/devessaiy/trideta-web/releases/latest/download/trideta-armeabi-v7a.apk',
        url,
      ]);
    });
    test('unknown phone type or another kind of link: only the given link', () {
      expect(updateUrlsFor(url, platform: '3.10.0 (stable) on "android_x64"'), [url]);
      expect(updateUrlsFor(url, platform: '3.10.0 (stable) on "windows_x64"'), [url]);
      const store = 'https://example.com/get?app=trideta';
      expect(updateUrlsFor(store, platform: 'on "android_arm64"'), [store]);
      const other = 'https://example.com/app.apk';
      expect(updateUrlsFor(other, platform: 'on "android_arm64"'), [other]);
    });
  });
}
