import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/screens/admin/public_profile_screen.dart';
import 'package:trideta_v2/services/trideta_notices.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/auto_slide_carousel.dart';
import 'package:trideta_v2/widgets/trideta_notice_card.dart';

/// School admins only: the ads strip on the admin home. Slide 1 promotes the
/// school's website (public page and website posts); slide 2 is the latest
/// Trideta notice. Same size, swipe and auto-slide as the setup guide strip.
class AdminPromoCarousel extends StatefulWidget {
  const AdminPromoCarousel({super.key});

  @override
  State<AdminPromoCarousel> createState() => _AdminPromoCarouselState();
}

class _AdminPromoCarouselState extends State<AdminPromoCarousel> {
  final _db = Supabase.instance.client;
  bool? _websiteLive;
  int _websitePosts = 0;
  NoticeFeed _feed = NoticeFeed.empty;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    TridetaNotices.load().then((f) {
      if (mounted) setState(() => _feed = f);
    });
    try {
      final uid = _db.auth.currentUser?.id;
      if (uid == null) return;
      final p = await _db.from('profiles').select('school_id').eq('id', uid).maybeSingle();
      final id = p?['school_id']?.toString();
      if (id == null) return;
      final dir = await _db.from('school_directory').select('listed').eq('school_id', id).maybeSingle();
      final posts = await _db
          .from('posts')
          .select('id')
          .eq('school_id', id)
          .eq('visibility', 'public')
          .isFilter('deleted_at', null)
          .count(CountOption.exact);
      if (mounted) {
        setState(() {
          _websiteLive = dir?['listed'] == true;
          _websitePosts = posts.count;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _websiteLive ??= false);
    }
  }

  Future<void> _openWebsite() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const PublicProfileScreen()));
    _load();
  }

  void _openNotice(TridetaNotice n) {
    final unread = !_feed.dismissed.contains(n.id);
    showTridetaNotice(
      context,
      n,
      onDismiss: unread
          ? () {
              setState(() => _feed = NoticeFeed(_feed.notices, {..._feed.dismissed, n.id}));
              TridetaNotices.dismiss(n.id);
            }
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final n = _feed.headline;
    return AdminPromoSlides(
      websiteLive: _websiteLive ?? false,
      websitePosts: _websitePosts,
      notice: n,
      noticeUnread: n != null && !_feed.dismissed.contains(n.id),
      onOpenWebsite: _openWebsite,
      onOpenNotice: n == null ? null : () => _openNotice(n),
    );
  }
}

/// The slides themselves, without any loading (used by tests too).
class AdminPromoSlides extends StatelessWidget {
  final bool websiteLive;
  final int websitePosts;
  final TridetaNotice? notice;
  final bool noticeUnread;
  final VoidCallback? onOpenWebsite;
  final VoidCallback? onOpenNotice;
  final bool autoSlide;

  const AdminPromoSlides({
    super.key,
    required this.websiteLive,
    this.websitePosts = 0,
    this.notice,
    this.noticeUnread = false,
    this.onOpenWebsite,
    this.onOpenNotice,
    this.autoSlide = true,
  });

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final slides = <Widget>[
      _PromoSlide(
        key: const ValueKey('promo-website'),
        colors: [TD.mint(d), TD.blue(d)],
        label: websiteLive ? 'YOUR SCHOOL WEBSITE · LIVE' : 'YOUR SCHOOL WEBSITE',
        title: websiteLive ? 'Share news on your website' : 'Your school website is ready',
        caption: websiteLive
            ? (websitePosts == 0
                ? 'Post photos and news parents and visitors can see.'
                : '$websitePosts website post${websitePosts == 1 ? '' : 's'} so far. Keep it fresh.')
            : 'Switch on your landing page and win new parents.',
        cta: websiteLive ? 'Post now' : 'Set it up',
        art: const _WebsiteArt(),
        onTap: onOpenWebsite,
      ),
      if (notice != null)
        _PromoSlide(
          key: const ValueKey('promo-notice'),
          colors: notice!.major ? [TD.red(d), TD.yellow(d)] : [TD.blue(d), TD.purple(d)],
          label: notice!.major ? 'FROM TRIDETA · IMPORTANT' : 'FROM TRIDETA',
          title: notice!.title,
          caption: notice!.body,
          cta: 'Read',
          badge: noticeUnread ? 'NEW' : null,
          art: _NoticeArt(major: notice!.major),
          onTap: onOpenNotice,
        ),
    ];
    return AutoSlideCarousel(height: 140, autoSlide: autoSlide, children: slides);
  }
}

class _PromoSlide extends StatelessWidget {
  final List<Color> colors;
  final String label;
  final String title;
  final String caption;
  final String cta;
  final String? badge;
  final Widget art;
  final VoidCallback? onTap;

  const _PromoSlide({
    super.key,
    required this.colors,
    required this.label,
    required this.title,
    required this.caption,
    required this.cta,
    required this.art,
    this.badge,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(TD.rCard),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(TD.rCard),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              // Soft glow circles for depth.
              Positioned(right: -30, top: -40, child: _Glow(size: 130, color: TD.surface(d).withValues(alpha: d ? 0.06 : 0.55))),
              Positioned(right: 70, bottom: -50, child: _Glow(size: 90, color: TD.surface(d).withValues(alpha: d ? 0.04 : 0.35))),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TD.label(d).copyWith(color: TD.ink(d), fontSize: 10.5),
                                ),
                              ),
                              if (badge != null) ...[
                                const SizedBox(width: 6),
                                _Badge(badge!),
                              ],
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(title, style: TD.h(d, size: 16), maxLines: 1, overflow: TextOverflow.ellipsis),
                          const SizedBox(height: 2),
                          Text(caption, style: TD.u(d, size: 12.5, color: TD.ink(d).withValues(alpha: 0.72)), maxLines: 2, overflow: TextOverflow.ellipsis),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                            decoration: BoxDecoration(color: TD.ink(d), borderRadius: BorderRadius.circular(TD.rPill)),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(child: Text(cta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: TD.onInk(d), fontSize: 12, fontWeight: FontWeight.w600))),
                                const SizedBox(width: 4),
                                Icon(Icons.arrow_forward_rounded, size: 14, color: TD.onInk(d)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(width: 92, height: 92, child: art),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  final double size;
  final Color color;
  const _Glow({required this.size, required this.color});
  @override
  Widget build(BuildContext context) =>
      Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, color: color));
}

class _Badge extends StatelessWidget {
  final String text;
  const _Badge(this.text);
  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(color: TD.danger(d), borderRadius: BorderRadius.circular(8)),
      child: Text(text, style: TextStyle(color: TD.onInk(d), fontSize: 9.5, fontWeight: FontWeight.w800, letterSpacing: 0.6)),
    );
  }
}

/// Gentle looping motion (0..1..0); still when the phone asks for less motion.
mixin _Floating<W extends StatefulWidget> on State<W>, SingleTickerProviderStateMixin<W> {
  late final AnimationController motion = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
      motion.stop();
      motion.value = 0.5;
    } else if (!motion.isAnimating) {
      motion.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    motion.dispose();
    super.dispose();
  }
}

/// A little browser window with the school's page in it, floating.
class _WebsiteArt extends StatefulWidget {
  const _WebsiteArt();
  @override
  State<_WebsiteArt> createState() => _WebsiteArtState();
}

class _WebsiteArtState extends State<_WebsiteArt> with SingleTickerProviderStateMixin, _Floating {
  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final ink = TD.ink(d);
    final surface = TD.surface(d);
    Widget bar(double w, double o) => Container(
          width: w,
          height: 5,
          margin: const EdgeInsets.only(top: 4),
          decoration: BoxDecoration(color: ink.withValues(alpha: o), borderRadius: BorderRadius.circular(3)),
        );
    return AnimatedBuilder(
      animation: motion,
      builder: (context, _) {
        final t = Curves.easeInOut.transform(motion.value);
        return Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Transform.translate(
              offset: Offset(0, -4 + 8 * t),
              child: Transform.rotate(
                angle: -0.06 + 0.04 * t,
                child: Container(
                  width: 78,
                  height: 64,
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: d ? 0.4 : 0.08), blurRadius: 14, offset: const Offset(0, 6))],
                  ),
                  padding: const EdgeInsets.fromLTRB(8, 7, 8, 7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        for (final c in [TD.danger(d), TD.warning(d), TD.success(d)])
                          Container(width: 5, height: 5, margin: const EdgeInsets.only(right: 3), decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
                      ]),
                      const SizedBox(height: 5),
                      Container(
                        height: 16,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          gradient: LinearGradient(colors: [TD.mint(d), TD.purple(d)]),
                        ),
                        alignment: Alignment.center,
                        child: Icon(Icons.school_rounded, size: 11, color: ink),
                      ),
                      bar(46, 0.55),
                      bar(30, 0.25),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              right: 0,
              top: 6 + 6 * (1 - t),
              child: Transform.scale(
                scale: 0.85 + 0.25 * t,
                child: Icon(Icons.auto_awesome_rounded, size: 16, color: TD.warning(d)),
              ),
            ),
            Positioned(
              left: 2,
              bottom: 4 + 4 * t,
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(color: TD.ink(d), shape: BoxShape.circle),
                child: Icon(Icons.public_rounded, size: 15, color: TD.onInk(d)),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A megaphone with pulsing rings.
class _NoticeArt extends StatefulWidget {
  final bool major;
  const _NoticeArt({required this.major});
  @override
  State<_NoticeArt> createState() => _NoticeArtState();
}

class _NoticeArtState extends State<_NoticeArt> with SingleTickerProviderStateMixin, _Floating {
  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final accent = widget.major ? TD.danger(d) : TD.info(d);
    return AnimatedBuilder(
      animation: motion,
      builder: (context, _) {
        final t = motion.value;
        return Stack(
          alignment: Alignment.center,
          children: [
            for (final k in [0.0, 0.5])
              Builder(builder: (_) {
                final p = (t + k) % 1.0;
                return Container(
                  width: 44 + 44 * p,
                  height: 44 + 44 * p,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: accent.withValues(alpha: 0.35 * (1 - p)), width: 2),
                  ),
                );
              }),
            Transform.rotate(
              angle: math.sin(t * math.pi * 2) * 0.08,
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: TD.surface(d),
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.25), blurRadius: 16, offset: const Offset(0, 6))],
                ),
                child: Icon(Icons.campaign_rounded, color: accent, size: 28),
              ),
            ),
          ],
        );
      },
    );
  }
}
