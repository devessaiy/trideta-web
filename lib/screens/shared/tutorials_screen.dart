import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:trideta_v2/services/tutorials.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// Short "how to" videos, grouped by who they are for. [roles] lists the
/// groups to show, in order (an admin sees every group, a teacher only theirs).
class TutorialsScreen extends StatefulWidget {
  final List<String> roles;
  const TutorialsScreen({super.key, required this.roles});

  static const allRoles = ['admin', 'teacher', 'bursar', 'parent'];

  @override
  State<TutorialsScreen> createState() => _TutorialsScreenState();
}

class _TutorialsScreenState extends State<TutorialsScreen> {
  List<Tutorial>? _list;
  Set<String> _saved = {};

  static const _groupTitle = {'admin': 'For admins', 'teacher': 'For teachers', 'bursar': 'For bursars', 'parent': 'For parents'};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await TutorialCatalog.load();
    final saved = await TutorialCache.savedFiles();
    if (mounted) {
      setState(() {
        _list = list;
        _saved = saved;
      });
    }
  }

  Future<void> _open(Tutorial t) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => TutorialPlayerScreen(tutorial: t)));
    final saved = await TutorialCache.savedFiles();
    if (mounted) setState(() => _saved = saved);
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    if (_list == null) return const TLoading(title: 'Tutorials');
    final groups = [
      for (final r in widget.roles)
        if (_list!.any((t) => t.role == r)) r,
    ];
    return TPage(
      title: 'Tutorials',
      onRefresh: _load,
      children: [
        TMaxWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Short videos that show you how to use Trideta, step by step.', style: TD.u(d, size: 14.5)),
              if (!kIsWeb) ...[
                const SizedBox(height: 4),
                Text('A video is saved on your phone the first time you watch it, so watching it again uses no data.', style: TD.u(d, size: 13)),
              ],
              if (groups.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 40),
                  child: TEmpty(
                    icon: Icons.play_circle_outline_rounded,
                    title: 'Videos are coming soon',
                    message: 'Pull down to check again later.',
                  ),
                ),
              for (final r in groups) ...[
                TLabel(widget.roles.length > 1 ? _groupTitle[r] ?? r : 'Videos'),
                for (final (i, t) in _list!.where((t) => t.role == r).indexed)
                  TCard(
                    onTap: () => _open(t),
                    child: Row(
                      children: [
                        _PreviewTile(tutorial: t, background: TD.pastel(i, d)),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(t.title, style: TD.t(d).copyWith(fontSize: 15.5)),
                              const SizedBox(height: 3),
                              Text(t.summary, style: TD.u(d, size: 12.5)),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  TTag(t.length, icon: Icons.schedule_rounded),
                                  if (_saved.contains(t.file))
                                    const TTag('On this phone', tone: TTone.success, icon: Icons.offline_pin_rounded)
                                  else if (!kIsWeb)
                                    TTag(t.sizeLabel, icon: Icons.download_rounded),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// A still picture from the video, with a play
/// badge. Falls back to the plain play icon when there is no preview.
class _PreviewTile extends StatelessWidget {
  final Tutorial tutorial;
  final Color background;
  const _PreviewTile({required this.tutorial, required this.background});

  static const double _w = 64, _h = 104;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<TutorialPreviewSource?>(
      future: TutorialPreview.find(tutorial),
      builder: (context, snap) {
        final src = snap.data;
        if (src == null) {
          return TChip(icon: Icons.play_arrow_rounded, background: background, size: 48);
        }
        final dpr = MediaQuery.of(context).devicePixelRatio;
        final cw = (_w * dpr).round();
        final img = src.asset != null
            ? Image.asset(src.asset!, fit: BoxFit.cover, cacheWidth: cw, gaplessPlayback: true)
            : Image.file(src.file!, fit: BoxFit.cover, cacheWidth: cw, gaplessPlayback: true);
        return ClipRRect(
          borderRadius: BorderRadius.circular(TD.rChip),
          child: Container(
            width: _w,
            height: _h,
            color: background,
            child: Stack(
              fit: StackFit.expand,
              children: [
                img,
                Center(
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                    child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 20),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Plays one tutorial. On a phone it is saved first (with a progress bar),
/// then played from the phone; a saved video plays at once with no data.
class TutorialPlayerScreen extends StatefulWidget {
  final Tutorial tutorial;
  const TutorialPlayerScreen({super.key, required this.tutorial});

  @override
  State<TutorialPlayerScreen> createState() => _TutorialPlayerScreenState();
}

class _TutorialPlayerScreenState extends State<TutorialPlayerScreen> {
  VideoPlayerController? _video;
  double? _progress; // download progress, null = size unknown
  bool _downloading = false;
  String? _error;
  Completer<void>? _cancel;
  bool _showControls = true;
  Timer? _hide;

  // video_player has no Windows/Linux version: there the video opens outside.
  bool get _canPlayHere => kIsWeb || Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _cancel?.complete();
    _hide?.cancel();
    _video?.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() => _error = null);
    final t = widget.tutorial;
    if (!_canPlayHere) {
      await launchUrl(Uri.parse(t.url), mode: LaunchMode.externalApplication);
      if (mounted) Navigator.pop(context);
      return;
    }
    if (kIsWeb) return _play(VideoPlayerController.networkUrl(Uri.parse(t.url)));
    final saved = await TutorialCache.saved(t);
    if (saved != null) return _play(VideoPlayerController.file(saved));

    setState(() {
      _downloading = true;
      _progress = 0;
    });
    _cancel = Completer<void>();
    try {
      final file = await TutorialCache.download(
        t,
        cancel: _cancel,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      setState(() => _downloading = false);
      await _play(VideoPlayerController.file(file));
    } catch (e) {
      if (!mounted || TutorialCache.isCancel(e)) return;
      setState(() {
        _downloading = false;
        _error = 'The video could not be downloaded. Check your internet and try again.';
      });
    }
  }

  /// Plays straight from the internet without saving (uses data every time).
  Future<void> _stream() async {
    setState(() => _error = null);
    await _play(VideoPlayerController.networkUrl(Uri.parse(widget.tutorial.url)));
  }

  Future<void> _play(VideoPlayerController c) async {
    try {
      await c.initialize();
      c.addListener(_tick);
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() => _video = c);
      await c.play();
      _scheduleHide();
    } catch (_) {
      await c.dispose();
      if (mounted) setState(() => _error = 'The video could not be played. Try again.');
    }
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  void _scheduleHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && (_video?.value.isPlaying ?? false)) setState(() => _showControls = false);
    });
  }

  void _togglePlay() {
    final c = _video;
    if (c == null) return;
    final v = c.value;
    if (v.isPlaying) {
      c.pause();
    } else {
      if (v.position >= v.duration) c.seekTo(Duration.zero);
      c.play();
    }
    setState(() => _showControls = true);
    _scheduleHide();
  }

  String _fmt(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final t = widget.tutorial;
    final c = _video;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: c != null
                  ? GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        setState(() => _showControls = !_showControls);
                        if (_showControls) _scheduleHide();
                      },
                      child: Center(child: AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c))),
                    )
                  : Center(child: _status(t)),
            ),
            if (c != null && _showControls) ...[
              Center(
                child: Material(
                  color: Colors.black54,
                  shape: const CircleBorder(),
                  child: IconButton(
                    iconSize: 56,
                    color: Colors.white,
                    onPressed: _togglePlay,
                    icon: Icon(
                      c.value.isPlaying
                          ? Icons.pause_rounded
                          : (c.value.position >= c.value.duration ? Icons.replay_rounded : Icons.play_arrow_rounded),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 12,
                child: Row(
                  children: [
                    Text(_fmt(c.value.position), style: const TextStyle(color: Colors.white, fontSize: 12.5)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: VideoProgressIndicator(
                        c,
                        allowScrubbing: true,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        colors: const VideoProgressColors(playedColor: Colors.white, bufferedColor: Colors.white38, backgroundColor: Colors.white24),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(_fmt(c.value.duration), style: const TextStyle(color: Colors.white, fontSize: 12.5)),
                  ],
                ),
              ),
            ],
            if (c == null || _showControls)
              Positioned(
                left: 12,
                top: 8,
                child: Material(
                  color: Colors.black54,
                  shape: const CircleBorder(),
                  child: IconButton(
                    color: Colors.white,
                    tooltip: 'Back',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _status(Tutorial t) {
    const white = TextStyle(color: Colors.white, fontSize: 15, height: 1.4);
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_off_rounded, color: Colors.white70, size: 44),
            const SizedBox(height: 14),
            Text(_error!, textAlign: TextAlign.center, style: white),
            const SizedBox(height: 20),
            SizedBox(width: 220, child: TButton('Try again', icon: Icons.refresh_rounded, onPressed: _start)),
            if (!kIsWeb) TextButton(onPressed: _stream, child: const Text('Watch without saving', style: TextStyle(color: Colors.white70))),
          ],
        ),
      );
    }
    if (_downloading) {
      final p = _progress;
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(t.title, textAlign: TextAlign.center, style: white.copyWith(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text('Saving it on your phone (${t.sizeLabel}). Next time it plays at once, with no data.', textAlign: TextAlign.center, style: white.copyWith(color: Colors.white70, fontSize: 13.5)),
            const SizedBox(height: 22),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(value: p, minHeight: 8, color: Colors.white, backgroundColor: Colors.white24),
            ),
            const SizedBox(height: 10),
            Text(p == null ? 'Downloading…' : '${(p * 100).round()}%', style: white.copyWith(fontSize: 13)),
          ],
        ),
      );
    }
    return const CircularProgressIndicator(color: Colors.white);
  }
}
