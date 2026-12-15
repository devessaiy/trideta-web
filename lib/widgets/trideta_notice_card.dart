import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:trideta_v2/services/trideta_notices.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// Colours for a notice: major = soft red, minor = soft blue.
(Color bg, Color fg, IconData icon, String tag) noticeLook(TridetaNotice n, bool d) => n.major
    ? (TD.red(d), TD.danger(d), Icons.campaign_rounded, 'IMPORTANT UPDATE')
    : (TD.blue(d), TD.info(d), Icons.auto_awesome_rounded, 'TRIDETA UPDATE');

/// Home-screen card for a Trideta notice. Tap opens the full notice; the
/// close button hides it for this user.
class TridetaNoticeCard extends StatelessWidget {
  final TridetaNotice notice;
  final VoidCallback? onDismiss;
  final VoidCallback? onOpen;

  const TridetaNoticeCard({super.key, required this.notice, this.onDismiss, this.onOpen});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final (bg, fg, icon, tag) = noticeLook(notice, d);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(TD.rCard),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen ?? () => showTridetaNotice(context, notice, onDismiss: onDismiss),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TChip(icon: icon, color: fg, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tag, style: TD.label(d).copyWith(color: fg, fontSize: 11)),
                      const SizedBox(height: 2),
                      Text(notice.title, style: TD.t(d), maxLines: 2, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 3),
                      Text(notice.body, style: TD.u(d, size: 13), maxLines: 2, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 6),
                      Text('Tap to read more', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: TD.ink(d))),
                    ],
                  ),
                ),
                if (onDismiss != null)
                  IconButton(
                    tooltip: 'Dismiss',
                    icon: Icon(Icons.close_rounded, color: TD.muted(d), size: 20),
                    onPressed: onDismiss,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Full notice in a bottom sheet: body, what to do, what to expect, link.
Future<void> showTridetaNotice(BuildContext context, TridetaNotice n, {VoidCallback? onDismiss}) {
  return showTSheet<void>(
    context,
    builder: (ctx) {
      final d = TD.dark(ctx);
      final (bg, fg, icon, tag) = noticeLook(n, d);
      Widget section(IconData i, String title, String text) => Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: TD.card(d), borderRadius: BorderRadius.circular(20)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(i, size: 20, color: TD.ink(d)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: TD.t(d).copyWith(fontSize: 14.5, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 3),
                        Text(text, style: TextStyle(color: TD.ink(d), height: 1.45, fontSize: 13.5)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
      return SingleChildScrollView(
        child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              TChip(icon: icon, color: fg, background: bg, size: 44),
              const SizedBox(width: 12),
              Expanded(child: Text(tag, style: TD.label(d).copyWith(color: fg))),
            ],
          ),
          const SizedBox(height: 12),
          Text(n.title, style: TD.h(d, size: 21)),
          const SizedBox(height: 8),
          Text(n.body, style: TextStyle(color: TD.ink(d), height: 1.5, fontSize: 14.5)),
          if (n.actionNeeded != null) section(Icons.task_alt_rounded, 'What you should do', n.actionNeeded!),
          if (n.whatToExpect != null) section(Icons.update_rounded, 'What to expect', n.whatToExpect!),
          const SizedBox(height: 18),
          if (n.link != null) ...[
            TButton(
              n.linkLabel ?? 'Open link',
              icon: Icons.open_in_new_rounded,
              onPressed: () => launchUrl(n.link!, mode: LaunchMode.externalApplication),
            ),
            const SizedBox(height: 10),
          ],
          TButton(
            onDismiss != null ? 'Got it, hide this' : 'Close',
            secondary: true,
            onPressed: () {
              Navigator.pop(ctx);
              onDismiss?.call();
            },
          ),
        ],
        ),
      );
    },
  );
}

/// Loads Trideta notices and shows the ones this user has not closed, on
/// the teacher, bursar and parent (and student) home screens.
class TridetaNoticeBanner extends StatefulWidget {
  /// For tests: skip the server and show this feed.
  final NoticeFeed? feed;
  final Future<void> Function(String id)? onDismissForTest;

  const TridetaNoticeBanner({super.key, this.feed, this.onDismissForTest});

  @override
  State<TridetaNoticeBanner> createState() => _TridetaNoticeBannerState();
}

class _TridetaNoticeBannerState extends State<TridetaNoticeBanner> {
  NoticeFeed _feed = NoticeFeed.empty;

  @override
  void initState() {
    super.initState();
    if (widget.feed != null) {
      _feed = widget.feed!;
    } else {
      TridetaNotices.load().then((f) {
        if (mounted) setState(() => _feed = f);
      });
    }
  }

  void _dismiss(String id) {
    setState(() => _feed = NoticeFeed(_feed.notices, {..._feed.dismissed, id}));
    (widget.onDismissForTest ?? TridetaNotices.dismiss)(id);
  }

  @override
  Widget build(BuildContext context) {
    final open = _feed.undismissed;
    if (open.isEmpty) return const SizedBox.shrink();
    // At most two at a time so the home screen stays tidy.
    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final n in open.take(2)) TridetaNoticeCard(key: ValueKey(n.id), notice: n, onDismiss: () => _dismiss(n.id)),
        ],
      ),
    );
  }
}
