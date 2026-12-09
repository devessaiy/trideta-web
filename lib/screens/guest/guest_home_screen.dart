import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/screens/auth/login_screen.dart';
import 'package:trideta_v2/screens/auth/school_registration_screen.dart';
import 'package:trideta_v2/screens/guest/web_gate.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:trideta_v2/widgets/trideta_ui_kit.dart';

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

const _accent = Color(0xFF1E3A8A);
final _db = Supabase.instance.client;

class _GuestHomeScreenState extends State<GuestHomeScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final d = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: PUi.bg(d),
      appBar: AppBar(
        title: Text(_tab == 0 ? 'Find a school' : 'School news'),
        actions: [
          TextButton(
            onPressed: () => openLogin(context),
            child: const Text('Log in'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: const [_SchoolFinder(), _NewsFeed()],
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
  final d = Theme.of(context).brightness == Brightness.dark;
  showModalBottomSheet(
    context: context,
    useSafeArea: true,
    builder: (ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PIconBadge(icon: Icons.lock_open_rounded, color: _accent, size: 56, iconSize: 28),
          const SizedBox(height: 16),
          Text('Sign up or log in to continue',
              textAlign: TextAlign.center, style: PUi.title(d, size: 20)),
          const SizedBox(height: 8),
          Text(
            reason ??
                'Guests can browse schools and read news. Parents and staff get their account from '
                    'their school; school owners can register their school for free.',
            textAlign: TextAlign.center,
            style: TextStyle(color: PUi.muted(d)),
          ),
          const SizedBox(height: 20),
          FilledButton(
            style: PUi.filledPill(_accent),
            onPressed: () {
              Navigator.pop(ctx);
              openLogin(context);
            },
            child: const Text('Log in'),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            style: PUi.outlinedPill(_accent),
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.push(context, MaterialPageRoute(
                  builder: (_) => WebGate.guestOnly
                      ? const UseTheAppScreen(forRegistration: true)
                      : const SchoolRegistrationScreen(),
                ),);
            },
            child: const Text('Register a school'),
          ),
        ],
      ),
    ),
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
    final d = Theme.of(context).brightness == Brightness.dark;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _load(),
            decoration: InputDecoration(
              hintText: 'School name, town or state',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward), onPressed: _load),
              filled: true,
              fillColor: PUi.surface(d),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none),
            ),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _failed
                  ? _Retry(onRetry: _load)
                  : _rows.isEmpty
                      ? ListView(children: const [
                          PEmptyState(
                            title: 'No schools found',
                            message: 'Try another name or town.',
                            accent: _accent,
                          ),
                        ])
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                            itemCount: _rows.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 10),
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
    final d = Theme.of(context).brightness == Brightness.dark;
    final place = [row['town'], row['state']].where((x) => (x ?? '').toString().isNotEmpty).join(', ');
    return PCard(
      padding: const EdgeInsets.all(14),
      radius: 18,
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => GuestSchoolScreen(schoolId: row['school_id'].toString())),
      ),
      child: Row(
        children: [
          _Logo(value: row['logo_url']?.toString(), name: row['display_name']?.toString() ?? '', size: 52),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(row['display_name'] ?? '',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5, color: PUi.ink(d))),
                if ((row['tagline'] ?? '').toString().isNotEmpty)
                  Text(row['tagline'], maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: PUi.muted(d), fontSize: 13)),
                if (place.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Row(children: [
                    Icon(Icons.place_outlined, size: 14, color: PUi.muted(d)),
                    const SizedBox(width: 4),
                    Expanded(child: Text(place, style: TextStyle(fontSize: 12.5, color: PUi.muted(d)))),
                  ]),
                ],
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: PUi.muted(d)),
        ],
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
    final d = Theme.of(context).brightness == Brightness.dark;
    final img = PhotoStore.publicImage(value);
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: PUi.tint(_accent, d, 0.12),
      backgroundImage: img,
      onBackgroundImageError: img == null ? null : (_, _) {},
      child: img == null
          ? Text(name.isEmpty ? '?' : name[0].toUpperCase(),
              style: TextStyle(color: _accent, fontWeight: FontWeight.w800, fontSize: size * 0.4))
          : null,
    );
  }
}

class _Retry extends StatelessWidget {
  final VoidCallback onRetry;
  const _Retry({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Could not load. Check your connection.'),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
      ]),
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
              .select('id, school_id, title, body, media, created_at')
              .eq('school_id', widget.schoolId)
              .eq('visibility', 'public')
              .order('created_at', ascending: false)
              .limit(20);
      if (!mounted) return;
      setState(() {
        _school = s;
        _posts = List<Map<String, dynamic>>.from(p);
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
    final d = Theme.of(context).brightness == Brightness.dark;
    final s = _school;
    return Scaffold(
      backgroundColor: PUi.bg(d),
      appBar: AppBar(title: Text(s?['display_name'] ?? 'School')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _failed
              ? _Retry(onRetry: _load)
              : s == null
                  ? const Center(child: Text('This school is not listed any more.'))
                  : RefreshIndicator(onRefresh: _load, child: _body(d, s)),
    );
  }

  Widget _body(bool d, Map<String, dynamic> s) {
    final photos = List<String>.from(s['photos'] ?? const []);
    final levels = List<String>.from(s['levels'] ?? const []);
    final subjects = List<String>.from(s['subjects'] ?? const []);
    final place = [s['address'], s['town'], s['state']]
        .where((x) => (x ?? '').toString().isNotEmpty)
        .join(', ');
    Widget info(IconData icon, String? text) => (text ?? '').isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, size: 18, color: PUi.muted(d)),
              const SizedBox(width: 10),
              Expanded(child: SelectableText(text!, style: TextStyle(color: PUi.ink(d)))),
            ]),
          );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(children: [
          _Logo(value: s['logo_url']?.toString(), name: s['display_name'] ?? '', size: 72),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s['display_name'] ?? '', style: PUi.title(d, size: 22)),
              if ((s['tagline'] ?? '').toString().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(s['tagline'], style: TextStyle(color: PUi.muted(d))),
                ),
            ]),
          ),
        ]),
        if (photos.isNotEmpty) ...[
          const SizedBox(height: 16),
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
          const SizedBox(height: 16),
          Text('ABOUT', style: PUi.sectionLabel(d)),
          const SizedBox(height: 6),
          Text(s['description'], style: TextStyle(color: PUi.ink(d), height: 1.45)),
        ],
        const SizedBox(height: 16),
        PCard(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('CONTACT', style: PUi.sectionLabel(d)),
            info(Icons.place_outlined, place),
            info(Icons.phone_outlined, s['contact_phone']),
            info(Icons.mail_outline, s['contact_email']),
            info(Icons.language, s['website']),
          ]),
        ),
        if (levels.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('CLASSES', style: PUi.sectionLabel(d)),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final l in levels) PPill(text: l, color: _accent)]),
        ],
        if (subjects.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('SUBJECTS', style: PUi.sectionLabel(d)),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final l in subjects) PPill(text: l, color: Colors.teal)]),
        ],
        const SizedBox(height: 20),
        FilledButton.icon(
          style: PUi.filledPill(_accent),
          onPressed: () => showGuestJoinSheet(
            context,
            reason: 'To enrol a child or follow this school in Trideta, ask the school to add you as a parent, '
                'then log in with the email you gave them.',
          ),
          icon: const Icon(Icons.how_to_reg_outlined),
          label: const Text('Join this school'),
        ),
        const SizedBox(height: 24),
        Text('NEWS', style: PUi.sectionLabel(d)),
        const SizedBox(height: 8),
        if (_posts.isEmpty)
          Text('No news yet.', style: TextStyle(color: PUi.muted(d)))
        else
          for (final p in _posts) ...[
            _PostCard(post: p, school: s, showSchool: false),
            const SizedBox(height: 12),
          ],
        const SizedBox(height: 24),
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
    final d = Theme.of(context).brightness == Brightness.dark;
    final img = PhotoStore.publicImage(value);
    final empty = Container(width: width, height: height, color: PUi.surfaceAlt(d));
    if (img == null) return empty;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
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
  final Map<String, Map<String, dynamic>> _schools = {};
  bool _loading = true;
  bool _more = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _fetch(reset: true);
  }

  Future<void> _fetch({bool reset = false}) async {
    if (reset) {
      _posts.clear();
      _more = true;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final from = _posts.length;
      final rows = List<Map<String, dynamic>>.from(await _db
          .from('posts')
          .select('id, school_id, title, body, media, created_at')
          .eq('visibility', 'public')
          .order('created_at', ascending: false)
          .range(from, from + _page - 1));
      final missing = rows.map((r) => r['school_id'].toString()).where((id) => !_schools.containsKey(id)).toSet();
      if (missing.isNotEmpty) {
        final dirs = await _db
            .from('school_directory')
            .select('school_id, display_name, logo_url')
            .inFilter('school_id', missing.toList());
        for (final s in dirs) {
          _schools[s['school_id'].toString()] = Map<String, dynamic>.from(s);
        }
      }
      if (!mounted) return;
      setState(() {
        _posts.addAll(rows);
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
    if (_posts.isEmpty) {
      if (_loading) return const Center(child: CircularProgressIndicator());
      if (_failed) return _Retry(onRetry: () => _fetch(reset: true));
      return RefreshIndicator(
        onRefresh: () => _fetch(reset: true),
        child: ListView(children: const [
          PEmptyState(
            title: 'No news yet',
            message: 'News from listed schools will show here.',
            accent: _accent,
          ),
        ]),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _fetch(reset: true),
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        itemCount: _posts.length + 1,
        itemBuilder: (_, i) {
          if (i == _posts.length) {
            if (!_more) return const SizedBox(height: 24);
            return Padding(
              padding: const EdgeInsets.all(12),
              child: Center(
                child: _loading
                    ? const CircularProgressIndicator()
                    : OutlinedButton(onPressed: _fetch, child: Text(_failed ? 'Try again' : 'Load more')),
              ),
            );
          }
          final p = _posts[i];
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _PostCard(post: p, school: _schools[p['school_id'].toString()], showSchool: true),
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
  const _PostCard({required this.post, required this.school, required this.showSchool});

  @override
  Widget build(BuildContext context) {
    final d = Theme.of(context).brightness == Brightness.dark;
    final media = List<String>.from(post['media'] ?? const []);
    final name = school?['display_name']?.toString() ?? 'School';
    return PCard(
      padding: const EdgeInsets.all(16),
      radius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showSchool)
            InkWell(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => GuestSchoolScreen(schoolId: post['school_id'].toString())),
              ),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(children: [
                  _Logo(value: school?['logo_url']?.toString(), name: name, size: 36),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(name,
                        style: TextStyle(fontWeight: FontWeight.w800, color: PUi.ink(d))),
                  ),
                  Text(_date(post['created_at']), style: TextStyle(fontSize: 12, color: PUi.muted(d))),
                ]),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(_date(post['created_at']), style: TextStyle(fontSize: 12, color: PUi.muted(d))),
            ),
          if ((post['title'] ?? '').toString().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(post['title'],
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: PUi.ink(d))),
            ),
          Text(post['body'] ?? '', style: TextStyle(color: PUi.ink(d), height: 1.4)),
          if (media.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 180,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: media.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => _PublicPhoto(
                  value: media[i],
                  width: media.length == 1 ? MediaQuery.of(context).size.width - 66 : 240,
                  height: 180,
                ),
              ),
            ),
          ],
          const SizedBox(height: 6),
          Row(children: [
            TextButton.icon(
              onPressed: () => showGuestJoinSheet(context),
              icon: const Icon(Icons.favorite_border, size: 18),
              label: const Text('Like'),
            ),
            TextButton.icon(
              onPressed: () => showGuestJoinSheet(context),
              icon: const Icon(Icons.chat_bubble_outline, size: 18),
              label: const Text('Comment'),
            ),
          ]),
        ],
      ),
    );
  }
}

String _date(dynamic v) {
  final t = DateTime.tryParse(v?.toString() ?? '')?.toLocal();
  if (t == null) return '';
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${t.day} ${m[t.month - 1]} ${t.year}';
}
