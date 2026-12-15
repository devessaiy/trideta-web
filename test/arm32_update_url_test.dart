import 'package:flutter_test/flutter_test.dart';
import 'package:trideta_v2/services/in_app_updater.dart';

void main() {
  group('arm32Url', () {
    test('GitHub latest link gets -arm32', () {
      expect(
        InAppUpdater.arm32Url('https://github.com/devessaiy/trideta-web/releases/latest/download/trideta.apk'),
        'https://github.com/devessaiy/trideta-web/releases/latest/download/trideta-arm32.apk',
      );
    });

    test('query string is kept', () {
      expect(
        InAppUpdater.arm32Url('https://example.com/a/trideta.apk?x=1'),
        'https://example.com/a/trideta-arm32.apk?x=1',
      );
    });

    test('already -arm32 is left alone', () {
      const u = 'https://example.com/trideta-arm32.apk';
      expect(InAppUpdater.arm32Url(u), u);
    });

    test('Play Store link is left alone', () {
      const u = 'https://play.google.com/store/apps/details?id=com.skynex.trideta';
      expect(InAppUpdater.arm32Url(u), u);
    });

    test('null and junk are left alone', () {
      expect(InAppUpdater.arm32Url(null), isNull);
      expect(InAppUpdater.arm32Url('not a link'), 'not a link');
    });
  });

  group('dartTarget', () {
    test('reads the phone type from the Dart version', () {
      expect(InAppUpdater.dartTarget('3.13.0 (stable) (Tue Dec 1 2026) on "android_arm"'), 'android_arm');
      expect(InAppUpdater.dartTarget('3.13.0 (stable) (Tue Dec 1 2026) on "android_arm64"'), 'android_arm64');
      expect(InAppUpdater.dartTarget('weird'), '');
    });
  });

  test('the test machine is not treated as a 32-bit phone', () {
    // Tests run on a 64-bit computer, so the link is always unchanged.
    expect(InAppUpdater.updateUrlForThisBuild('https://example.com/trideta.apk'), 'https://example.com/trideta.apk');
  });
}
