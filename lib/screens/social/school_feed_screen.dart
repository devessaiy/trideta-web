import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/social/post_widgets.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// Social Space is only for schools Trideta has switched it on for, and only
/// while their subscription is paid (public.my_social_schools()). Cached for
/// the app run; refreshed on pull-to-refresh of the screens that show it.
class SocialAccess {
  SocialAccess._();
  static Future<Set<String>>? _cache;

  static Future<Set<String>> schools({bool refresh = false}) {
    if (refresh || _cache == null) {
      _cache = () async {
        try {
          final rows = await Supabase.instance.client.rpc('my_social_schools');
          return {for (final r in (rows as List)) r.toString()};
        } catch (_) {
          return <String>{};
        }
      }();
    }
    return _cache!;
  }

  static void clear() => _cache = null;
}

/// Home-screen card that opens a school's feed. Shows nothing unless Social
/// Space is on for that school.
class SchoolFeedCard extends StatelessWidget {
  final String schoolId;
  final String schoolName;
  final String? schoolLogo;

  /// Parent's children at this school (lets them switch to a child's feed).
  final List<Map<String, dynamic>> children;
  const SchoolFeedCard({
    super.key,
    required this.schoolId,
    required this.schoolName,
    this.schoolLogo,
    this.children = const [],
  });

  /// One card per school among a parent's children.
  static List<Widget> forParent(List<Map<String, dynamic>> kids) {
    final bySchool = <String, List<Map<String, dynamic>>>{};
    for (final k in kids) {
      final id = k['school_id']?.toString();
      if (id != null) bySchool.putIfAbsent(id, () => []).add(k);
    }
    return [
      for (final e in bySchool.entries)
        SchoolFeedCard(
          schoolId: e.key,
          schoolName: (e.value.first['schools'] as Map?)?['name']?.toString() ?? 'School',
          schoolLogo: (e.value.first['schools'] as Map?)?['logo_url']?.toString(),
          children: e.value,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Set<String>>(
      future: SocialAccess.schools(),
      builder: (context, snap) {
        if (!(snap.data?.contains(schoolId) ?? false)) return const SizedBox.shrink();
        final d = TD.dark(context);
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: TCard(
            color: TD.mint(d),
            icon: Icons.dynamic_feed_rounded,
            title: 'School feed',
            subtitle: 'News and photos from $schoolName',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => SchoolFeedScreen(
                  schoolId: schoolId,
                  schoolName: schoolName,
                  schoolLogo: schoolLogo,
                  children: children,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A school's feed for its members. A parent can switch to one of their
/// children: the child sees only posts the admin marked "Show to students",
/// and likes are saved as that child.
class SchoolFeedScreen extends StatefulWidget {
  final String schoolId;
  final String schoolName;
  final String? schoolLogo;
  final List<Map<String, dynamic>> children;
  final bool showBack;
  final Widget? trailing;
  final Widget? floatingActionButton;

  /// A child profile: always this student, no switcher (likes saved as them).
  final Map<String, dynamic>? viewAs;
  const SchoolFeedScreen({
    super.key,
    required this.schoolId,
    required this.schoolName,
    this.schoolLogo,
    this.children = const [],
    this.showBack = true,
    this.trailing,
    this.floatingActionButton,
    this.viewAs,
  });

  @override
  State<SchoolFeedScreen> createState() => _SchoolFeedScreenState();
}

class _SchoolFeedScreenState extends State<SchoolFeedScreen> {
  static const _page = 20;
  final _db = Supabase.instance.client;
  final List<Map<String, dynamic>> _posts = [];
  Set<String> _liked = {};
  bool _loading = true;
  bool _more = true;
  bool _failed = false;
  int _viewer = 0; // 0 = me; i = children[i - 1]
  int _generation = 0;

  String? get _studentId => widget.viewAs != null
      ? widget.viewAs!['id']?.toString()
      : _viewer == 0 ? null : widget.children[_viewer - 1]['id']?.toString();

  @override
  void initState() {
    super.initState();
    _fetch(reset: true);
  }

  Future<void> _fetch({bool reset = false}) async {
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
      var q = _db
          .from('posts')
          .select('id, school_id, title, body, media, media_thumbs, visibility, for_students, like_count, author_type, author_name, created_at')
          .eq('school_id', widget.schoolId)
          .eq('status', 'approved')
          .isFilter('deleted_at', null);
      if (_studentId != null) q = q.eq('for_students', true);
      final rows = List<Map<String, dynamic>>.from(
        await q.order('created_at', ascending: false).range(from, from + _page - 1),
      );
      final liked = await likedPostIds([for (final r in rows) r['id'].toString()], studentId: _studentId);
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

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final names = [
      'Me',
      for (final c in widget.children) (c['first_name'] ?? 'Child').toString(),
    ];

    Widget list;
    if (_posts.isEmpty && _loading) {
      list = Center(child: CircularProgressIndicator(color: TD.ink(d)));
    } else if (_posts.isEmpty) {
      list = ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          _failed
              ? TEmpty(
                  icon: Icons.wifi_off_rounded,
                  title: 'Could not load the feed',
                  message: 'Check your connection and pull down to try again.',
                )
              : TEmpty(
                  icon: Icons.dynamic_feed_rounded,
                  title: 'No posts yet',
                  message: _studentId == null
                      ? 'News and photos from ${widget.schoolName} will show here.'
                      : 'Posts your school shares with students will show here.',
                ),
        ],
      );
    } else {
      list = ListView.builder(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
        itemCount: _posts.length + 1,
        itemBuilder: (_, i) {
          if (i == _posts.length) {
            if (!_more) return const SizedBox(height: 24);
            if (!_loading && !_failed) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && !_loading) _fetch();
              });
            }
            return Padding(
              padding: const EdgeInsets.all(12),
              child: Center(
                child: _failed
                    ? TPill('Try again', onTap: _fetch)
                    : CircularProgressIndicator(color: TD.ink(d)),
              ),
            );
          }
          final p = _posts[i];
          return TMaxWidth(
            child: SocialPostCard(
              key: ValueKey('${p['id']}-$_viewer'),
              post: p,
              schoolName: widget.schoolName,
              schoolLogo: widget.schoolLogo,
              public: false,
              liked: _liked.contains(p['id'].toString()),
              studentId: _studentId,
            ),
          );
        },
      );
    }

    return Scaffold(
      floatingActionButton: widget.floatingActionButton,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
              child: THeader(title: widget.schoolName, showBack: widget.showBack, trailing: widget.trailing),
            ),
            if (widget.children.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
                child: TMaxWidth(
                  child: TSegmented(
                    labels: names,
                    index: _viewer,
                    onChanged: (i) {
                      if (i == _viewer) return;
                      setState(() => _viewer = i);
                      _fetch(reset: true);
                    },
                  ),
                ),
              ),
            Expanded(
              child: RefreshIndicator(
                color: TD.ink(d),
                onRefresh: () => _fetch(reset: true),
                child: list,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The feed card for staff (admins, teachers): their own school's feed, shown
/// only while Social Space is on for it.
class StaffSchoolFeedCard extends StatefulWidget {
  const StaffSchoolFeedCard({super.key});

  @override
  State<StaffSchoolFeedCard> createState() => _StaffSchoolFeedCardState();
}

class _StaffSchoolFeedCardState extends State<StaffSchoolFeedCard> {
  Map<String, dynamic>? _school;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final db = Supabase.instance.client;
      final uid = db.auth.currentUser?.id;
      if (uid == null) return;
      final active = await SocialAccess.schools();
      if (active.isEmpty) return;
      final profile = await db.from('profiles').select('school_id').eq('id', uid).maybeSingle();
      final id = profile?['school_id']?.toString();
      if (id == null || !active.contains(id)) return;
      final s = await db.from('schools').select('id, name, logo_url').eq('id', id).maybeSingle();
      if (mounted && s != null) setState(() => _school = Map<String, dynamic>.from(s));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final s = _school;
    if (s == null) return const SizedBox.shrink();
    return SchoolFeedCard(
      schoolId: s['id'].toString(),
      schoolName: (s['name'] ?? 'School').toString(),
      schoolLogo: s['logo_url']?.toString(),
    );
  }
}
