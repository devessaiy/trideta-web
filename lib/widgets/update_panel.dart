import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/services/apk_downloader.dart';
import 'package:trideta_v2/services/in_app_updater.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

enum UpdateStep { starting, idle, downloading, permission, ready, installing, error, browserOnly }

/// The update screen's decisions, kept apart from the drawing so they can be
/// tested.
class UpdateDecisions {
  UpdateDecisions._();

  /// What to show when the update screen opens. `downloading` means "carry on
  /// the half download now"; `ready` comes with the finished file.
  static Future<({UpdateStep step, File? apk})> firstStep(String? rawUrl, int? build) async {
    final url = rawUrl?.trim();
    if (url == null || url.isEmpty || build == null || !url.startsWith('https://') || !await InAppUpdater.supported()) {
      return (step: UpdateStep.browserOnly, apk: null);
    }
    final d = await InAppUpdater.downloader();
    final done = await d.completed(build);
    if (done != null) return (step: UpdateStep.ready, apk: done);
    if (await d.bytesSoFar(build) > 0) return (step: UpdateStep.downloading, apk: null);
    return (step: UpdateStep.idle, apk: null);
  }

  /// What happens when Install update is tapped.
  static Future<UpdateStep> installStep(File? apk) async {
    if (apk == null || !await apk.exists()) return UpdateStep.idle;
    switch (await InAppUpdater.install(apk)) {
      case InstallStart.started:
        return UpdateStep.installing;
      case InstallStart.needsPermission:
        return UpdateStep.permission;
      case InstallStart.failed:
        return UpdateStep.error;
    }
  }
}

/// Download-and-install inside the app, in plain steps for people who are
/// not used to phones:
///   Update now -> (progress bar) -> Install update -> Android's own screen.
///
/// Everything is saved on the phone, so if the app is closed half way the
/// next opening continues: a half download resumes, a finished download goes
/// straight to "Install update". If in-app install is not possible, the old
/// "download in the browser" button is offered instead, so nobody is stuck.
class UpdatePanel extends StatefulWidget {
  final String? url;
  final int? build;
  final Future<void> Function() openInBrowser;
  const UpdatePanel({super.key, required this.url, required this.build, required this.openInBrowser});

  @override
  State<UpdatePanel> createState() => _UpdatePanelState();
}

class _UpdatePanelState extends State<UpdatePanel> with WidgetsBindingObserver {
  UpdateStep _step = UpdateStep.starting;
  DownloadProgress? _progress;
  String? _error;
  File? _apk;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _prepare();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _set(UpdateStep s) {
    if (mounted) setState(() => _step = s);
  }

  Future<void> _prepare() async {
    final start = await UpdateDecisions.firstStep(widget.url, widget.build);
    _apk = start.apk;
    if (start.step == UpdateStep.downloading) {
      _download(); // Started before and the app was closed: carry on by itself.
    } else {
      _set(start.step);
    }
  }

  Future<void> _download() async {
    setState(() {
      _step = UpdateStep.downloading;
      _error = null;
    });
    try {
      final d = await InAppUpdater.downloader();
      // The smaller file for this phone type first; the one-for-all file if
      // that one is missing or not right (see updateUrlsFor).
      final urls = updateUrlsFor(widget.url!.trim());
      for (var i = 0; i < urls.length; i++) {
        final last = i == urls.length - 1;
        final File apk;
        try {
          apk = await d.download(urls[i], widget.build!, onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          });
        } on ApkDownloadException catch (e) {
          final s = e.status;
          if (!last && s != null && s >= 400 && s < 500) continue;
          rethrow; // a cut connection resumes the same file on Try again
        }
        final bad = await InAppUpdater.verify(apk, widget.build!);
        if (bad != null) {
          if (!last) continue;
          _fail(bad);
          return;
        }
        _apk = apk;
        await _install();
        return;
      }
    } on ApkDownloadException catch (e) {
      _fail(e.message);
    } catch (e) {
      _fail('The download stopped. Tap Try again to continue where it stopped.');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _error = message;
      _step = UpdateStep.error;
    });
  }

  Future<void> _install() async {
    final next = await UpdateDecisions.installStep(_apk);
    if (next == UpdateStep.error) {
      _fail('Android could not open the installer. Use the button below to download it in the browser instead.');
    } else {
      _set(next);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (_step == UpdateStep.permission) {
      // Back from Settings: carry on if the switch was turned on.
      InAppUpdater.canInstall().then((ok) {
        if (ok) _install();
      });
    } else if (_step == UpdateStep.installing) {
      // Back from Android's installer without updating (cancelled or closed).
      _set(UpdateStep.ready);
    }
  }

  String _mb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final children = <Widget>[];

    switch (_step) {
      case UpdateStep.starting:
        children.add(const Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator(strokeWidth: 2.6)));
      case UpdateStep.idle:
        children.addAll([
          TButton('Update now', icon: Icons.download_rounded, onPressed: _download),
          const SizedBox(height: 10),
          Text('The new version downloads inside Trideta (about 35 MB).', textAlign: TextAlign.center, style: TD.u(d, size: 13)),
        ]);
      case UpdateStep.downloading:
        final p = _progress;
        final frac = p?.fraction;
        children.addAll([
          Text('Downloading the update…', style: TD.t(d)),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(value: frac, minHeight: 12, backgroundColor: TD.card(d), color: TD.ink(d)),
          ),
          const SizedBox(height: 10),
          Text(
            p == null
                ? 'Starting…'
                : frac == null
                ? '${_mb(p.received)} MB'
                : '${(frac * 100).floor()}%  ·  ${_mb(p.received)} of ${_mb(p.total!)} MB',
            style: TD.u(d, size: 13.5),
          ),
          const SizedBox(height: 6),
          Text('You can leave the app. It continues from here next time.', textAlign: TextAlign.center, style: TD.u(d, size: 12.5)),
        ]);
      case UpdateStep.permission:
        children.addAll([
          TNotice(
            'Android needs your permission once, so Trideta can install its own updates.\n\n'
            '1. Tap Open settings.\n'
            '2. Turn on "Allow from this source".\n'
            '3. Press Back to come back here.',
            title: 'One more step (only the first time)',
            tone: TTone.info,
            icon: Icons.security_rounded,
          ),
          const SizedBox(height: 8),
          TButton('Open settings', icon: Icons.settings_rounded, onPressed: InAppUpdater.openInstallSettings),
          const SizedBox(height: 8),
          TButton('I have done it', secondary: true, onPressed: _install),
        ]);
      case UpdateStep.ready:
        children.addAll([
          TButton('Install update', icon: Icons.system_update_rounded, onPressed: _install),
          const SizedBox(height: 10),
          Text('The update is downloaded. When Android asks, tap Update or Install.', textAlign: TextAlign.center, style: TD.u(d, size: 13)),
        ]);
      case UpdateStep.installing:
        children.addAll([
          Text('Follow Android\'s screen and tap Update or Install.', textAlign: TextAlign.center, style: TD.t(d)),
          const SizedBox(height: 12),
          TButton('Install update', icon: Icons.system_update_rounded, secondary: true, onPressed: _install),
        ]);
      case UpdateStep.error:
        children.addAll([
          TNotice(_error ?? 'Something went wrong.', tone: TTone.warning, icon: Icons.wifi_off_rounded),
          const SizedBox(height: 8),
          TButton('Try again', icon: Icons.refresh_rounded, onPressed: _download),
          const SizedBox(height: 4),
          TextButton(onPressed: widget.openInBrowser, child: const Text('Download in the browser instead')),
        ]);
      case UpdateStep.browserOnly:
        children.add(TButton('Update now', icon: Icons.download_rounded, onPressed: widget.openInBrowser));
    }

    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }
}
