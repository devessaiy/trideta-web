import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trideta_v2/services/apk_downloader.dart';
import 'package:trideta_v2/services/in_app_updater.dart';
import 'package:trideta_v2/widgets/update_panel.dart';

/// Pretends to be the Android side of the in-app updater.
class FakeAndroid {
  bool supported = true;
  bool canInstall = false;
  int apkVersion = 16;
  String apkPackage = 'com.skynex.trideta';
  final calls = <String>[];

  void attach() {
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('trideta/app_update'), (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'supported':
          return supported;
        case 'canInstall':
          return canInstall;
        case 'apkInfo':
          return {'package': apkPackage, 'versionCode': apkVersion};
        case 'install':
        case 'openInstallSettings':
          return true;
      }
      return null;
    });
    // PackageInfo.fromPlatform: this phone runs build 15.
    m.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/package_info'),
      (call) async => {'appName': 'Trideta', 'packageName': 'com.skynex.trideta', 'version': '2.2.4', 'buildNumber': '15'},
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late FakeAndroid android;
  const url = 'https://example.com/trideta.apk';

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('upd');
    InAppUpdater.downloaderForTest = ApkDownloader(tmp);
    android = FakeAndroid()..attach();
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  File finished() {
    final f = File('${tmp.path}/trideta-16.apk')..writeAsBytesSync(List.filled(1000, 1));
    File('${tmp.path}/trideta-16.json').writeAsStringSync('{"total":1000}');
    return f;
  }

  test('old Android or no download link: the browser download is offered', () async {
    android.supported = false;
    expect((await UpdateDecisions.firstStep(url, 16)).step, UpdateStep.browserOnly);
    android.supported = true;
    expect((await UpdateDecisions.firstStep(null, 16)).step, UpdateStep.browserOnly);
    expect((await UpdateDecisions.firstStep(url, null)).step, UpdateStep.browserOnly);
    expect((await UpdateDecisions.firstStep('http://insecure/trideta.apk', 16)).step, UpdateStep.browserOnly);
  });

  test('nothing downloaded yet: the Update now button', () async {
    expect((await UpdateDecisions.firstStep(url, 16)).step, UpdateStep.idle);
  });

  test('app closed half way through the download: it carries on by itself next time', () async {
    File('${tmp.path}/trideta-16.apk.part').writeAsBytesSync(List.filled(500, 1));
    expect((await UpdateDecisions.firstStep(url, 16)).step, UpdateStep.downloading);
  });

  test('app closed after the download: next time it goes straight to Install update', () async {
    final f = finished();
    final s = await UpdateDecisions.firstStep(url, 16);
    expect(s.step, UpdateStep.ready);
    expect(File(s.apk!.path).absolute.uri, File(f.path).absolute.uri);
  });

  test('first install asks for the one-time permission; once allowed it installs', () async {
    final f = finished();
    expect(await UpdateDecisions.installStep(f), UpdateStep.permission);
    expect(android.calls.contains('install'), isFalse);
    android.canInstall = true; // the parent turned "Allow from this source" on
    expect(await UpdateDecisions.installStep(f), UpdateStep.installing);
    expect(android.calls.contains('install'), isTrue);
  });

  test('a cancelled install can simply be tried again (no loop, file kept)', () async {
    android.canInstall = true;
    final f = finished();
    expect(await UpdateDecisions.installStep(f), UpdateStep.installing);
    // Parent pressed Cancel in Android's installer and came back; app reopened.
    expect((await UpdateDecisions.firstStep(url, 16)).step, UpdateStep.ready);
    expect(await UpdateDecisions.installStep(f), UpdateStep.installing);
  });

  test('a file that is missing goes back to Update now', () async {
    expect(await UpdateDecisions.installStep(File('${tmp.path}/gone.apk')), UpdateStep.idle);
  });

  test('a downloaded file that is not a newer Trideta is refused and deleted', () async {
    final f = finished();
    android.apkPackage = 'com.someone.else';
    expect(await InAppUpdater.verify(f, 16), isNotNull);
    expect(f.existsSync(), isFalse);

    final g = finished();
    android.apkPackage = 'com.skynex.trideta';
    android.apkVersion = 15; // same as the installed build
    expect(await InAppUpdater.verify(g, 16), isNotNull);
    expect(g.existsSync(), isFalse);

    final h = finished();
    android.apkVersion = 16;
    expect(await InAppUpdater.verify(h, 16), isNull);
    expect(h.existsSync(), isTrue);
  });
}
