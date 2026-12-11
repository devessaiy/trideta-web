import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/screens/auth/login_screen.dart';
import 'package:trideta_v2/screens/auth/school_registration_screen.dart';
import 'package:trideta_v2/screens/guest/web_gate.dart';
import 'package:trideta_v2/services/app_update_gate.dart';
import 'package:trideta_v2/services/feed_cache.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/social/post_widgets.dart';

/// Guest mode: no account, read only. Guests can find schools that chose to
/// be listed and read those schools' public posts. Anything more (contacting,
/// reacting, following) asks them to sign up or log in.
///
/// Only `school_directory` and public `posts` are readable without an account
/// (enforced by the database), so nothing private can show here.
class GuestHomeScreen extends StatefulWidget {
  const GuestHomeScreen({super.key});

  @override
  State<GuestHomeScreen> createState() => _GuestHomeScreenState();
}

final _db = Supabase.instance.client;

class _GuestHomeScreenState extends State<GuestHomeScreen> {
  int _tab = 0;
  String? _apkUrl; // website only: where the Android app downloads from

  @override
  void initState() {
    super.initState();
    if (kIsWeb) _loadApkLink();
  }

  Future<void> _loadApkLink() async {
    try {
      final row = await _db.from('app_release').select('update_url').eq('platform', 'android').maybeSingle();
      final url = row?['update_url']?.toString();
      if (mounted && url != null && url.startsWith('http')) setState(() => _apkUrl = url);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
              child: THeader(
                title: _tab == 0 ? 'Find a school' : 'School news',
                showBack: false,
                trailing: TPill('Log in', leading: const Icon(Icons.login_rounded, size: 15), onTap: () => openLogin(context)),
              ),
            ),
            if (_apkUrl != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: TNotice(
                  'Parents, teachers and schools use Trideta on the Android app.',
                  title: 'Get the Trideta app',
                  icon: Icons.android_rounded,
                  action: TPill('Download', leading: const Icon(Icons.download_rounded, size: 15), onTap: () => AppUpdateGate.openStore(_apkUrl)),
                ),
              ),
            Expanded(
              child: IndexedStack(index: _tab, children: const [_SchoolFinder(), _NewsFeed()]),
            ),
          ],
        ),
      ),
      bottomNavigationBar: TFloatingNav(
        items: const [
          TFloatingNavItem(icon: Icons.travel_explore_outlined, activeIcon: Icons.travel_explore, label: 'Schools'),
          TFloatingNavItem(icon: Icons.newspaper_outlined, activeIcon: Icons.newspaper, label: 'News'),
        ],
        index: _tab,
        onTap: (i) => setState(() => _tab = i),
      ),
    );
  }
}

/// Back to the login screen. On the guest-only website the guest home is the
/// first page, so the login screen is opened on top instead.
void openLogin(BuildContext context) {
  final nav = Navigator.of(context);
  if (WebGate.guestOnly || !nav.canPop()) {
    nav.push(MaterialPageRoute(builder: (_) => const LoginScreen()));
  } else {
    nav.popUntil((r) => r.isFirst);
  }
}

/// "Sign up / Log in to interact" sheet.
void showGuestJoinSheet(BuildContext context, {String? reason}) {
  showTSheet(
    context,
    builder: (ctx) {
      final d = TD.dark(ctx);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: TChip(icon: Icons.lock_open_rounded, size: 60, background: TD.blue(d))),
          const SizedBox(height: 14),
          Text('Sign up or log in to continue', textAlign: TextAlign.center, style: TD.h(d, size: 20)),
          const SizedBox(height: 8),
          Text(
            reason ??
                'Guests can browse schools and read news. Parents and staff get their account from '
                    'their school; school owners can register their school for free.',
            textAlign: TextAlign.center,
            style: TextStyle(color: TD.ink(d), height: 1.45),
          ),
          const SizedBox(height: 18),
          TButton(
            'Log in',
            icon: Icons.login_rounded,
            onPressed: () {
              Navigator.pop(ctx);
              openLogin(context);
            },
          ),
          const SizedBox(height: 10),
          TButton(
            'Register a school',
            icon: Icons.domain_add_rounded,
            secondary: true,
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => WebGate.guestOnly ? const UseTheAppScreen(forRegistration: true) : const SchoolRegistrationScreen(),
                ),
              );
            },
          ),
        ],
      );
    },
  );
}

// ---------------------------------------------------------------- schools

class _SchoolFinder extends StatefulWidget {
  const _SchoolFinder();

  @override
  State<_SchoolFinder> createState() => _SchoolFinderState();
}

class _SchoolFinderState extends State<_SchoolFinder> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  bool _failed = false;
  int _ticket = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final ticket = ++_ticket;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      // Characters that have meaning in the filter syntax are dropped.
      final q = _search.text.replaceAll(RegExp(r'[,()%*\\.:"]'), ' ').trim();
      var query = _db
          .from('school_directory')
          .select('school_id, display_name, tagline, town, state, logo_url, levels')
          .eq('listed', true);
      if (q.isNotEmpty) {
        query = query.or('display_name.ilike.%$q%,town.ilike.%$q%,state.ilike.%$q%');
      }
      final rows = await query.order('display_name').limit(60);
      if (ticket != _ticket || !mounted) return;
      setState(() {
        _rows = List<Map<String, dynamic>>.from(rows);
        _loading = false;
      });
    } catch (_) {
      if (ticket != _ticket || !mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _load(),
            decoration: InputDecoration(
              hintText: 'School name, town or state',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward_rounded), onPressed: _load),
            ),
          ),
        ),
        Expanded(
          child: _loading
              ? Center(child: CircularProgressIndicator(color: TD.ink(d)))
              : _failed
              ? _Retry(onRetry: _load)
              : _rows.isEmpty
              ? ListView(
                  children: const [
                    TEmpty(icon: Icons.travel_explore_rounded, title: 'No schools found', message: 'Try another name or town.'),
                  ],
                )
              : RefreshIndicator(
                  color: TD.ink(d),
                  onRefresh: _load,
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
                    itemCount: _rows.length,
                    itemBuilder: (_, i) => _SchoolTile(row: _rows[i]),
                  ),
                ),
        ),
      ],
    );
  }
}

class _SchoolTile extends StatelessWidget {
  final Map<String, dynamic> row;
  const _SchoolTile({required this.row});

  @override
  Widget build(BuildContext context) {
    final place = [row['town'], row['state']].where((x) => (x ?? '').toString().isNotEmpty).join(', ');
    final tagline = (row['tagline'] ?? '').toString();
    return TCard(
      leading: _Logo(value: row['logo_url']?.toString(), name: row['display_name']?.toString() ?? '', size: 48),
      title: row['display_name']?.toString() ?? '',
      subtitle: [if (tagline.isNotEmpty) tagline, if (place.isNotEmpty) place].join('\n'),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => GuestSchoolScreen(schoolId: row['school_id'].toString())),
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  final String? value;
  final String name;
  final double size;
  const _Logo({required this.value, required this.name, this.size = 48});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return TAvatar(image: PhotoStore.publicImage(value), name: name.isEmpty ? '?' : name, size: size, background: TD.blue(d));
  }
}

class _Retry extends StatelessWidget {
  final VoidCallback onRetry;
  const _Retry({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return TEmpty(
      icon: Icons.cloud_off_rounded,
      title: 'Could not load',
      message: 'Check your connection and try again.',
      action: TButton('Try again', secondary: true, expand: false, onPressed: onRetry),
    );
  }
}

// ------------------------------------------------------------- school page

class GuestSchoolScreen extends StatefulWidget {
  final String schoolId;
  const GuestSchoolScreen({super.key, required this.schoolId});

  @override
  State<GuestSchoolScreen> createState() => _GuestSchoolScreenState();
}

class _GuestSchoolScreenState extends State<GuestSchoolScreen> {
  Map<String, dynamic>? _school;
  List<Map<String, dynamic>> _posts = [];
  Set<String> _liked = {};
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final s = await _db.from('school_directory').select().eq('school_id', widget.schoolId).maybeSingle();
      final p = s == null
          ? const []
          : await _db
              .from('posts')
              .select('id, school_id, title, body, media, media_thumbs, visibility, like_count, author_type, author_name, created_at')
              .eq('school_id', widget.schoolId)
              .eq('visibility', 'public')
              .order('created_at', ascending: false)
              .limit(20);
      final liked = await likedPostIds([for (final r in p) r['id'].toString()]);
      if (!mounted) return;
      setState(() {
        _school = s;
        _posts = List<Map<String, dynamic>>.from(p);
        _liked = liked;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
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
    final s = _school;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
              child: THeader(title: s?['display_name'] ?? 'School'),
            ),
            Expanded(
              child: _loading
                  ? Center(child: CircularProgressIndicator(color: TD.ink(d)))
                  : _failed
                  ? _Retry(onRetry: _load)
                  : s == null
                  ? const TEmpty(icon: Icons.domain_disabled_rounded, title: 'This school is not listed any more')
                  : RefreshIndicator(color: TD.ink(d), onRefresh: _load, child: _body(d, s)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(bool d, Map<String, dynamic> s) {
    final photos = List<String>.from(s['photos'] ?? const []);
    final levels = List<String>.from(s['levels'] ?? const []);
    final subjects = List<String>.from(s['subjects'] ?? const []);
    final place = [s['address'], s['town'], s['state']].where((x) => (x ?? '').toString().isNotEmpty).join(', ');
    final contacts = <(IconData, String)>[
      if (place.isNotEmpty) (Icons.place_outlined, place),
      if ((s['contact_phone'] ?? '').toString().isNotEmpty) (Icons.phone_outlined, s['contact_phone'].toString()),
      if ((s['contact_email'] ?? '').toString().isNotEmpty) (Icons.mail_outline_rounded, s['contact_email'].toString()),
      if ((s['website'] ?? '').toString().isNotEmpty) (Icons.language_rounded, s['website'].toString()),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
      children: [
        TMaxWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(color: TD.blue(d), borderRadius: BorderRadius.circular(28)),
                child: Row(
                  children: [
                    TAvatar(image: PhotoStore.publicImage(s['logo_url']?.toString()), name: s['display_name'] ?? '?', size: 68, background: TD.card(d)),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s['display_name'] ?? '', style: TD.h(d, size: 21)),
                          if ((s['tagline'] ?? '').toString().isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(s['tagline'], style: TextStyle(color: TD.ink(d), fontSize: 13.5)),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (photos.isNotEmpty) ...[
                const SizedBox(height: 12),
                SizedBox(
                  height: 160,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: photos.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (_, i) => _PublicPhoto(value: photos[i], width: 220, height: 160),
                  ),
                ),
              ],
              if ((s['description'] ?? '').toString().isNotEmpty) ...[
                const TLabel('About'),
                TCard(child: Text(s['description'], style: TextStyle(color: TD.ink(d), height: 1.5))),
              ],
              if (contacts.isNotEmpty) ...[
                const TLabel('Contact'),
                TGroup(
                  children: [
                    for (final c in contacts)
                      TRow(
                        icon: c.$1,
                        title: c.$2,
                        chevron: false,
                        subtitleLines: 3,
                      ),
                  ],
                ),
              ],
              if (levels.isNotEmpty) ...[
                const TLabel('Classes'),
                Wrap(spacing: 8, runSpacing: 8, children: [for (final l in levels) TPill(l, small: true, background: TD.mint(d))]),
              ],
              if (subjects.isNotEmpty) ...[
                const TLabel('Subjects'),
                Wrap(spacing: 8, runSpacing: 8, children: [for (final l in subjects) TPill(l, small: true, background: TD.purple(d))]),
              ],
              const SizedBox(height: 20),
              TButton(
                'Join this school',
                icon: Icons.how_to_reg_rounded,
                onPressed: () => showGuestJoinSheet(
                  context,
                  reason: 'To enrol a child or follow this school in Trideta, ask the school to add you as a parent, '
                      'then log in with the email you gave them.',
                ),
              ),
              const TLabel('News'),
              if (_posts.isEmpty)
                const TEmpty(icon: Icons.newspaper_rounded, title: 'No news yet')
              else
                for (final p in _posts) _PostCard(post: p, school: s, showSchool: false, liked: _liked.contains(p['id'].toString())),
            ],
          ),
        ),
      ],
    );
  }
}

class _PublicPhoto extends StatelessWidget {
  final String value;
  final double width;
  final double height;
  const _PublicPhoto({required this.value, required this.width, required this.height});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final img = PhotoStore.publicImage(value);
    final empty = Container(width: width, height: height, color: TD.chip(d));
    if (img == null) return empty;
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Image(
        image: img,
        width: width,
        height: height,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => empty,
        loadingBuilder: (_, child, p) => p == null ? child : empty,
      ),
    );
  }
}

// -------------------------------------------------------------------- news

class _NewsFeed extends StatefulWidget {
  const _NewsFeed();

  @override
  State<_NewsFeed> createState() => _NewsFeedState();
}

class _NewsFeedState extends State<_NewsFeed> {
  static const _page = 20;
  final List<Map<String, dynamic>> _posts = [];
  final Set<String> _liked = {};
  final Map<String, Map<String, dynamic>> _schools = {};
  bool _loading = true;
  bool _more = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _fetch(reset: true);
  }

  static const _cols =
      'id, school_id, title, body, media, media_thumbs, visibility, like_count, author_type, author_name, created_at, updated_at';
  FeedCache? _cache;

  PostgrestFilterBuilder<List<Map<String, dynamic>>> _base(String cols) =>
      _db.from('posts').select(cols).eq('visibility', 'public');

  /// School names and logos for the posts shown, kept with the saved feed.
  Future<void> _fillSchools(FeedCache cache) async {
    final missing = cache.posts.map((r) => r['school_id'].toString()).where((id) => !_schools.containsKey(id)).toSet();
    if (missing.isEmpty) return;
    final dirs = await _db
        .from('school_directory')
        .select('school_id, display_name, logo_url')
        .inFilter('school_id', missing.toList());
    for (final s in dirs) {
      _schools[s['school_id'].toString()] = Map<String, dynamic>.from(s);
    }
    cache.extra['schools'] = _schools;
  }

  void _show(FeedCache cache) {
    _posts
      ..clear()
      ..addAll(cache.posts);
    _liked
      ..clear()
      ..addAll(cache.liked);
  }

  /// The news saved on the phone shows at once; then only what changed since
  /// is fetched (or the newest page when nothing usable is saved).
  Future<void> _fetch({bool reset = false}) async {
    if (!reset) return _older();
    final cache = FeedCache('news');
    _cache = cache;
    final had = await cache.read();
    final saved = cache.extra['schools'];
    if (saved is Map) {
      for (final e in saved.entries) {
        _schools.putIfAbsent(e.key.toString(), () => Map<String, dynamic>.from(e.value as Map));
      }
    }
    if (!mounted) return;
    setState(() {
      if (had) _show(cache);
      _more = true;
      _loading = true;
      _failed = false;
    });
    try {
      final caughtUp = had && await cache.catchUp(_base, columns: _cols, likedOf: likedPostIds);
      var more = true;
      if (!caughtUp) {
        final rows = List<Map<String, dynamic>>.from(
          await _base(_cols).order('created_at', ascending: false).limit(_page),
        );
        cache.replace(rows, await likedPostIds([for (final r in rows) r['id'].toString()]));
        more = rows.length == _page;
      }
      await _fillSchools(cache);
      await cache.write();
      if (!mounted) return;
      setState(() {
        _show(cache);
        _more = more;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = _posts.isEmpty;
          _more = _posts.isNotEmpty;
        });
      }
    }
  }

  void _likeChanged(Map<String, dynamic> p, ({bool liked, int count}) v) {
    final id = p['id'].toString();
    v.liked ? _liked.add(id) : _liked.remove(id);
    final cache = _cache;
    if (cache == null) return;
    v.liked ? cache.liked.add(id) : cache.liked.remove(id);
    for (final c in cache.posts) {
      if (c['id'].toString() == id) c['like_count'] = v.count;
    }
    cache.write();
  }

  Future<void> _older() async {
    final cache = _cache;
    if (cache == null) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      var q = _base(_cols);
      final oldest = cache.oldest;
      if (oldest != null) q = q.lt('created_at', oldest);
      final rows = List<Map<String, dynamic>>.from(await q.order('created_at', ascending: false).limit(_page));
      cache.appendOlder(rows, await likedPostIds([for (final r in rows) r['id'].toString()]));
      await _fillSchools(cache);
      if (!mounted) return;
      setState(() {
        _show(cache);
        _more = rows.length == _page;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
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
    if (_posts.isEmpty) {
      if (_loading) return Center(child: CircularProgressIndicator(color: TD.ink(d)));
      if (_failed) return _Retry(onRetry: () => _fetch(reset: true));
      return RefreshIndicator(
        color: TD.ink(d),
        onRefresh: () => _fetch(reset: true),
        child: ListView(
          children: const [
            TEmpty(icon: Icons.newspaper_rounded, title: 'No news yet', message: 'News from listed schools will show here.'),
          ],
        ),
      );
    }
    return RefreshIndicator(
      color: TD.ink(d),
      onRefresh: () => _fetch(reset: true),
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
        itemCount: _posts.length + 1,
        itemBuilder: (_, i) {
          if (i == _posts.length) {
            if (!_more) return const SizedBox(height: 24);
            return Padding(
              padding: const EdgeInsets.all(12),
              child: Center(
                child: _loading
                    ? CircularProgressIndicator(color: TD.ink(d))
                    : TPill(_failed ? 'Try again' : 'Load more', onTap: _fetch),
              ),
            );
          }
          final p = _posts[i];
          return TMaxWidth(
            child: _PostCard(
              post: p,
              school: _schools[p['school_id'].toString()],
              showSchool: true,
              liked: _liked.contains(p['id'].toString()),
              onLikeChanged: (v) => _likeChanged(p, v),
            ),
          );
        },
      ),
    );
  }
}

class _PostCard extends StatelessWidget {
  final Map<String, dynamic> post;
  final Map<String, dynamic>? school;
  final bool showSchool;
  final bool liked;
  final ValueChanged<({bool liked, int count})>? onLikeChanged;
  const _PostCard({required this.post, required this.school, required this.showSchool, this.liked = false, this.onLikeChanged});

  @override
  Widget build(BuildContext context) {
    return SocialPostCard(
      post: post,
      schoolName: school?['display_name']?.toString() ?? 'School',
      schoolLogo: school?['logo_url']?.toString(),
      public: true,
      liked: liked,
      onLikeChanged: onLikeChanged,
      onSchoolTap: showSchool
          ? () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => GuestSchoolScreen(schoolId: post['school_id'].toString())),
              )
          : null,
      onSignInNeeded: () => showGuestJoinSheet(context, reason: 'Log in to like posts.'),
    );
  }
}

