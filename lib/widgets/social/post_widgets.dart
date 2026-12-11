import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// Social Space building blocks: the photo collage, the full-screen photo
/// viewer, the like button and the post card. Used by the guest news feed,
/// the school feed (parents, students, staff) and the admin's post list.

/// Where a post's photos are fetched from. Members of the school use the
/// private route; everyone else (guests, other schools) the public one.
ImageProvider? postImage(String? key, {required bool public}) =>
    public ? PhotoStore.publicImage(key) : PhotoStore.provider(key);

/// The preview to show in the collage for photo [i] (falls back to the full
/// photo for posts made before previews existed).
String _thumbAt(List<String> media, List<String> thumbs, int i) =>
    i < thumbs.length && thumbs[i].isNotEmpty ? thumbs[i] : media[i];

/// A post photo that tries again when it could not load (for example the
/// phone was offline): once by itself after a few seconds, then on a tap.
/// Photos that loaded are kept on the phone, so this only costs data once.
class PostPhoto extends StatefulWidget {
  final ImageProvider image;
  final BoxFit fit;
  const PostPhoto({super.key, required this.image, this.fit = BoxFit.cover});

  @override
  State<PostPhoto> createState() => _PostPhotoState();
}

class _PostPhotoState extends State<PostPhoto> {
  int _attempt = 0;
  bool _autoRetried = false;

  void _retry() {
    if (!mounted) return;
    PaintingBinding.instance.imageCache.evict(widget.image);
    setState(() => _attempt++);
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final empty = Container(color: TD.chip(d));
    return Image(
      key: ValueKey(_attempt),
      image: widget.image,
      fit: widget.fit,
      gaplessPlayback: true,
      loadingBuilder: (_, child, p) => p == null ? child : empty,
      errorBuilder: (_, _, _) {
        if (!_autoRetried) {
          _autoRetried = true;
          Future.delayed(const Duration(seconds: 3), _retry);
        }
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _retry,
          child: Container(
            color: TD.chip(d),
            alignment: Alignment.center,
            child: Icon(Icons.refresh_rounded, color: TD.muted(d), size: 26),
          ),
        );
      },
    );
  }
}

class PostCollage extends StatelessWidget {
  final List<String> media;
  final List<String> thumbs;
  final bool public;
  const PostCollage({super.key, required this.media, this.thumbs = const [], required this.public});

  void _open(BuildContext context, int i) => Navigator.push(
        context,
        PageRouteBuilder(
          opaque: false,
          barrierColor: Colors.black,
          pageBuilder: (_, _, _) => PhotoViewerScreen(media: media, initialIndex: i, public: public),
          transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
        ),
      );

  Widget _tile(BuildContext context, int i, {Widget? overlay}) {
    final d = TD.dark(context);
    final img = postImage(_thumbAt(media, thumbs, i), public: public);
    final empty = Container(color: TD.chip(d));
    return GestureDetector(
      onTap: () => _open(context, i),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (img == null) empty else PostPhoto(image: img),
          ?overlay,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final n = media.length;
    if (n == 0) return const SizedBox.shrink();
    const gap = 4.0;
    Widget grid;
    if (n == 1) {
      grid = AspectRatio(aspectRatio: 4 / 3, child: _tile(context, 0));
    } else if (n == 2) {
      grid = AspectRatio(
        aspectRatio: 2 / 1.1,
        child: Row(children: [
          Expanded(child: _tile(context, 0)),
          const SizedBox(width: gap),
          Expanded(child: _tile(context, 1)),
        ]),
      );
    } else if (n == 3) {
      grid = AspectRatio(
        aspectRatio: 4 / 3,
        child: Row(children: [
          Expanded(flex: 2, child: _tile(context, 0)),
          const SizedBox(width: gap),
          Expanded(
            child: Column(children: [
              Expanded(child: _tile(context, 1)),
              const SizedBox(height: gap),
              Expanded(child: _tile(context, 2)),
            ]),
          ),
        ]),
      );
    } else {
      final more = n - 4;
      grid = AspectRatio(
        aspectRatio: 1,
        child: Column(children: [
          Expanded(
            child: Row(children: [
              Expanded(child: _tile(context, 0)),
              const SizedBox(width: gap),
              Expanded(child: _tile(context, 1)),
            ]),
          ),
          const SizedBox(height: gap),
          Expanded(
            child: Row(children: [
              Expanded(child: _tile(context, 2)),
              const SizedBox(width: gap),
              Expanded(
                child: _tile(
                  context,
                  3,
                  overlay: more > 0
                      ? Container(
                          color: Colors.black45,
                          alignment: Alignment.center,
                          child: Text('+$more',
                              style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w700)),
                        )
                      : null,
                ),
              ),
            ]),
          ),
        ]),
      );
    }
    return ClipRRect(borderRadius: BorderRadius.circular(20), child: grid);
  }
}

/// Full-screen photos: swipe between them, pinch to zoom.
class PhotoViewerScreen extends StatefulWidget {
  final List<String> media;
  final int initialIndex;
  final bool public;
  const PhotoViewerScreen({super.key, required this.media, this.initialIndex = 0, required this.public});

  @override
  State<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends State<PhotoViewerScreen> {
  late final _pages = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          PageView.builder(
            controller: _pages,
            itemCount: widget.media.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (_, i) {
              final img = postImage(widget.media[i], public: widget.public);
              return InteractiveViewer(
                minScale: 1,
                maxScale: 4,
                child: Center(
                  child: img == null
                      ? const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48)
                      : Image(
                          image: img,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) =>
                              const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48),
                          loadingBuilder: (_, child, p) => p == null
                              ? child
                              : const SizedBox(
                                  width: 36, height: 36, child: CircularProgressIndicator(color: Colors.white70)),
                        ),
                ),
              );
            },
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  TRoundButton(
                    icon: Icons.close_rounded,
                    background: Colors.white24,
                    color: Colors.white,
                    tooltip: 'Close',
                    onTap: () => Navigator.pop(context),
                  ),
                  const Spacer(),
                  if (widget.media.length > 1)
                    Text('${_index + 1} / ${widget.media.length}',
                        style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Heart + count. Updates at once and quietly undoes itself if the server
/// says no. [studentId]: the child profile liking on a parent's phone.
class LikeButton extends StatefulWidget {
  final String postId;
  final int count;
  final bool liked;
  final String? studentId;
  final VoidCallback? onSignInNeeded;
  final ValueChanged<({bool liked, int count})>? onChanged;
  const LikeButton({
    super.key,
    required this.postId,
    required this.count,
    required this.liked,
    this.studentId,
    this.onSignInNeeded,
    this.onChanged,
  });

  @override
  State<LikeButton> createState() => _LikeButtonState();
}

class _LikeButtonState extends State<LikeButton> {
  late bool _liked = widget.liked;
  late int _count = widget.count;
  bool _busy = false;

  @override
  void didUpdateWidget(covariant LikeButton old) {
    super.didUpdateWidget(old);
    if (!_busy && (old.liked != widget.liked || old.count != widget.count)) {
      _liked = widget.liked;
      _count = widget.count;
    }
  }

  Future<void> _toggle() async {
    final db = Supabase.instance.client;
    if (db.auth.currentSession == null) {
      widget.onSignInNeeded?.call();
      return;
    }
    if (_busy) return;
    final before = (liked: _liked, count: _count);
    setState(() {
      _busy = true;
      _liked = !_liked;
      _count = (_count + (_liked ? 1 : -1)).clamp(0, 1 << 30);
    });
    try {
      final res = await db.rpc('toggle_post_like', params: {
        'p_post_id': widget.postId,
        'p_student_id': widget.studentId,
      });
      final m = Map<String, dynamic>.from(res as Map);
      if (!mounted) return;
      setState(() {
        _liked = m['liked'] == true;
        _count = (m['like_count'] as num?)?.toInt() ?? _count;
      });
      widget.onChanged?.call((liked: _liked, count: _count));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _liked = before.liked;
        _count = before.count;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save your like. Please check your connection.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final color = _liked ? const Color(0xFFE5484D) : TD.ink(d);
    return Semantics(
      button: true,
      label: _liked ? 'Unlike' : 'Like',
      child: InkWell(
        borderRadius: BorderRadius.circular(40),
        onTap: _toggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                child: Icon(
                  _liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                  key: ValueKey(_liked),
                  size: 22,
                  color: color,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                _count == 0 ? 'Like' : '$_count',
                style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 14),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One post: who and when, title, text (long text folds), collage, like.
class SocialPostCard extends StatefulWidget {
  final Map<String, dynamic> post;
  final String schoolName;
  final String? schoolLogo;
  final bool public;
  final bool liked;
  final String? studentId;
  final VoidCallback? onSchoolTap;
  final VoidCallback? onSignInNeeded;

  /// Called after a like is saved (lets a feed keep its saved copy right).
  final ValueChanged<({bool liked, int count})>? onLikeChanged;
  const SocialPostCard({
    super.key,
    required this.post,
    required this.schoolName,
    this.schoolLogo,
    required this.public,
    this.liked = false,
    this.studentId,
    this.onSchoolTap,
    this.onSignInNeeded,
    this.onLikeChanged,
  });

  @override
  State<SocialPostCard> createState() => _SocialPostCardState();
}

class _SocialPostCardState extends State<SocialPostCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final p = widget.post;
    final media = List<String>.from(p['media'] ?? const []);
    final thumbs = List<String>.from(p['media_thumbs'] ?? const []);
    final body = (p['body'] ?? '').toString();
    final long = body.length > 320 || '\n'.allMatches(body).length > 6;
    final logo = postImage(widget.schoolLogo, public: widget.public);
    final alumni = p['author_type'] == 'alumni';
    final who = alumni ? (p['author_name'] ?? 'A graduate').toString() : widget.schoolName;
    final initial = who.isEmpty ? '?' : who[0].toUpperCase();

    return TCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: widget.onSchoolTap,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: TD.chip(d),
                    foregroundImage: alumni ? null : logo,
                    child: Text(initial, style: TD.t(d).copyWith(fontSize: 14)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(who, maxLines: 1, overflow: TextOverflow.ellipsis, style: TD.t(d).copyWith(fontSize: 14.5)),
                        Text(
                          alumni
                              ? 'Alumni of ${widget.schoolName} · ${postDate(p['created_at'])}'
                              : postDate(p['created_at']),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TD.u(d, size: 12),
                        ),
                      ],
                    ),
                  ),
                  if (p['visibility'] == 'members') Icon(Icons.lock_outline_rounded, size: 16, color: TD.muted(d)),
                ],
              ),
            ),
          ),
          if ((p['title'] ?? '').toString().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(p['title'], style: TD.h(d, size: 17)),
            ),
          Text(
            body,
            maxLines: long && !_open ? 6 : null,
            overflow: long && !_open ? TextOverflow.ellipsis : null,
            style: TextStyle(color: TD.ink(d), height: 1.45),
          ),
          if (long)
            GestureDetector(
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(_open ? 'Show less' : 'Read more',
                    style: TextStyle(color: TD.ink(d), fontWeight: FontWeight.w700, fontSize: 13.5)),
              ),
            ),
          if (media.isNotEmpty) ...[
            const SizedBox(height: 10),
            PostCollage(media: media, thumbs: thumbs, public: widget.public),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              LikeButton(
                postId: p['id'].toString(),
                count: (p['like_count'] as num?)?.toInt() ?? 0,
                liked: widget.liked,
                studentId: widget.studentId,
                onSignInNeeded: widget.onSignInNeeded,
                onChanged: (v) {
                  p['like_count'] = v.count;
                  widget.onLikeChanged?.call(v);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String postDate(dynamic v) {
  final t = DateTime.tryParse(v?.toString() ?? '')?.toLocal();
  if (t == null) return '';
  final now = DateTime.now();
  final diff = now.difference(t);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inHours < 1) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24 && now.day == t.day) return '${diff.inHours} h ago';
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return t.year == now.year ? '${t.day} ${m[t.month - 1]}' : '${t.day} ${m[t.month - 1]} ${t.year}';
}

/// Which of [postIds] the signed-in person (or child profile) has liked.
Future<Set<String>> likedPostIds(List<String> postIds, {String? studentId}) async {
  final db = Supabase.instance.client;
  if (postIds.isEmpty || db.auth.currentSession == null) return {};
  try {
    var q = db.from('post_likes').select('post_id').inFilter('post_id', postIds);
    q = studentId == null ? q.isFilter('student_id', null) : q.eq('student_id', studentId);
    final rows = await q;
    return {for (final r in rows) r['post_id'].toString()};
  } catch (_) {
    return {};
  }
}
