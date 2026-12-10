import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/screens/social/school_feed_screen.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/social/post_widgets.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// Admin: graduates asking to join, alumni posts waiting for approval, and
/// the approved alumni (who can be paused). The database re-checks every
/// decision (review_alumni_account, review_post).

SupabaseClient get _db => Supabase.instance.client;

String _err(Object e) {
  if (e is PostgrestException && e.code == 'P0001') return e.message;
  return 'Could not reach the server. Check your connection and try again.';
}

/// Row for the admin menu; shows only while Social Space is on for the school.
class AdminAlumniRow extends StatefulWidget {
  const AdminAlumniRow({super.key});

  @override
  State<AdminAlumniRow> createState() => _AdminAlumniRowState();
}

class _AdminAlumniRowState extends State<AdminAlumniRow> {
  String? _schoolId;
  int _waiting = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final uid = _db.auth.currentUser?.id;
      if (uid == null) return;
      final active = await SocialAccess.schools();
      final profile = await _db.from('profiles').select('school_id').eq('id', uid).maybeSingle();
      final id = profile?['school_id']?.toString();
      if (id == null || !active.contains(id)) return;
      final reqs = await _db.from('alumni_accounts').select('id').eq('school_id', id).eq('status', 'pending');
      final posts = await _db
          .from('posts')
          .select('id')
          .eq('school_id', id)
          .eq('author_type', 'alumni')
          .eq('status', 'pending')
          .isFilter('deleted_at', null);
      if (mounted) {
        setState(() {
          _schoolId = id;
          _waiting = (reqs as List).length + (posts as List).length;
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_schoolId == null) return const SizedBox.shrink();
    return TGroup(
      children: [
        TRow(
          icon: Icons.school_rounded,
          title: 'Alumni',
          subtitle: _waiting == 0 ? 'Join requests and alumni posts' : '$_waiting waiting for you',
          chevron: true,
          onTap: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => AlumniAdminScreen(schoolId: _schoolId!)),
            );
            _load();
          },
        ),
      ],
    );
  }
}

class AlumniAdminScreen extends StatefulWidget {
  final String schoolId;
  const AlumniAdminScreen({super.key, required this.schoolId});

  @override
  State<AlumniAdminScreen> createState() => _AlumniAdminScreenState();
}

class _AlumniAdminScreenState extends State<AlumniAdminScreen> {
  int _tab = 0; // 0 requests, 1 posts, 2 alumni
  bool _loading = true;
  bool _failed = false;
  List<Map<String, dynamic>> _requests = [];
  List<Map<String, dynamic>> _posts = [];
  List<Map<String, dynamic>> _members = [];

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
      const accountCols =
          'id, full_name, email, status, requested_at, review_note, alumni(graduation_session, students(first_name, last_name, middle_name, admission_no, passport_url))';
      final results = await Future.wait([
        _db
            .from('alumni_accounts')
            .select(accountCols)
            .eq('school_id', widget.schoolId)
            .eq('status', 'pending')
            .order('requested_at'),
        _db
            .from('posts')
            .select('id, title, body, media, media_thumbs, visibility, author_type, author_name, created_at')
            .eq('school_id', widget.schoolId)
            .eq('author_type', 'alumni')
            .eq('status', 'pending')
            .isFilter('deleted_at', null)
            .order('created_at'),
        _db
            .from('alumni_accounts')
            .select(accountCols)
            .eq('school_id', widget.schoolId)
            .inFilter('status', ['approved', 'suspended'])
            .order('full_name')
            .limit(500),
      ]);
      if (!mounted) return;
      setState(() {
        _requests = List<Map<String, dynamic>>.from(results[0]);
        _posts = List<Map<String, dynamic>>.from(results[1]);
        _members = List<Map<String, dynamic>>.from(results[2]);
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

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<String?> _askNote(String title, String hint) async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          maxLength: 300,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: hint),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm')),
        ],
      ),
    );
    final text = c.text.trim();
    c.dispose();
    return ok == true ? text : null;
  }

  Future<void> _reviewAccount(Map<String, dynamic> a, bool approve) async {
    String? note;
    if (!approve) {
      note = await _askNote(
        a['status'] == 'approved' ? 'Pause this alumni account?' : 'Turn down this request?',
        'Reason (optional, they will see it)',
      );
      if (note == null) return;
    }
    try {
      await _db.rpc('review_alumni_account', params: {'p_id': a['id'], 'p_approve': approve, 'p_note': note});
      _snack(approve ? '${a['full_name']} can now log in.' : 'Done.');
      _load();
    } catch (e) {
      _snack(_err(e));
    }
  }

  Future<void> _reviewPost(Map<String, dynamic> p) async {
    final result = await showTSheet<({bool approve, String visibility, bool forStudents})>(
      context,
      builder: (_) => _PostDecision(post: p),
    );
    if (result == null) return;
    String? note;
    if (!result.approve) {
      note = await _askNote('Turn down this post?', 'Reason (optional, the author will see it)');
      if (note == null) return;
    }
    try {
      await _db.rpc('review_post', params: {
        'p_post_id': p['id'],
        'p_approve': result.approve,
        'p_note': note,
        'p_visibility': result.visibility,
        'p_for_students': result.forStudents,
      });
      _snack(result.approve ? 'Post approved. It is in the feed now.' : 'Post turned down.');
      _load();
    } catch (e) {
      _snack(_err(e));
    }
  }

  Widget _person(Map<String, dynamic> a, {required List<Widget> actions}) {
    final d = TD.dark(context);
    final al = (a['alumni'] as Map?) ?? const {};
    final st = (al['students'] as Map?) ?? const {};
    final recordName = [st['first_name'], st['middle_name'], st['last_name']]
        .where((x) => (x ?? '').toString().trim().isNotEmpty)
        .join(' ');
    final photo = PhotoStore.provider(st['passport_url']?.toString());
    return TCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: TD.chip(d),
                foregroundImage: photo,
                child: Icon(Icons.person_outline_rounded, color: TD.muted(d)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text((a['full_name'] ?? '').toString(), style: TD.t(d)),
                    Text((a['email'] ?? '').toString(), style: TD.u(d, size: 12.5)),
                  ],
                ),
              ),
              if (a['status'] == 'suspended') const TTag('Paused', tone: TTone.warning),
            ],
          ),
          const SizedBox(height: 10),
          TInfoRow('School record', recordName.isEmpty ? '—' : recordName),
          TInfoRow('Admission no.', (st['admission_no'] ?? '—').toString()),
          TInfoRow('Graduated', (al['graduation_session'] ?? '—').toString()),
          if (a['status'] == 'pending') TInfoRow('Asked', postDate(a['requested_at'])),
          const SizedBox(height: 10),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: actions),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> content;
    if (_loading && _requests.isEmpty && _posts.isEmpty && _members.isEmpty) {
      content = [const TLoading()];
    } else if (_failed) {
      content = [
        TEmpty(icon: Icons.wifi_off_rounded, title: 'Could not load', message: 'Pull down to try again.'),
      ];
    } else if (_tab == 0) {
      content = _requests.isEmpty
          ? [
              const TEmpty(
                icon: Icons.how_to_reg_outlined,
                title: 'No requests',
                message: 'Graduates ask to join with their admission number. Compare the name they typed with the school record before you approve.',
              ),
            ]
          : [
              const TNotice(
                'Only approve people you recognise. The name they typed is at the top; the school record is below it.',
                tone: TTone.info,
              ),
              for (final a in _requests)
                _person(a, actions: [
                  TPill('Turn down', onTap: () => _reviewAccount(a, false)),
                  const SizedBox(width: 8),
                  TPill('Approve', onTap: () => _reviewAccount(a, true)),
                ]),
            ];
    } else if (_tab == 1) {
      content = _posts.isEmpty
          ? [
              const TEmpty(
                icon: Icons.fact_check_outlined,
                title: 'Nothing to approve',
                message: 'Posts from your alumni wait here until you approve them.',
              ),
            ]
          : [
              for (final p in _posts)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _PendingPostPreview(post: p),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: TButton('Review this post', icon: Icons.fact_check_rounded, onPressed: () => _reviewPost(p)),
                    ),
                  ],
                ),
            ];
    } else {
      content = _members.isEmpty
          ? [const TEmpty(icon: Icons.groups_outlined, title: 'No alumni yet')]
          : [
              for (final a in _members)
                _person(a, actions: [
                  if (a['status'] == 'approved')
                    TPill('Pause', onTap: () => _reviewAccount(a, false))
                  else
                    TPill('Restore', onTap: () => _reviewAccount(a, true)),
                ]),
            ];
    }

    return TPage(
      title: 'Alumni',
      onRefresh: _load,
      children: [
        TSegmented(
          labels: [
            'Requests${_requests.isEmpty ? '' : ' (${_requests.length})'}',
            'Posts${_posts.isEmpty ? '' : ' (${_posts.length})'}',
            'Alumni',
          ],
          index: _tab,
          onChanged: (i) => setState(() => _tab = i),
        ),
        const SizedBox(height: 14),
        ...content,
      ],
    );
  }
}

/// The post as it will look in the feed (no like button yet).
class _PendingPostPreview extends StatelessWidget {
  final Map<String, dynamic> post;
  const _PendingPostPreview({required this.post});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final p = post;
    return TCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text((p['author_name'] ?? 'A graduate').toString(), style: TD.t(d)),
              ),
              TTag(p['visibility'] == 'members' ? 'School only' : 'Public', icon: Icons.visibility_outlined),
            ],
          ),
          Text(postDate(p['created_at']), style: TD.u(d, size: 12)),
          const SizedBox(height: 8),
          if ((p['title'] ?? '').toString().isNotEmpty) Text(p['title'], style: TD.h(d, size: 16)),
          Text((p['body'] ?? '').toString(), style: TextStyle(color: TD.ink(d), height: 1.45)),
          if ((p['media'] as List?)?.isNotEmpty ?? false) ...[
            const SizedBox(height: 10),
            PostCollage(
              media: List<String>.from(p['media']),
              thumbs: List<String>.from(p['media_thumbs'] ?? const []),
              public: false,
            ),
          ],
        ],
      ),
    );
  }
}

class _PostDecision extends StatefulWidget {
  final Map<String, dynamic> post;
  const _PostDecision({required this.post});

  @override
  State<_PostDecision> createState() => _PostDecisionState();
}

class _PostDecisionState extends State<_PostDecision> {
  late String _visibility = widget.post['visibility'] ?? 'public';
  bool _forStudents = false;

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Review post', style: TD.h(d, size: 20)),
          const SizedBox(height: 4),
          Text('Choose who sees it if you approve.', style: TD.u(d, size: 13)),
          const SizedBox(height: 14),
          TSegmented(
            labels: const ['Public', 'Members only'],
            index: _visibility == 'members' ? 1 : 0,
            onChanged: (i) => setState(() => _visibility = i == 0 ? 'public' : 'members'),
          ),
          const SizedBox(height: 6),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _forStudents,
            onChanged: (v) => setState(() => _forStudents = v),
            title: Text('Show to students', style: TD.t(d).copyWith(fontSize: 15)),
            subtitle: Text('Students see it in their own feed on their parent\'s app.', style: TD.u(d, size: 12.5)),
          ),
          const SizedBox(height: 14),
          TButton(
            'Approve',
            icon: Icons.check_rounded,
            onPressed: () => Navigator.pop(context, (approve: true, visibility: _visibility, forStudents: _forStudents)),
          ),
          const SizedBox(height: 10),
          TButton(
            'Turn down',
            secondary: true,
            onPressed: () => Navigator.pop(context, (approve: false, visibility: _visibility, forStudents: false)),
          ),
        ],
      ),
    );
  }
}
