import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform, debugPrint;
import 'package:gal/gal.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trideta_v2/services/in_app_updater.dart';

/// The phone permissions Trideta really uses on Android, and their state.
///
/// Only permissions the app already declares AND uses are here:
/// - notifications: school alerts and payment messages (Android 13+ asks;
///   older phones allow them without a question)
/// - camera: scanning the staff check-in QR code, taking passport photos
/// - gallery: saving ID cards, QR codes and pictures to the phone's gallery
///   (only older Android versions ask; newer ones need no permission)
/// - Bluetooth: printing receipts on a Bluetooth printer (Android 12+ asks)
/// - installs: installing Trideta updates downloaded inside the app
///   ("Install unknown apps"; Android has no pop-up for this, only a
///   settings page)
///
/// Not asked, on purpose: location (declared but nothing uses it), phone
/// (calls open the dialer, which needs no permission), biometrics and
/// vibration (allowed without a question).
enum PermKind { notifications, camera, gallery, bluetooth, installs }

enum PermState {
  /// Allowed.
  granted,

  /// Not allowed yet; Android will show its pop-up when asked.
  askable,

  /// Android will no longer show its pop-up (refused twice or "Don't ask
  /// again"), or this permission has no pop-up at all: only the settings
  /// page can allow it.
  settings,
}

class AppPermissions {
  static const _introKey = 'perm_intro_done';
  static String _blockedKey(PermKind k) => 'perm_blocked_${k.name}';

  /// Android phones only. The website and other platforms are not asked.
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static const List<PermKind> all = PermKind.values;

  static Permission? _runtime(PermKind k) => switch (k) {
        PermKind.notifications => Permission.notification,
        PermKind.camera => Permission.camera,
        PermKind.bluetooth => Permission.bluetoothConnect,
        PermKind.gallery || PermKind.installs => null,
      };

  /// The state of every permission. Never throws: on an error a permission
  /// counts as allowed, so this can never stop the app from opening.
  static Future<Map<PermKind, PermState>> check() async {
    final prefs = await SharedPreferences.getInstance();
    final out = <PermKind, PermState>{};
    for (final k in all) {
      try {
        out[k] = await _stateOf(k, prefs);
      } catch (e) {
        debugPrint('Permission check failed for ${k.name}: $e');
        out[k] = PermState.granted;
      }
    }
    return out;
  }

  static Future<PermState> _stateOf(PermKind k, SharedPreferences prefs) async {
    if (k == PermKind.installs) {
      return await InAppUpdater.canInstall()
          ? PermState.granted
          : PermState.settings;
    }
    if (k == PermKind.gallery) {
      if (await Gal.hasAccess(toAlbum: true)) return PermState.granted;
      return prefs.getBool(_blockedKey(k)) == true
          ? PermState.settings
          : PermState.askable;
    }
    final status = await _runtime(k)!.status;
    if (status.isGranted || status.isLimited || status.isProvisional) {
      return PermState.granted;
    }
    if (status.isPermanentlyDenied ||
        status.isRestricted ||
        prefs.getBool(_blockedKey(k)) == true) {
      return PermState.settings;
    }
    return PermState.askable;
  }

  /// Shows Android's pop-up for one permission and returns the new state.
  static Future<PermState> request(PermKind k) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      if (k == PermKind.installs) return await _stateOf(k, prefs);
      if (k == PermKind.gallery) {
        final ok = await Gal.requestAccess(toAlbum: true);
        if (ok) {
          await prefs.remove(_blockedKey(k));
          return PermState.granted;
        }
        // Refused: if a second ask also fails, only settings can allow it.
        final refusedBefore = prefs.getBool('perm_refused_${k.name}') == true;
        await prefs.setBool('perm_refused_${k.name}', true);
        if (refusedBefore) await prefs.setBool(_blockedKey(k), true);
        return refusedBefore ? PermState.settings : PermState.askable;
      }
      final status = await _runtime(k)!.request();
      if (status.isGranted || status.isLimited || status.isProvisional) {
        await prefs.remove(_blockedKey(k));
        return PermState.granted;
      }
      if (status.isPermanentlyDenied || status.isRestricted) {
        await prefs.setBool(_blockedKey(k), true);
        return PermState.settings;
      }
      return PermState.askable;
    } catch (e) {
      debugPrint('Permission request failed for ${k.name}: $e');
      return await _stateOf(k, prefs);
    }
  }

  /// Opens the settings page that can allow [k].
  static Future<void> openSettings(PermKind k) async {
    try {
      if (k == PermKind.installs) {
        await InAppUpdater.openInstallSettings();
      } else {
        await openAppSettings();
      }
    } catch (e) {
      debugPrint('Could not open settings: $e');
    }
  }

  /// True on the first open, and on any later open while something the app
  /// uses is still not allowed. False on the website and other platforms,
  /// and on any error (the app must always open).
  static Future<bool> needsPrompt() async {
    if (!supported) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_introKey) != true) return true;
      final states = await check();
      return states.values.any((s) => s != PermState.granted);
    } catch (e) {
      debugPrint('Permission prompt check failed: $e');
      return false;
    }
  }

  static Future<void> markIntroDone() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_introKey, true);
  }

  /// A blocked flag is cleared once the permission is allowed in settings.
  static Future<void> clearBlockedIfGranted(Map<PermKind, PermState> s) async {
    final prefs = await SharedPreferences.getInstance();
    for (final e in s.entries) {
      if (e.value == PermState.granted) {
        await prefs.remove(_blockedKey(e.key));
        await prefs.remove('perm_refused_${e.key.name}');
      }
    }
  }
}
