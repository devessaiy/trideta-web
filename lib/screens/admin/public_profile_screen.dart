import 'package:image_picker/image_picker.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/utils/input_kind.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/main.dart' show isInteractingWithSystem;
import 'package:trideta_v2/services/photo_store.dart';
import 'package:trideta_v2/widgets/trideta_ui_kit.dart';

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
  static const _accent = Color(0xFF1E3A8A);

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
        .select('id, title, body, media, visibility, created_at')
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
      builder: (_) => _PostEditor(schoolId: _schoolId!, post: post),
    );
    if (saved == true) {
      await _loadPosts();
      if (mounted) setState(() {});
    }
  }

  Future<void> _deletePost(Map<String, dynamic> post) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Remove this post?'),
        content: const Text('It will no longer be shown to anyone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _db.from('posts').update({'deleted_at': DateTime.now().toUtc().toIso8601String()}).eq('id', post['id']);
      await _loadPosts();
      if (mounted) setState(() {});
    } catch (_) {
      _snack('Could not remove the post. Please try again.');
    }
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final d = Theme.of(context).brightness == Brightness.dark;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: PUi.bg(d),
        appBar: AppBar(
          title: const Text('Public profile'),
          bottom: const TabBar(tabs: [Tab(text: 'School page'), Tab(text: 'News posts')]),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
                : TabBarView(children: [_profileTab(d), _postsTab(d)]),
      ),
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
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      ),
    );
  }

  Widget _profileTab(bool d) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        PCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _listed,
            onChanged: (v) => setState(() => _listed = v),
            title: const Text('Show my school publicly', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Guests can find your school, see this page and read your public posts. '
                'Students, staff, fees and results are never shown.'),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            CircleAvatar(
              radius: 28,
              backgroundColor: PUi.surfaceAlt(d),
              backgroundImage: PhotoStore.provider(_logoUrl),
              child: PhotoStore.isUsable(_logoUrl) ? null : const Icon(Icons.school),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text('The logo comes from your school profile.',
                  style: TextStyle(color: PUi.muted(d))),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _field(_name, 'School name', max: 120),
        _field(_tagline, 'Short tagline (e.g. "Excellence and character")', max: 160),
        _field(_description, 'About the school', lines: 5, max: 2000),
        TFieldPair(
          minFieldWidth: 160,
          gap: 12,
          first: _field(_town, 'Town / city', max: 80),
          second: _field(_state, 'State', max: 80),
        ),
        _field(_address, 'Address', max: 200),
        _field(_phone, 'Phone', max: 40, type: TextInputType.phone),
        _field(_email, 'Email', max: 120, type: TextInputType.emailAddress),
        _field(_website, 'Website', max: 200, type: TextInputType.url),
        const SizedBox(height: 8),
        Text('PHOTOS (${_photos.length}/6)', style: PUi.sectionLabel(d)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final p in _photos)
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image(image: PhotoStore.image(p), width: 96, height: 96, fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(width: 96, height: 96, color: PUi.surfaceAlt(d))),
                  ),
                  Positioned(
                    right: 0,
                    top: 0,
                    child: IconButton.filledTonal(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close, size: 16),
                      onPressed: () => setState(() => _photos = _photos.where((x) => x != p).toList()),
                    ),
                  ),
                ],
              ),
            if (_photos.length < 6)
              InkWell(
                onTap: _saving ? null : _addPhoto,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: PUi.border(d)),
                  ),
                  child: const Icon(Icons.add_a_photo_outlined),
                ),
              ),
          ],
        ),
        const SizedBox(height: 20),
        _chipEditor(d, 'CLASSES OFFERED', _levels, 20, (v) => setState(() => _levels = v)),
        const SizedBox(height: 16),
        _chipEditor(d, 'SUBJECTS', _subjects, 60, (v) => setState(() => _subjects = v)),
        const SizedBox(height: 24),
        FilledButton(
          style: PUi.filledPill(_accent),
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Save'),
        ),
        const SizedBox(height: 32),
      ],
    );
  }

  Widget _chipEditor(bool d, String label, List<String> items, int max, ValueChanged<List<String>> onChanged) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$label (${items.length}/$max)', style: PUi.sectionLabel(d)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final i in items)
              InputChip(label: Text(i), onDeleted: () => onChanged(items.where((x) => x != i).toList())),
            if (items.length < max)
              ActionChip(
                avatar: const Icon(Icons.add, size: 16),
                label: const Text('Add'),
                onPressed: () async {
                  final c = TextEditingController();
                  final v = await showDialog<String>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text('Add to ${label.toLowerCase()}'),
                      content: TextField(controller: c, autofocus: true, maxLength: 60, textCapitalization: TextCapitalization.sentences),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                        FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Add')),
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

  Widget _postsTab(bool d) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editPost(),
        icon: const Icon(Icons.edit_outlined),
        label: const Text('New post'),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await _loadPosts();
          if (mounted) setState(() {});
        },
        child: _posts.isEmpty
            ? ListView(children: const [
                PEmptyState(
                  title: 'No posts yet',
                  message: 'Share news, events and achievements. Public posts are shown to guests '
                      'when your school is listed; "members only" posts are for your staff and parents.',
                  accent: _accent,
                ),
              ])
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                itemCount: _posts.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (_, i) {
                  final p = _posts[i];
                  final media = List<String>.from(p['media'] ?? const []);
                  return PCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          PPill(
                            text: p['visibility'] == 'members' ? 'MEMBERS ONLY' : 'PUBLIC',
                            color: p['visibility'] == 'members' ? Colors.orange : Colors.green,
                          ),
                          const Spacer(),
                          Text(_date(p['created_at']), style: TextStyle(fontSize: 12, color: PUi.muted(d))),
                          PopupMenuButton<String>(
                            onSelected: (v) => v == 'edit' ? _editPost(p) : _deletePost(p),
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'edit', child: Text('Edit')),
                              PopupMenuItem(value: 'delete', child: Text('Remove')),
                            ],
                          ),
                        ]),
                        if ((p['title'] ?? '').toString().isNotEmpty)
                          Text(p['title'], style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                        const SizedBox(height: 4),
                        Text(p['body'] ?? '', maxLines: 4, overflow: TextOverflow.ellipsis),
                        if (media.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text('${media.length} photo${media.length == 1 ? '' : 's'}',
                              style: TextStyle(fontSize: 12, color: PUi.muted(d))),
                        ],
                      ],
                    ),
                  );
                },
              ),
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

class _PostEditor extends StatefulWidget {
  final String schoolId;
  final Map<String, dynamic>? post;
  const _PostEditor({required this.schoolId, this.post});

  @override
  State<_PostEditor> createState() => _PostEditorState();
}

class _PostEditorState extends State<_PostEditor> {
  final _db = Supabase.instance.client;
  late final _title = TextEditingController(text: widget.post?['title'] ?? '');
  late final _body = TextEditingController(text: widget.post?['body'] ?? '');
  late String _visibility = widget.post?['visibility'] ?? 'public';
  late List<String> _media = List<String>.from(widget.post?['media'] ?? const []);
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
      final f = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85);
      if (f != null) {
        final key = await PhotoStore.uploadPublic(bytes: await f.readAsBytes(), schoolId: widget.schoolId);
        _media = [..._media, key];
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
    final d = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        children: [
          Text(widget.post == null ? 'New post' : 'Edit post', style: PUi.title(d, size: 22)),
          const SizedBox(height: 16),
          TextField(
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 150,
            decoration: const InputDecoration(labelText: 'Title (optional)', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _body,
            textCapitalization: TextCapitalization.sentences,
            maxLines: 6,
            maxLength: 5000,
            decoration: const InputDecoration(labelText: 'What would you like to share?', border: OutlineInputBorder()),
          ),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'public', label: Text('Public'), icon: Icon(Icons.public)),
              ButtonSegment(value: 'members', label: Text('Members only'), icon: Icon(Icons.lock_outline)),
            ],
            selected: {_visibility},
            onSelectionChanged: (s) => setState(() => _visibility = s.first),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in _media)
                Stack(children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image(image: PhotoStore.image(m), width: 72, height: 72, fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(width: 72, height: 72, color: PUi.surfaceAlt(d))),
                  ),
                  Positioned(
                    right: -6,
                    top: -6,
                    child: IconButton(
                      icon: const Icon(Icons.cancel, size: 20),
                      onPressed: () => setState(() => _media = _media.where((x) => x != m).toList()),
                    ),
                  ),
                ]),
              if (_media.length < 6)
                OutlinedButton.icon(
                  onPressed: _busy ? null : _addPhoto,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: const Text('Photo'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: PUi.filledPill(const Color(0xFF1E3A8A)),
            onPressed: _busy ? null : _save,
            child: _busy
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text(widget.post == null ? 'Post' : 'Save'),
          ),
        ],
      ),
    );
  }
}
