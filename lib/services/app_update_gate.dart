import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:trideta_v2/main.dart' show navigatorKey;
import 'package:trideta_v2/screens/auth/login_screen.dart';
import 'package:trideta_v2/services/in_app_updater.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/widgets/update_panel.dart';

/// What the running build has to do about updates.
enum UpdateRequirement {
  /// Up to date, or nothing is configured for this platform.
  none,

  /// A newer build exists; the user may skip it.
  optional,

  /// This build is below the minimum: the app stops until it is updated.
  required,
}

class AppUpdateInfo {
  final UpdateRequirement requirement;
  final String currentVersion;
  final String? latestVersion;
  final int? latestBuild;
  final String? updateUrl;
  final String? message;

  const AppUpdateInfo({
    required this.requirement,
    required this.currentVersion,
    this.latestVersion,
    this.latestBuild,
    this.updateUrl,
    this.message,
  });

  static const AppUpdateInfo none = AppUpdateInfo(
    requirement: UpdateRequirement.none,
    currentVersion: '',
  );
}

/// Forced-update check that works with or without the Play Store.
///
/// The rules live in the `public.app_release` table, one row per platform:
/// * `min_build`: builds below this number are blocked until updated.
/// * `latest_build`: builds below this number get a skippable prompt.
/// * `update_url`: where the Update button goes (Play Store link or a
///   direct APK link).
///
/// The build number is the part after `+` in pubspec.yaml's `version`
/// (`2.1.0+10` is build 10). Raise it for every release.
///
/// Safety: if the server can't be reached, the last rules this phone saw are
/// used, so a blocked build stays blocked offline. If there are no rules at
/// all (first run offline, or the table doesn't exist yet), the app opens
/// normally. A network problem never locks anyone out.
class AppUpdateGate {
  AppUpdateGate._();

  static const String _cacheKey = 'app_release_rules_v1';
  static const Duration _timeout = Duration(seconds: 4);
  static const Duration _resumeInterval = Duration(minutes: 30);

  static bool _ready = false;
  static bool _blocking = false;
  static bool _optionalShownThisRun = false;
  static DateTime? _lastCheck;

  static String? get _platformKey {
    if (kIsWeb) return null; // The web build is always the latest.
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      case TargetPlatform.windows:
        return 'windows';
      case TargetPlatform.macOS:
        return 'macos';
      case TargetPlatform.linux:
        return 'linux';
      default:
        return null;
    }
  }

  /// Call once Supabase is initialised. Never throws.
  static Future<AppUpdateInfo> check() async {
    try {
      return await _check();
    } catch (e) {
      debugPrint('Update check skipped: $e');
      return AppUpdateInfo.none;
    } finally {
      _ready = true;
      _lastCheck = DateTime.now();
    }
  }

  static Future<AppUpdateInfo> _check() async {
    final platform = _platformKey;
    if (platform == null) return AppUpdateInfo.none;

    final pkg = await PackageInfo.fromPlatform();
    final int currentBuild = int.tryParse(pkg.buildNumber) ?? 0;
    final String currentVersion = '${pkg.version} (${pkg.buildNumber})';
    // Delete update downloads that are already installed (frees ~35 MB).
    unawaited(InAppUpdater.cleanUp());

    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic>? rules;

    try {
      final row = await Supabase.instance.client
          .from('app_release')
          .select('min_build, latest_build, latest_version, update_url, message')
          .eq('platform', platform)
          .maybeSingle()
          .timeout(_timeout);

      if (row == null) {
        await prefs.remove(_cacheKey);
      } else {
        rules = Map<String, dynamic>.from(row);
        await prefs.setString(_cacheKey, jsonEncode(rules));
      }
    } catch (e) {
      // Offline, slow, or the table isn't there yet: use the last known rules.
      debugPrint('Update rules not fetched ($e); using cached rules.');
      final cached = prefs.getString(_cacheKey);
      if (cached != null) {
        rules = Map<String, dynamic>.from(jsonDecode(cached) as Map);
      }
    }

    if (rules == null) {
      return AppUpdateInfo(
        requirement: UpdateRequirement.none,
        currentVersion: currentVersion,
      );
    }

    final int minBuild = (rules['min_build'] as num?)?.toInt() ?? 0;
    final int latestBuild = (rules['latest_build'] as num?)?.toInt() ?? 0;

    UpdateRequirement requirement = UpdateRequirement.none;
    if (currentBuild < minBuild) {
      requirement = UpdateRequirement.required;
    } else if (currentBuild < latestBuild) {
      requirement = UpdateRequirement.optional;
    }

    return AppUpdateInfo(
      requirement: requirement,
      currentVersion: currentVersion,
      latestVersion: rules['latest_version'] as String?,
      latestBuild: latestBuild > 0 ? latestBuild : null,
      updateUrl: rules['update_url'] as String?,
      message: rules['message'] as String?,
    );
  }

  /// Replaces everything on screen with the blocking update screen.
  static void block(AppUpdateInfo info) {
    if (_blocking) return;
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    _blocking = true;
    nav.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => ForceUpdateScreen(info: info)),
      (route) => false,
    );
  }

  /// Shows the skippable prompt at most once per app run.
  static void offerOptional(AppUpdateInfo info) {
    if (_optionalShownThisRun) return;
    _optionalShownThisRun = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = navigatorKey.currentContext;
      if (ctx == null) return;
      showDialog<void>(
        context: ctx,
        builder: (dialogCtx) => _OptionalUpdateDialog(info: info),
      );
    });
  }

  /// Applies a check result: block, prompt, or do nothing.
  static void apply(AppUpdateInfo info) {
    switch (info.requirement) {
      case UpdateRequirement.required:
        block(info);
      case UpdateRequirement.optional:
        offerOptional(info);
      case UpdateRequirement.none:
        break;
    }
  }

  /// Re-checks when the app comes back to the foreground, at most every
  /// 30 minutes, so people who never close the app are still caught.
  static Future<void> recheckOnResume() async {
    if (!_ready || _blocking) return;
    final last = _lastCheck;
    if (last != null && DateTime.now().difference(last) < _resumeInterval) {
      return;
    }
    final info = await check();
    if (info.requirement == UpdateRequirement.required) block(info);
  }

  static Future<void> openStore(String? url) async {
    final target = (url == null || url.trim().isEmpty) ? null : url.trim();
    if (target == null) return;
    final uri = Uri.tryParse(target);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('Could not open update link: $e');
    }
  }
}

/// The small, skippable "Update available" pop-up. The note in
/// `app_release.message` sits under a "What's new" row that starts closed
/// and opens when tapped.
class _OptionalUpdateDialog extends StatefulWidget {
  const _OptionalUpdateDialog({required this.info});

  final AppUpdateInfo info;

  @override
  State<_OptionalUpdateDialog> createState() => _OptionalUpdateDialogState();
}

class _OptionalUpdateDialogState extends State<_OptionalUpdateDialog> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final info = widget.info;
    final note = info.message?.trim() ?? '';
    final media = MediaQuery.of(context);
    return TDialog(
      title: 'Update available',
      icon: Icons.system_update_rounded,
      iconBackground: TD.pastel(2, d),
      message: 'A newer version of Trideta'
          '${info.latestVersion != null ? ' (${info.latestVersion})' : ''}'
          ' is ready. You can update now or later.',
      content: note.isEmpty
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  key: const ValueKey('whats-new-toggle'),
                  borderRadius: BorderRadius.circular(TD.rChip),
                  onTap: () => setState(() => _open = !_open),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: TD.mint(d),
                      borderRadius: BorderRadius.circular(TD.rChip),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.auto_awesome_rounded, size: 18, color: TD.ink(d)),
                        const SizedBox(width: 10),
                        Expanded(child: Text("What's new", style: TD.t(d).copyWith(fontSize: 15))),
                        Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: TD.ink(d)),
                      ],
                    ),
                  ),
                ),
                if (_open)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: media.size.height * 0.35),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                      child: Text(
                        note,
                        key: const ValueKey('whats-new-text'),
                        style: TextStyle(fontSize: 14, height: 1.5, color: TD.ink(d)),
                      ),
                    ),
                  ),
              ],
            ),
      actions: [
        Expanded(
          child: TButton(
            'Later',
            secondary: true,
            height: 52,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TButton(
            'Update now',
            height: 52,
            onPressed: () {
              Navigator.of(context).pop();
              navigatorKey.currentState?.push(
                MaterialPageRoute(builder: (_) => UpdateScreen(info: info)),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Full-screen block shown when this build is below `min_build`.
/// Back is disabled; the only ways out are updating or the rule being lowered.
class ForceUpdateScreen extends StatefulWidget {
  final AppUpdateInfo info;
  const ForceUpdateScreen({super.key, required this.info});

  @override
  State<ForceUpdateScreen> createState() => _ForceUpdateScreenState();
}

class _ForceUpdateScreenState extends State<ForceUpdateScreen> {
  late AppUpdateInfo _info = widget.info;
  bool _checking = false;

  Future<void> _checkAgain() async {
    setState(() => _checking = true);
    final info = await AppUpdateGate.check();
    if (!mounted) return;
    if (info.requirement == UpdateRequirement.required) {
      setState(() {
        _info = info;
        _checking = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This version still needs an update.')),
      );
      return;
    }
    AppUpdateGate._blocking = false;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasLink = _info.updateUrl?.trim().isNotEmpty == true;
    final message = _info.message?.trim().isNotEmpty == true
        ? _info.message!
        : 'This version of Trideta is no longer supported. '
              'Please update to continue.';

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.system_update_rounded,
                      size: 72,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Update required',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      message,
                      style: theme.textTheme.bodyLarge,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Your version: ${_info.currentVersion}'
                      '${_info.latestVersion != null ? '\nLatest version: ${_info.latestVersion}' : ''}',
                      style: theme.textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 32),
                    if (hasLink)
                      UpdatePanel(
                        url: _info.updateUrl,
                        build: _info.latestBuild,
                        openInBrowser: () =>
                            AppUpdateGate.openStore(_info.updateUrl),
                      )
                    else
                      Text(
                        'Please contact your school or Trideta support '
                        'for the new version.',
                        style: theme.textTheme.bodyMedium,
                        textAlign: TextAlign.center,
                      ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _checking ? null : _checkAgain,
                      child: Text(_checking ? 'Checking…' : 'Check again'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Skippable update (build below `latest_build` but not below `min_build`):
/// the same in-app download and install, with a close button.
class UpdateScreen extends StatelessWidget {
  final AppUpdateInfo info;
  const UpdateScreen({super.key, required this.info});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Update Trideta')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.system_update_rounded, size: 64, color: TD.ink(d)),
                  const SizedBox(height: 18),
                  Text(
                    'A new version of Trideta'
                    '${info.latestVersion != null ? ' (${info.latestVersion})' : ''} is ready.',
                    textAlign: TextAlign.center,
                    style: TD.h(d, size: 20),
                  ),
                  if (info.message?.trim().isNotEmpty == true) ...[
                    const SizedBox(height: 8),
                    Text(info.message!, textAlign: TextAlign.center, style: TD.u(d)),
                  ],
                  const SizedBox(height: 26),
                  UpdatePanel(
                    url: info.updateUrl,
                    build: info.latestBuild,
                    openInBrowser: () => AppUpdateGate.openStore(info.updateUrl),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
