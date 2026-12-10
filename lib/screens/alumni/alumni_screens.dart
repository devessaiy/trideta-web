import 'dart:async';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/main.dart' show isInteractingWithSystem;
import 'package:trideta_v2/screens/auth/login_screen.dart';
import 'package:trideta_v2/screens/social/school_feed_screen.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:trideta_v2/services/session_guard.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/social/post_widgets.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// Alumni: graduates of a school (End of Year puts them in public.alumni).
/// They sign up with any email, prove who they are with their admission
/// number, and get in once the school's admin approves them. Everything is
/// checked again by the database (request_alumni_access, alumni_save_post).

SupabaseClient get _db => Supabase.instance.client;

String _err(Object e) {
  if (e is PostgrestException && e.code == 'P0001') return e.message;
  if (e is AuthException) return e.message;
  return 'Could not reach the server. Check your connection and try again.';
}

class AlumniAccount {
  AlumniAccount._();

  /// The signed-in person's alumni account, or null if they have none.
  static Future<Map<String, dynamic>?> load() async {
    final res = await _db.rpc('my_alumni_account');
    return res is Map ? Map<String, dynamic>.from(res) : null;
  }
}

Future<void> _signOut(BuildContext context) async {
  try {
    await _db.auth.signOut();
  } catch (_) {}
  if (!context.mounted) return;
  Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const LoginScreen()),
    (_) => false,
  );
}

// ------------------------------------------------------------------- gate

/// Where an alumni login lands: waiting, not approved, paused, or home.
class AlumniGateScreen extends StatefulWidget {
  const AlumniGateScreen({super.key});

  @override
  State<AlumniGateScreen> createState() => _AlumniGateScreenState();
}

class _AlumniGateScreenState extends State<AlumniGateScreen> {
  Map<String, dynamic>? _acc;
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
      final acc = await AlumniAccount.load();
      final uid = _db.auth.currentUser?.id;
      if (uid != null && acc != null) await SessionSnapshot.save(uid, role: 'alumni');
      if (!mounted) return;
      if (acc?['status'] == 'approved' && acc?['social_active'] == true) {
        Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => AlumniHomeScreen(account: acc!)));
        return;
      }
      setState(() {
        _acc = acc;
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
    final acc = _acc;
    final status = acc?['status']?.toString();
    final school = (acc?['school_name'] ?? 'your school').toString();
    final note = (acc?['review_note'] ?? '').toString();

    Widget body;
    if (_loading) {
      body = Center(child: CircularProgressIndicator(color: TD.ink(d)));
    } else {
      final (icon, title, message) = _failed
          ? (Icons.wifi_off_rounded, 'Could not check your account', 'Check your connection and try again.')
          : switch (status) {
              'pending' => (
                Icons.hourglass_top_rounded,
                'Waiting for $school',
                'Your request has been sent to the school. You can log in as soon as the admin approves it.',
              ),
              'rejected' => (
                Icons.block_rounded,
                'Your request was not approved',
                note.isEmpty ? 'Please contact $school if you think this is a mistake.' : 'The school said: "$note"',
              ),
              'suspended' => (
                Icons.lock_outline_rounded,
                'Your alumni account is paused',
                note.isEmpty ? 'Please contact $school.' : 'The school said: "$note"',
              ),
              'approved' => (
                Icons.pause_circle_outline_rounded,
                'The alumni space is closed for now',
                '$school\'s alumni space is not open at the moment. Please check again later.',
              ),
              _ => (
                Icons.school_outlined,
                'No alumni request yet',
                'Ask to join your school\'s alumni with your admission number.',
              ),
            };
      body = ListView(
        padding: const EdgeInsets.fromLTRB(20, 40, 20, 40),
        children: [
          TMaxWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TEmpty(icon: icon, title: title, message: message),
                const SizedBox(height: 20),
                if (!_failed && (status == null || status == 'rejected'))
                  TButton(
                    status == null ? 'Join your school\'s alumni' : 'Ask again',
                    icon: Icons.school_rounded,
                    onPressed: () => Navigator.pushReplacement(
                      context,
                      MaterialPageRoute(builder: (_) => const AlumniJoinScreen()),
                    ),
                  )
                else
                  TButton('Check again', icon: Icons.refresh_rounded, onPressed: _load),
                const SizedBox(height: 10),
                TButton('Log out', secondary: true, icon: Icons.logout_rounded, onPressed: () => _signOut(context)),
              ],
            ),
          ),
        ],
      );
    }

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(color: TD.ink(d), onRefresh: _load, child: body),
      ),
    );
  }
}

// ------------------------------------------------------------------- join

class AlumniJoinScreen extends StatefulWidget {
  const AlumniJoinScreen({super.key});

  @override
  State<AlumniJoinScreen> createState() => _AlumniJoinScreenState();
}

class _AlumniJoinScreenState extends State<AlumniJoinScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _search = TextEditingController();
  final _admission = TextEditingController();
  bool _hidePassword = true;
  bool _busy = false;
  String? _error;

  List<Map<String, dynamic>> _schools = [];
  Map<String, dynamic>? _school;
  Timer? _debounce;

  bool get _signedIn => _db.auth.currentSession != null;

  @override
  void dispose() {
    _debounce?.cancel();
    for (final c in [_name, _email, _password, _search, _admission]) {
      c.dispose();
    }
    super.dispose();
  }

  // Step 1: create the login (or sign in if this email already has one).
  Future<void> _createLogin() async {
    final email = _email.text.trim().toLowerCase();
    final password = _password.text;
    if (_name.text.trim().length < 2) return setState(() => _error = 'Please enter your full name.');
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return setState(() => _error = 'Please enter a valid email address.');
    }
    if (password.length < 8) return setState(() => _error = 'Use a password of at least 8 characters.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      AuthResponse res;
      try {
        res = await _db.auth.signUp(email: email, password: password);
      } on AuthException catch (e) {
        if (!e.message.toLowerCase().contains('already')) rethrow;
        res = await _db.auth.signInWithPassword(email: email, password: password);
      }
      if (res.session == null) {
        // Email confirmation is on: they confirm, then log in and continue.
        setState(() => _error = 'We sent a link to $email. Open it, then log in and tap "Join as alumni" again.');
      }
    } catch (e) {
      setState(() => _error = _err(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  void _onSearch(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      if (q.trim().length < 3) {
        if (mounted) setState(() => _schools = []);
        return;
      }
      try {
        final rows = await _db.rpc('alumni_school_search', params: {'p_query': q.trim()});
        if (mounted) setState(() => _schools = List<Map<String, dynamic>>.from(rows as List));
      } catch (_) {}
    });
  }

  // Step 2: ask the school.
  Future<void> _request() async {
    if (_school == null) return setState(() => _error = 'Choose your school.');
    if (_admission.text.trim().isEmpty) return setState(() => _error = 'Enter your admission number.');
    final name = _name.text.trim().isNotEmpty
        ? _name.text.trim()
        : (_db.auth.currentUser?.userMetadata?['full_name'] ?? '').toString();
    if (name.trim().length < 2) return setState(() => _error = 'Please enter your full name.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _db.rpc('request_alumni_access', params: {
        'p_school_id': _school!['id'],
        'p_admission_no': _admission.text.trim(),
        'p_full_name': name,
      });
      if (!mounted) return;
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const AlumniGateScreen()));
      return;
    } catch (e) {
      setState(() => _error = _err(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final step2 = _signedIn;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
          children: [
            THeader(
              title: 'Join your alumni',
              onBack: step2
                  ? () => _signOut(context)
                  : () => Navigator.maybePop(context),
            ),
            const SizedBox(height: 8),
            TMaxWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    step2 ? 'Step 2 of 2 · Find your school' : 'Step 1 of 2 · Your login',
                    style: TD.u(d, size: 13),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    step2
                        ? 'Your admission number proves you studied there. The school\'s admin checks your request before you can log in.'
                        : 'For graduates of a school that uses Trideta. Use your own email, not your parent\'s.',
                    style: TextStyle(color: TD.ink(d), height: 1.4),
                  ),
                  const SizedBox(height: 18),
                  if (!step2) ...[
                    TextField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      maxLength: 120,
                      decoration: const InputDecoration(labelText: 'Full name (as the school knew you)'),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      decoration: const InputDecoration(labelText: 'Email'),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _password,
                      obscureText: _hidePassword,
                      decoration: InputDecoration(
                        labelText: 'Password (8 characters or more)',
                        suffixIcon: IconButton(
                          icon: Icon(_hidePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                          onPressed: () => setState(() => _hidePassword = !_hidePassword),
                        ),
                      ),
                    ),
                  ] else ...[
                    if (_name.text.trim().isEmpty) ...[
                      TextField(
                        controller: _name,
                        textCapitalization: TextCapitalization.words,
                        maxLength: 120,
                        decoration: const InputDecoration(labelText: 'Full name (as the school knew you)'),
                      ),
                      const SizedBox(height: 6),
                    ],
                    if (_school == null) ...[
                      TSearchField(
                        controller: _search,
                        hint: 'Type your school\'s name',
                        onChanged: _onSearch,
                        onClear: () => setState(() => _schools = []),
                      ),
                      const SizedBox(height: 8),
                      if (_schools.isNotEmpty)
                        TGroup(
                          children: [
                            for (final s in _schools)
                              TRow(
                                icon: Icons.school_outlined,
                                title: (s['name'] ?? '').toString(),
                                chevron: true,
                                onTap: () => setState(() {
                                  _school = s;
                                  _schools = [];
                                }),
                              ),
                          ],
                        )
                      else if (_search.text.trim().length >= 3)
                        Text(
                          'No match. Only schools with an open alumni space are listed.',
                          style: TD.u(d, size: 12.5),
                        ),
                    ] else
                      TGroup(
                        children: [
                          TRow(
                            icon: Icons.school_rounded,
                            title: (_school!['name'] ?? '').toString(),
                            subtitle: 'Tap to change',
                            onTap: () => setState(() => _school = null),
                          ),
                        ],
                      ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _admission,
                      autocorrect: false,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(labelText: 'Your admission number'),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 14),
                    TNotice(_error!, tone: TTone.warning),
                  ],
                  const SizedBox(height: 20),
                  TButton(
                    step2 ? 'Send request to the school' : 'Continue',
                    loading: _busy,
                    onPressed: _busy ? null : (step2 ? _request : _createLogin),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------- home

class AlumniHomeScreen extends StatefulWidget {
  final Map<String, dynamic> account;
  const AlumniHomeScreen({super.key, required this.account});

  @override
  State<AlumniHomeScreen> createState() => _AlumniHomeScreenState();
}

class _AlumniHomeScreenState extends State<AlumniHomeScreen> {
  Future<void> _newPost() async {
    final saved = await openAlumniPostEditor(context, schoolId: widget.account['school_id'].toString());
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sent to your school. It shows in the feed once the admin approves it.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.account;
    return SchoolFeedScreen(
      schoolId: a['school_id'].toString(),
      schoolName: (a['school_name'] ?? 'School').toString(),
      schoolLogo: a['school_logo']?.toString(),
      showBack: false,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TRoundButton(
            icon: Icons.article_outlined,
            tooltip: 'My posts',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => AlumniMyPostsScreen(schoolId: a['school_id'].toString())),
            ),
          ),
          const SizedBox(width: 8),
          TRoundButton(icon: Icons.logout_rounded, tooltip: 'Log out', onTap: () => _signOut(context)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newPost,
        icon: const Icon(Icons.edit_rounded),
        label: const Text('New post'),
      ),
    );
  }
}

// --------------------------------------------------------------- my posts

class AlumniMyPostsScreen extends StatefulWidget {
  final String schoolId;
  const AlumniMyPostsScreen({super.key, required this.schoolId});

  @override
  State<AlumniMyPostsScreen> createState() => _AlumniMyPostsScreenState();
}

class _AlumniMyPostsScreenState extends State<AlumniMyPostsScreen> {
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
      final rows = await _db
          .from('posts')
          .select('id, title, body, media, media_thumbs, visibility, status, review_note, like_count, created_at')
          .eq('author_type', 'alumni')
          .eq('author_id', _db.auth.currentUser!.id)
          .isFilter('deleted_at', null)
          .order('created_at', ascending: false)
          .limit(50);
      if (mounted) {
        setState(() {
          _posts = List<Map<String, dynamic>>.from(rows);
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  Future<void> _edit(Map<String, dynamic> p) async {
    final saved = await openAlumniPostEditor(context, schoolId: widget.schoolId, post: p);
    if (saved == true) _load();
  }

  Future<void> _delete(Map<String, dynamic> p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this post?'),
        content: const Text('It disappears from the school feed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _db.rpc('alumni_delete_post', params: {'p_post_id': p['id']});
      _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return TPage(
      title: 'My posts',
      onRefresh: _load,
      children: [
        if (_loading && _posts.isEmpty)
          const TLoading()
        else if (_failed)
          TEmpty(icon: Icons.wifi_off_rounded, title: 'Could not load your posts', message: 'Pull down to try again.')
        else if (_posts.isEmpty)
          const TEmpty(
            icon: Icons.article_outlined,
            title: 'No posts yet',
            message: 'Tap "New post" on the feed to share news with your school.',
          )
        else
          for (final p in _posts)
            TCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      switch (p['status']) {
                        'approved' => const TTag('Approved', tone: TTone.success, icon: Icons.check_circle_outline),
                        'rejected' => const TTag('Not approved', tone: TTone.danger, icon: Icons.block_rounded),
                        _ => const TTag('Waiting for approval', tone: TTone.warning, icon: Icons.hourglass_top_rounded),
                      },
                      const Spacer(),
                      Text(postDate(p['created_at']), style: TD.u(d, size: 12)),
                    ],
                  ),
                  if ((p['review_note'] ?? '').toString().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text('School: "${p['review_note']}"', style: TD.u(d, size: 13)),
                  ],
                  const SizedBox(height: 8),
                  if ((p['title'] ?? '').toString().isNotEmpty) Text(p['title'], style: TD.h(d, size: 16)),
                  Text((p['body'] ?? '').toString(), maxLines: 4, overflow: TextOverflow.ellipsis),
                  if ((p['media'] as List?)?.isNotEmpty ?? false) ...[
                    const SizedBox(height: 8),
                    PostCollage(
                      media: List<String>.from(p['media']),
                      thumbs: List<String>.from(p['media_thumbs'] ?? const []),
                      public: false,
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (p['status'] == 'approved') ...[
                        Icon(Icons.favorite_rounded, size: 16, color: TD.muted(d)),
                        const SizedBox(width: 4),
                        Text('${p['like_count'] ?? 0}', style: TD.u(d, size: 13)),
                      ],
                      const Spacer(),
                      TPill('Edit', onTap: () => _edit(p)),
                      const SizedBox(width: 8),
                      TPill('Delete', onTap: () => _delete(p)),
                    ],
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

// ----------------------------------------------------------------- editor

Future<bool?> openAlumniPostEditor(BuildContext context, {required String schoolId, Map<String, dynamic>? post}) {
  return showTSheet<bool>(
    context,
    builder: (_) => _AlumniPostEditor(schoolId: schoolId, post: post),
  );
}

class _AlumniPostEditor extends StatefulWidget {
  final String schoolId;
  final Map<String, dynamic>? post;
  const _AlumniPostEditor({required this.schoolId, this.post});

  @override
  State<_AlumniPostEditor> createState() => _AlumniPostEditorState();
}

class _AlumniPostEditorState extends State<_AlumniPostEditor> {
  late final _title = TextEditingController(text: widget.post?['title'] ?? '');
  late final _body = TextEditingController(text: widget.post?['body'] ?? '');
  late String _visibility = widget.post?['visibility'] ?? 'public';
  late List<String> _media = List<String>.from(widget.post?['media'] ?? const []);
  late List<String> _thumbs = () {
    final t = List<String>.from(widget.post?['media_thumbs'] ?? const []);
    return [for (var i = 0; i < _media.length; i++) i < t.length ? t[i] : ''];
  }();
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _addPhoto() async {
    isInteractingWithSystem = true;
    setState(() => _busy = true);
    try {
      final room = 6 - _media.length;
      final picked = await ImagePicker().pickMultiImage(imageQuality: 85, limit: room < 2 ? null : room);
      for (final f in picked.take(room)) {
        final bytes = await f.readAsBytes();
        final key = await PhotoStore.uploadPublic(bytes: bytes, schoolId: widget.schoolId);
        String thumb = '';
        try {
          thumb = await PhotoStore.uploadPublic(bytes: bytes, schoolId: widget.schoolId, maxSide: 480);
        } catch (_) {}
        if (!mounted) return;
        setState(() {
          _media = [..._media, key];
          _thumbs = [..._thumbs, thumb];
        });
      }
    } on PhotoStoreException catch (e) {
      _snack(e.message);
    } catch (_) {
      _snack('Could not add the photo. Please try again.');
    } finally {
      isInteractingWithSystem = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_body.text.trim().isEmpty) {
      _snack('Please write something.');
      return;
    }
    setState(() => _busy = true);
    try {
      await _db.rpc('alumni_save_post', params: {
        'p_post_id': widget.post?['id'],
        'p_title': _title.text.trim(),
        'p_body': _body.text.trim(),
        'p_media': _media,
        'p_thumbs': _thumbs,
        'p_visibility': _visibility,
      });
      if (mounted) Navigator.pop(context, true);
      return;
    } catch (e) {
      _snack(_err(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        children: [
          Text(widget.post == null ? 'New post' : 'Edit post', style: TD.h(d, size: 20)),
          const SizedBox(height: 4),
          Text('Your school checks every post before it is shown.', style: TD.u(d, size: 12.5)),
          const SizedBox(height: 14),
          TextField(
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 150,
            decoration: const InputDecoration(labelText: 'Title (optional)'),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _body,
            textCapitalization: TextCapitalization.sentences,
            maxLines: 6,
            maxLength: 5000,
            decoration: const InputDecoration(labelText: 'What would you like to share?'),
          ),
          const SizedBox(height: 6),
          TSegmented(
            labels: const ['Public', 'School only'],
            index: _visibility == 'members' ? 1 : 0,
            onChanged: (i) => setState(() => _visibility = i == 0 ? 'public' : 'members'),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, m) in _media.indexed)
                Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image(
                        image: PhotoStore.image(_thumbs[i].isNotEmpty ? _thumbs[i] : m),
                        width: 72,
                        height: 72,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(width: 72, height: 72, color: TD.chip(d)),
                      ),
                    ),
                    Positioned(
                      right: 3,
                      top: 3,
                      child: TRoundButton(
                        icon: Icons.close_rounded,
                        size: 24,
                        background: Colors.black54,
                        color: Colors.white,
                        onTap: () => setState(() {
                          _media = [..._media]..removeAt(i);
                          _thumbs = [..._thumbs]..removeAt(i);
                        }),
                      ),
                    ),
                  ],
                ),
              if (_media.length < 6)
                Material(
                  color: TD.chip(d),
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    onTap: _busy ? null : _addPhoto,
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      width: 72,
                      height: 72,
                      child: Icon(Icons.add_photo_alternate_outlined, color: TD.ink(d)),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          TButton(
            widget.post == null ? 'Send for approval' : 'Save and send again',
            loading: _busy,
            onPressed: _busy ? null : _save,
          ),
        ],
      ),
    );
  }
}
