import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform, debugPrint;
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
