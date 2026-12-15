import 'package:image_picker/image_picker.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/utils/input_kind.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/main.dart' show isInteractingWithSystem;
import 'package:trideta_v2/services/photo_store.dart';
import 'package:trideta_v2/theme/t.dart';

/// School admin: the school's public page (what guests see in "Find a
/// school") and its news posts. Nothing shows to guests until "Show my
/// school publicly" is switched on.
class PublicProfileScreen extends StatefulWidget {
  const PublicProfileScreen({super.key});

  @override
  State<PublicProfileScreen> createState() => _PublicProfileScreenState();
}

class _PublicProfileScreenState extends State<PublicProfileScreen> {
  final _db = Supabase.instance.client;

  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _schoolId;
  String? _logoUrl;

  bool _listed = false;
  final _name = TextEditingController();
  final _tagline = TextEditingController();
  final _description = TextEditingController();
  final _town = TextEditingController();
  final _state = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _website = TextEditingController();
  List<String> _photos = [];
  List<String> _levels = [];
  List<String> _subjects = [];

  List<Map<String, dynamic>> _posts = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_name, _tagline, _description, _town, _state, _address, _phone, _email, _website]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final uid = _db.auth.currentUser?.id;
      if (uid == null) throw 'Please sign in again.';
      final profile = await _db.from('profiles').select('school_id').eq('id', uid).single();
      _schoolId = profile['school_id']?.toString();
      if (_schoolId == null) throw 'No school found for this account.';

      final school = await _db
          .from('schools')
          .select('name, address, contact_email, contact_phone, logo_url, active_classes, compulsory_subjects, optional_subjects')
          .eq('id', _schoolId!)
          .single();
      final dir = await _db.from('school_directory').select().eq('school_id', _schoolId!).maybeSingle();

      _logoUrl = school['logo_url']?.toString();
      if (dir != null) {
        _listed = dir['listed'] == true;
        _name.text = dir['display_name'] ?? '';
        _tagline.text = dir['tagline'] ?? '';
        _description.text = dir['description'] ?? '';
        _town.text = dir['town'] ?? '';
        _state.text = dir['state'] ?? '';
        _address.text = dir['address'] ?? '';
        _phone.text = dir['contact_phone'] ?? '';
        _email.text = dir['contact_email'] ?? '';
        _website.text = dir['website'] ?? '';
        _photos = List<String>.from(dir['photos'] ?? const []);
        _levels = List<String>.from(dir['levels'] ?? const []);
        _subjects = List<String>.from(dir['subjects'] ?? const []);
      } else {
        // First time: start from what the school already has.
        _name.text = school['name'] ?? '';
        _address.text = school['address'] ?? '';
        _phone.text = school['contact_phone'] ?? '';
        _email.text = school['contact_email'] ?? '';
        _levels = List<String>.from(school['active_classes'] ?? const []).take(20).toList();
        _subjects = {
          ...List<String>.from(school['compulsory_subjects'] ?? const []),
          ...List<String>.from(school['optional_subjects'] ?? const []),
        }.take(60).toList();
      }
      await _loadPosts();
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadPosts() async {
    final rows = await _db
        .from('posts')
        .select('id, title, body, media, media_thumbs, visibility, for_students, like_count, created_at')
        .eq('school_id', _schoolId!)
        .eq('author_type', 'school')
        .isFilter('deleted_at', null)
        .order('created_at', ascending: false)
        .limit(50);
    _posts = List<Map<String, dynamic>>.from(rows);
  }

  String? _clean(TextEditingController c) {
    final v = c.text.trim();
    return v.isEmpty ? null : v;
  }

  Future<void> _save() async {
    if (_name.text.trim().length < 2) {
      _snack('Please enter the school name.');
      return;
    }
    setState(() => _saving = true);
    try {
      await _db.from('school_directory').upsert({
        'school_id': _schoolId,
        'listed': _listed,
        'display_name': _name.text.trim(),
        'tagline': _clean(_tagline),
        'description': _clean(_description),
        'town': _clean(_town),
        'state': _clean(_state),
        'address': _clean(_address),
        'contact_phone': _clean(_phone),
        'contact_email': _clean(_email),
        'website': _clean(_website),
        'logo_url': PhotoStore.isUsable(_logoUrl) ? _logoUrl : null,
        'photos': _photos,
        'levels': _levels,
        'subjects': _subjects,
      });
      _snack(_listed ? 'Saved. Your school is visible to guests.' : 'Saved. Your school is hidden from guests.');
    } on PostgrestException catch (e) {
      _snack(e.code == '42501'
          ? 'Your school cannot make changes right now (check its subscription or verification).'
          : 'Could not save: ${e.message}');
    } catch (e) {
      _snack('Could not save. Please try again.');
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<String?> _pickAndUpload() async {
    isInteractingWithSystem = true;
    try {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85);
      if (f == null) return null;
      final bytes = await f.readAsBytes();
      return await PhotoStore.uploadPublic(bytes: bytes, schoolId: _schoolId!);
    } on PhotoStoreException catch (e) {
      _snack(e.message);
    } catch (_) {
      _snack('Could not add the photo. Please try again.');
    } finally {
      isInteractingWithSystem = false;
    }
    return null;
  }

  Future<void> _addPhoto() async {
    if (_photos.length >= 6) return;
    setState(() => _saving = true);
    final key = await _pickAndUpload();
    if (mounted) {
      setState(() {
        if (key != null) _photos = [..._photos, key];
        _saving = false;
      });
      if (key != null) _snack('Photo added. Press Save to keep it.');
    }
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  // ------------------------------------------------------------------ posts

  Future<void> _editPost([Map<String, dynamic>? post]) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => SchoolPostEditor(schoolId: _schoolId!, post: post, toWebsite: true),
    );
    if (saved == true) {
      await _loadPosts();
      if (mounted) setState(() {});
    }
  }

  Future<void> _deletePost(Map<String, dynamic> post) async {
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
      await _loadPosts();
      if (mounted) setState(() {});
    } catch (_) {
      _snack('Could not remove the post. Please try again.');
    }
  }

  // ------------------------------------------------------------------ build

  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    if (_loading) return const TLoading(title: 'Public page');
    return TPage(
      title: 'Public page',
      trailing: _tab == 1 ? TRoundButton(icon: Icons.edit_outlined, tooltip: 'New post', onTap: () => _editPost()) : null,
      onRefresh: () async {
        await _loadPosts();
        if (mounted) setState(() {});
      },
      children: [
        TMaxWidth(
          maxWidth: 680,
          child: _error != null
              ? TEmpty(icon: Icons.cloud_off_rounded, title: 'Could not load', message: _error)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TSegmented(labels: const ['School page', 'News posts'], index: _tab, onChanged: (i) => setState(() => _tab = i)),
                    const SizedBox(height: 14),
                    if (_tab == 0) ..._profileTab(d) else ..._postsTab(d),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _field(TextEditingController c, String label, {int lines = 1, int? max, TextInputType? type}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: c,
        maxLines: lines,
        maxLength: max,
        keyboardType: type ?? InputKind.keyboard(label, maxLines: lines),
        textCapitalization: InputKind.caps(label, maxLines: lines),
        decoration: InputDecoration(labelText: label),
      ),
    );
  }

  List<Widget> _profileTab(bool d) {
    return [
      TCard(
        color: _listed ? TD.mint(d) : TD.card(d),
        child: Row(
          children: [
            const TChip(icon: Icons.public_rounded, size: 44),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Show my school publicly', style: TD.t(d).copyWith(fontSize: 15.5)),
                  const SizedBox(height: 2),
                  Text(
                    'Guests can find your school, see this page and read public posts. Students, staff, fees and results are never shown.',
                    style: TD.u(d, size: 12.5),
                  ),
                ],
              ),
            ),
            Switch(value: _listed, onChanged: (v) => setState(() => _listed = v)),
          ],
        ),
      ),
      TCard(
        child: Row(
          children: [
            TAvatar(imageUrl: _logoUrl, name: _name.text.isEmpty ? 'S' : _name.text, size: 52),
            const SizedBox(width: 12),
            Expanded(child: Text('The logo comes from your school profile.', style: TD.u(d, size: 13.5))),
          ],
        ),
      ),
      const TLabel('About'),
      _field(_name, 'School name', max: 120),
      _field(_tagline, 'Short tagline (e.g. "Excellence and character")', max: 160),
      _field(_description, 'About the school', lines: 5, max: 2000),
      const TLabel('Contact'),
      TFieldPair(
        minFieldWidth: 160,
        first: _field(_town, 'Town / city', max: 80),
        second: _field(_state, 'State', max: 80),
      ),
      _field(_address, 'Address', max: 200),
      _field(_phone, 'Phone', max: 40, type: TextInputType.phone),
      _field(_email, 'Email', max: 120, type: TextInputType.emailAddress),
      _field(_website, 'Website', max: 200, type: TextInputType.url),
      TLabel('Photos · ${_photos.length} of 6'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final p in _photos)
            Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Image(
                    image: PhotoStore.image(p),
                    width: 96,
                    height: 96,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(width: 96, height: 96, color: TD.chip(d)),
                  ),
                ),
                Positioned(
                  right: 4,
                  top: 4,
                  child: TRoundButton(
                    icon: Icons.close_rounded,
                    size: 28,
                    background: Colors.black54,
                    color: Colors.white,
                    onTap: () => setState(() => _photos = _photos.where((x) => x != p).toList()),
                  ),
                ),
              ],
            ),
          if (_photos.length < 6)
            Material(
              color: TD.card(d),
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                onTap: _saving ? null : _addPhoto,
                borderRadius: BorderRadius.circular(18),
                child: SizedBox(width: 96, height: 96, child: Icon(Icons.add_a_photo_outlined, color: TD.ink(d))),
              ),
            ),
        ],
      ),
      _chipEditor(d, 'Classes offered', _levels, 20, (v) => setState(() => _levels = v)),
      _chipEditor(d, 'Subjects', _subjects, 60, (v) => setState(() => _subjects = v)),
      const SizedBox(height: 20),
      TButton('Save', icon: Icons.check_rounded, loading: _saving, onPressed: _saving ? null : _save),
      const SizedBox(height: 24),
    ];
  }

  Widget _chipEditor(bool d, String label, List<String> items, int max, ValueChanged<List<String>> onChanged) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TLabel('$label · ${items.length} of $max'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final i in items)
              TPill(
                i,
                small: true,
                leading: Icon(Icons.close_rounded, size: 14, color: TD.ink(d)),
                onTap: () => onChanged(items.where((x) => x != i).toList()),
              ),
            if (items.length < max)
              TPill(
                'Add',
                small: true,
                background: TD.ink(d),
                color: TD.onInk(d),
                leading: Icon(Icons.add_rounded, size: 15, color: TD.onInk(d)),
                onTap: () async {
                  final c = TextEditingController();
                  final v = await showDialog<String>(
                    context: context,
                    builder: (ctx) => TDialog(
                      icon: Icons.add_rounded,
                      title: 'Add to ${label.toLowerCase()}',
                      content: TextField(controller: c, autofocus: true, maxLength: 60, textCapitalization: TextCapitalization.sentences),
                      actions: [
                        Expanded(child: TButton('Cancel', secondary: true, height: 52, onPressed: () => Navigator.pop(ctx))),
                        const SizedBox(width: 10),
                        Expanded(child: TButton('Add', height: 52, onPressed: () => Navigator.pop(ctx, c.text.trim()))),
                      ],
                    ),
                  );
                  if (v != null && v.isNotEmpty && !items.contains(v)) onChanged([...items, v]);
                },
              ),
          ],
        ),
      ],
    );
  }

  List<Widget> _postsTab(bool d) {
    return [
      TCard(
        color: TD.yellow(d),
        icon: Icons.edit_outlined,
        title: 'Write a post',
        subtitle: 'News, events and achievements',
        trailing: const TPill('New'),
        onTap: () => _editPost(),
      ),
      if (_posts.isEmpty)
        const TEmpty(
          icon: Icons.campaign_outlined,
          title: 'No posts yet',
          message: 'Public posts show to guests when your school is listed. Members-only posts are for your staff and parents.',
        )
      else
        for (final p in _posts)
          TCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    p['visibility'] == 'members'
                        ? const TTag('App only', tone: TTone.warning, icon: Icons.lock_outline_rounded)
                        : const TTag('On website', tone: TTone.success, icon: Icons.public_rounded),
                    if (p['for_students'] == true) ...[
                      const SizedBox(width: 6),
                      const TTag('Students', icon: Icons.school_outlined),
                    ],
                    const Spacer(),
                    Text(_date(p['created_at']), style: TD.u(d, size: 12)),
                    PopupMenuButton<String>(
                      icon: Icon(Icons.more_horiz_rounded, color: TD.muted(d)),
                      onSelected: (v) => v == 'edit' ? _editPost(p) : _deletePost(p),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'edit', child: Text('Edit')),
                        PopupMenuItem(value: 'delete', child: Text('Remove')),
                      ],
                    ),
                  ],
                ),
                if ((p['title'] ?? '').toString().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(p['title'], style: TD.t(d).copyWith(fontSize: 16)),
                ],
                const SizedBox(height: 4),
                Text(p['body'] ?? '', maxLines: 4, overflow: TextOverflow.ellipsis, style: TextStyle(color: TD.ink(d), height: 1.4)),
                if (List<String>.from(p['media'] ?? const []).isNotEmpty) ...[
                  const SizedBox(height: 8),
                  TTag('${(p['media'] as List).length} photo${(p['media'] as List).length == 1 ? '' : 's'}', icon: Icons.photo_outlined),
                ],
                if (((p['like_count'] as num?) ?? 0) > 0) ...[
                  const SizedBox(height: 6),
                  TTag('${p['like_count']} like${p['like_count'] == 1 ? '' : 's'}', icon: Icons.favorite_rounded),
                ],
              ],
            ),
          ),
    ];
  }
}

String _date(dynamic v) {
  final t = DateTime.tryParse(v?.toString() ?? '')?.toLocal();
  if (t == null) return '';
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${t.day} ${m[t.month - 1]} ${t.year}';
}

/// Opens the school post editor (new post when [post] is null). True when saved.
/// [toWebsite] is the starting value of "Also post to website" for a new post.
Future<bool> openSchoolPostEditor(
  BuildContext context, {
  required String schoolId,
  Map<String, dynamic>? post,
  bool toWebsite = false,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => SchoolPostEditor(schoolId: schoolId, post: post, toWebsite: toWebsite),
  );
  return saved == true;
}

/// True when the signed-in user is a school admin (role "Admin").
Future<bool> isSchoolAdmin() async {
  final db = Supabase.instance.client;
  final uid = db.auth.currentUser?.id;
  if (uid == null) return false;
  final row = await db.from('profiles').select('role').eq('id', uid).maybeSingle();
  return (row?['role'] ?? '').toString().toLowerCase() == 'admin';
}

/// The Social Space composer. A post is always shown in the app to the
/// school's members; school admins can also put it on the school website
/// (posts.visibility = 'public', shown on the public page once "Show my
/// school publicly" is on).
class SchoolPostEditor extends StatefulWidget {
  final String schoolId;
  final Map<String, dynamic>? post;
  final bool toWebsite;
  const SchoolPostEditor({super.key, required this.schoolId, this.post, this.toWebsite = false});

  @override
  State<SchoolPostEditor> createState() => SchoolPostEditorState();
}

class SchoolPostEditorState extends State<SchoolPostEditor> {
  final _db = Supabase.instance.client;
  late final _title = TextEditingController(text: widget.post?['title'] ?? '');
  late final _body = TextEditingController(text: widget.post?['body'] ?? '');
  late bool _toWebsite = widget.post == null ? widget.toWebsite : widget.post!['visibility'] == 'public';
  // Null until the role check is back; the website switch shows only for admins.
  bool? _isAdmin;
  bool _listed = true;

  @override
  void initState() {
    super.initState();
    _checkAccess();
  }

  Future<void> _checkAccess() async {
    try {
      final admin = await isSchoolAdmin();
      final dir = await _db.from('school_directory').select('listed').eq('school_id', widget.schoolId).maybeSingle();
      if (mounted) {
        setState(() {
          _isAdmin = admin;
          _listed = dir?['listed'] == true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isAdmin = false);
    }
  }

  /// Only an admin's choice changes where the post shows; otherwise keep it.
  String get _visibility => _isAdmin == true
      ? (_toWebsite ? 'public' : 'members')
      : (widget.post?['visibility']?.toString() ?? 'members');
  late List<String> _media = List<String>.from(widget.post?['media'] ?? const []);
  // Small previews for the feed collage, one per photo ('' for older posts).
  late List<String> _thumbs = _alignedThumbs();
  late bool _forStudents = widget.post?['for_students'] == true;

  List<String> _alignedThumbs() {
    final t = List<String>.from(widget.post?['media_thumbs'] ?? const []);
    return [for (var i = 0; i < _media.length; i++) i < t.length ? t[i] : ''];
  }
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
        // The full photo (opens when tapped) and a small preview for the feed.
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
    final row = {
      'title': _title.text.trim().isEmpty ? null : _title.text.trim(),
      'body': _body.text.trim(),
      'visibility': _visibility,
      'media': _media,
      'media_thumbs': _thumbs,
      'for_students': _forStudents,
    };
    try {
      if (widget.post == null) {
        await _db.from('posts').insert({
          ...row,
          'school_id': widget.schoolId,
          'author_type': 'school',
          'author_id': _db.auth.currentUser!.id,
        });
      } else {
        await _db.from('posts').update(row).eq('id', widget.post!['id']);
      }
      if (mounted) Navigator.pop(context, true);
    } on PostgrestException catch (e) {
      _snack(e.code == '42501'
          ? 'Your school cannot post right now (check its subscription or verification).'
          : 'Could not save: ${e.message}');
    } catch (_) {
      _snack('Could not save. Please try again.');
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
          if (_isAdmin == true) ...[
            SwitchListTile.adaptive(
              key: const ValueKey('post-to-website'),
              contentPadding: EdgeInsets.zero,
              value: _toWebsite,
              onChanged: (v) => setState(() => _toWebsite = v),
              secondary: TChip(icon: Icons.public_rounded, size: 40, background: TD.mint(d)),
              title: Text('Also post to website', style: TD.t(d).copyWith(fontSize: 15)),
              subtitle: Text(
                _toWebsite
                    ? 'Visitors see it on your school\x27s public page too.'
                    : 'Only your school\x27s members see it in the app.',
                style: TD.u(d, size: 12.5),
              ),
            ),
            if (_toWebsite && !_listed)
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: TNotice(
                  'Your public page is hidden. Turn on "Show my school publicly" in Public page so visitors can see website posts.',
                  tone: TTone.warning,
                ),
              ),
          ],
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _forStudents,
            onChanged: (v) => setState(() => _forStudents = v),
            title: Text('Show to students', style: TD.t(d).copyWith(fontSize: 15)),
            subtitle: Text('Students see it in their own feed on their parent\x27s app.', style: TD.u(d, size: 12.5)),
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
                    child: SizedBox(width: 72, height: 72, child: Icon(Icons.add_photo_alternate_outlined, color: TD.ink(d))),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          TButton(widget.post == null ? 'Post' : 'Save', icon: Icons.send_rounded, loading: _busy, onPressed: _busy ? null : _save),
        ],
      ),
    );
  }
}
