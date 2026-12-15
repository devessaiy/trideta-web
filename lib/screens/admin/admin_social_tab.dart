import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/screens/admin/alumni_admin_screen.dart';
import 'package:trideta_v2/screens/admin/public_profile_screen.dart';
import 'package:trideta_v2/screens/social/school_feed_screen.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/social/post_widgets.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// The admin's "Social" tab (Alerts screen): the school's feed with likes,
/// new posts, and alumni requests and posts to review. Shows a short note
/// while Trideta has not switched Social Space on for the school.
class AdminSocialTab extends StatefulWidget {
  const AdminSocialTab({super.key});

  @override
  State<AdminSocialTab> createState() => _AdminSocialTabState();
}

class _AdminSocialTabState extends State<AdminSocialTab> {
  static const _page = 20;
  final _db = Supabase.instance.client;

  String? _schoolId;
  String _schoolName = 'School';
  String? _schoolLogo;
  bool _active = false;
  bool _starting = true;

  final List<Map<String, dynamic>> _posts = [];
  Set<String> _liked = {};
  bool _loading = false;
  bool _more = true;
  bool _failed = false;
  int _generation = 0;
  Key _alumniKey = UniqueKey();

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start({bool refresh = false}) async {
    try {
      final uid = _db.auth.currentUser?.id;
      if (uid == null) return;
      final profile = await _db.from('profiles').select('school_id, schools(name, logo_url)').eq('id', uid).maybeSingle();
      final id = profile?['school_id']?.toString();
      final on = await SocialAccess.schools(refresh: refresh);
      if (!mounted) return;
      setState(() {
        _schoolId = id;
        _schoolName = (profile?['schools'] as Map?)?['name']?.toString() ?? 'School';
        _schoolLogo = (profile?['schools'] as Map?)?['logo_url']?.toString();
        _active = id != null && on.contains(id);
        _alumniKey = UniqueKey();
      });
      if (_active) await _fetch(reset: true);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _fetch({bool reset = false}) async {
    final id = _schoolId;
    if (id == null) return;
    final gen = reset ? ++_generation : _generation;
    if (reset) {
      _posts.clear();
      _liked = {};
      _more = true;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final from = _posts.length;
      final rows = List<Map<String, dynamic>>.from(
        await _db
            .from('posts')
            .select('id, school_id, title, body, media, media_thumbs, visibility, for_students, like_count, author_type, author_name, created_at')
            .eq('school_id', id)
            .eq('status', 'approved')
            .isFilter('deleted_at', null)
            .order('created_at', ascending: false)
            .range(from, from + _page - 1),
      );
      final liked = await likedPostIds([for (final r in rows) r['id'].toString()]);
      if (!mounted || gen != _generation) return;
      setState(() {
        _posts.addAll(rows);
        _liked = {..._liked, ...liked};
        _more = rows.length == _page;
        _loading = false;
      });
    } catch (_) {
      if (mounted && gen == _generation) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  Future<void> _edit([Map<String, dynamic>? post]) async {
    final id = _schoolId;
    if (id == null) return;
    if (await openSchoolPostEditor(context, schoolId: id, post: post)) _fetch(reset: true);
  }

  Future<void> _remove(Map<String, dynamic> post) async {
    final ok = await showTConfirm(
      context,
      icon: Icons.delete_outline_rounded,
      title: 'Remove this post?',
      message: 'It will no longer be shown to anyone.',
      confirmLabel: 'Remove',
      danger: true,
    );
    if (!ok) return;
    try {
      await _db.from('posts').update({'deleted_at': DateTime.now().toUtc().toIso8601String()}).eq('id', post['id']);
      if (mounted) setState(() => _posts.removeWhere((p) => p['id'] == post['id']));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not remove the post. Please try again.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    if (_starting) return Center(child: CircularProgressIndicator(color: TD.ink(d)));

    if (!_active) {
      return RefreshIndicator(
        color: TD.ink(d),
        onRefresh: () => _start(refresh: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
          children: [
            THero(
              color: TD.purple(d),
              label: 'Social Space',
              value: 'Not switched on yet',
              caption: 'Share pictures, events and school highlights with parents, students and alumni. '
                  'Trideta switches Social Space on for your school.',
              trailing: const TChip(icon: Icons.dynamic_feed_rounded, size: 48),
            ),
            const SizedBox(height: 12),
            TGroup(
              children: [
                TRow(
                  icon: Icons.public_rounded,
                  title: 'Website posts',
                  subtitle: 'Post news to your school website (public page)',
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PublicProfileScreen())),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: TD.ink(d),
      onRefresh: () => _start(refresh: true),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
        itemCount: _posts.length + 2,
        itemBuilder: (context, i) {
          if (i == 0) {
            return TMaxWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TButton('New post', icon: Icons.add_photo_alternate_outlined, onPressed: () => _edit()),
                  const SizedBox(height: 12),
                  AdminAlumniRow(key: _alumniKey),
                  const TLabel('Your school feed'),
                  if (_posts.isEmpty && !_loading)
                    TEmpty(
                      icon: _failed ? Icons.wifi_off_rounded : Icons.dynamic_feed_rounded,
                      title: _failed ? 'Could not load the feed' : 'No posts yet',
                      message: _failed ? 'Pull down to try again.' : 'Tap "New post" to share your first update.',
                    ),
                ],
              ),
            );
          }
          if (i == _posts.length + 1) {
            if (!_more || _posts.isEmpty) return const SizedBox(height: 24);
            if (!_loading && !_failed) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && !_loading) _fetch();
              });
            }
            return Padding(
              padding: const EdgeInsets.all(12),
              child: Center(child: _failed ? TPill('Try again', onTap: _fetch) : CircularProgressIndicator(color: TD.ink(d))),
            );
          }
          final p = _posts[i - 1];
          final ours = p['author_type'] != 'alumni';
          return TMaxWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SocialPostCard(
                  key: ValueKey(p['id']),
                  post: p,
                  schoolName: _schoolName,
                  schoolLogo: _schoolLogo,
                  public: false,
                  liked: _liked.contains(p['id'].toString()),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      TTag(p['visibility'] == 'public' ? 'On website' : 'App only', icon: p['visibility'] == 'public' ? Icons.public_rounded : Icons.phone_android_rounded),
                      if (p['for_students'] == true) const TTag('Students', tone: TTone.info, icon: Icons.school_outlined),
                      if (ours) TPill('Edit', small: true, leading: const Icon(Icons.edit_outlined, size: 14), onTap: () => _edit(p)),
                      TPill('Remove', small: true, leading: const Icon(Icons.delete_outline_rounded, size: 14), onTap: () => _remove(p)),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
