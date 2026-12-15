import 'dart:io';

import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform, debugPrint, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'apk_downloader.dart';

enum InstallStart { started, needsPermission, failed }

/// Downloads the new APK inside the app and hands it to Android's installer.
/// Android only: everywhere else (and on Android 6 or older) the update
/// screen keeps the old "open the download link" button.
class InAppUpdater {
  InAppUpdater._();

  static const _channel = MethodChannel('trideta/app_update');
  static const _package = 'com.skynex.trideta';
  static ApkDownloader? _downloader;

  /// Tests point the downloader at a temporary folder.
  static set downloaderForTest(ApkDownloader d) => _downloader = d;

  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// True when this copy of Trideta is the 32-bit APK (for 32-bit phones,
  /// such as many Android Go phones). Read from the Dart runtime, which names
  /// the phone type the app was built for, e.g. `on "android_arm"`.
  static bool get isArm32Build => _android && dartTarget(Platform.version) == 'android_arm';

  /// The build target in a Dart version string (`... on "android_arm64"`).
  @visibleForTesting
  static String dartTarget(String version) => RegExp(r'on "([a-z0-9_]+)"').firstMatch(version)?.group(1) ?? '';

  /// The update link for this copy of the app. The 32-bit APK sits next to
  /// the normal one with `-arm32` before `.apk`
  /// (`.../trideta.apk` -> `.../trideta-arm32.apk`), so 32-bit phones stay on
  /// 32-bit updates. The 64-bit app, and links that aren't an APK file (such
  /// as a Play Store page), are left exactly as they are.
  static String? updateUrlForThisBuild(String? url) => isArm32Build ? arm32Url(url) : url;

  @visibleForTesting
  static String? arm32Url(String? url) {
    if (url == null) return null;
    final trimmed = url.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme) return url;
    final path = uri.path;
    final lower = path.toLowerCase();
    if (!lower.endsWith('.apk') || lower.endsWith('-arm32.apk')) return url;
    return uri.replace(path: '${path.substring(0, path.length - 4)}-arm32.apk').toString();
  }

  static Future<bool> supported() async {
    if (!_android) return false;
    try {
      return await _channel.invokeMethod<bool>('supported') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<ApkDownloader> downloader() async {
    if (_downloader != null) return _downloader!;
    final cache = await getTemporaryDirectory(); // Android: context.cacheDir
    return _downloader = ApkDownloader(Directory('${cache.path}${Platform.pathSeparator}updates'));
  }

  /// Removes downloads that are already installed. Safe to call on every start.
  static Future<void> cleanUp() async {
    if (!_android) return;
    try {
      final pkg = await PackageInfo.fromPlatform();
      final build = int.tryParse(pkg.buildNumber) ?? 0;
      await (await downloader()).cleanUpTo(build);
    } catch (e) {
      debugPrint('Update clean-up skipped: $e');
    }
  }

  /// Checks the downloaded file is Trideta and newer than this build.
  /// A bad file is deleted so the next try downloads it again.
  static Future<String?> verify(File apk, int build) async {
    try {
      final info = await _channel.invokeMapMethod<String, dynamic>('apkInfo', {'path': apk.path});
      final pkg = await PackageInfo.fromPlatform();
      final current = int.tryParse(pkg.buildNumber) ?? 0;
      final code = (info?['versionCode'] as num?)?.toInt() ?? 0;
      if (info == null || info['package'] != _package) {
        await (await downloader()).discard(build);
        return 'The downloaded file is damaged. Tap Try again to download it again.';
      }
      if (code <= current) {
        await (await downloader()).discard(build);
        return 'The download is not newer than this version. Tap Try again.';
      }
      return null;
    } catch (e) {
      debugPrint('Update check of the file failed: $e');
      return null; // Android's installer still checks the signature itself.
    }
  }

  static Future<bool> canInstall() async {
    try {
      return await _channel.invokeMethod<bool>('canInstall') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openInstallSettings() async {
    try {
      await _channel.invokeMethod('openInstallSettings');
    } catch (_) {}
  }

  static Future<InstallStart> install(File apk) async {
    if (!await canInstall()) return InstallStart.needsPermission;
    try {
      await _channel.invokeMethod('install', {'path': apk.path});
      return InstallStart.started;
    } catch (e) {
      debugPrint('Could not open the installer: $e');
      return InstallStart.failed;
    }
  }
}
