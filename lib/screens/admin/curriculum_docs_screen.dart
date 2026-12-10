import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/services/docs_storage.dart';
import 'package:trideta_v2/utils/resilient_request.dart';
import 'package:trideta_v2/widgets/docs_widgets.dart';

/// The school admin sends the syllabus and the scheme of work (PDF) to the
/// teachers of each subject and class.
class CurriculumDocsScreen extends StatefulWidget {
  const CurriculumDocsScreen({super.key});

  @override
  State<CurriculumDocsScreen> createState() => _CurriculumDocsScreenState();
}

class _CurriculumDocsScreenState extends State<CurriculumDocsScreen> {
  final _supabase = Supabase.instance.client;
  bool _loading = true;
  String? _schoolId;
  String _session = '';
  String _term = '';
  List<Map<String, dynamic>> _classes = [];
  List<Map<String, dynamic>> _docs = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;
      final profile = await retryRead(
        () async => await _supabase
            .from('profiles')
            .select('school_id')
            .eq('id', user.id)
            .single(),
      );
      final schoolId = profile['school_id'] as String;
      final school = await retryRead(
        () async => await _supabase
            .from('schools')
            .select('current_session, current_term')
            .eq('id', schoolId)
            .single(),
      );
      final classes = await retryRead(
        () async => await _supabase
            .from('classes')
            .select('id, name')
            .eq('school_id', schoolId)
            .order('list_order'),
      );
      final docs = await retryRead(
        () async => await _supabase
            .from('curriculum_docs')
            .select(
              'id, class_name, subject_name, kind, session, term, title, file_size, created_at',
            )
            .eq('school_id', schoolId)
            .order('class_name')
            .order('subject_name')
            .order('created_at', ascending: false),
      );
      if (!mounted) return;
      setState(() {
        _schoolId = schoolId;
        _session = (school['current_session'] ?? '').toString();
        _term = (school['current_term'] ?? '').toString();
        _classes = List<Map<String, dynamic>>.from(classes);
        _docs = List<Map<String, dynamic>>.from(docs);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showDocSnack(context, friendlyDocError(e), error: true);
      }
    }
  }

  Future<void> _open(Map<String, dynamic> doc) async {
    try {
      await DocsStorage.open('curriculum_docs', doc['id'] as String);
    } catch (e) {
      if (mounted) showDocSnack(context, friendlyDocError(e), error: true);
    }
  }

  Future<void> _remove(Map<String, dynamic> doc) async {
    final ok = await showTConfirm(
      context,
      icon: Icons.delete_outline_rounded,
      title: 'Remove this document?',
      message: 'Teachers will no longer see it. You can send a new one at any time.',
      confirmLabel: 'Remove',
      cancelLabel: 'Back',
      danger: true,
    );
    if (!ok) return;
    try {
      await retryIdempotent(
        () async => await _supabase
            .from('curriculum_docs')
            .update({'deleted_at': DateTime.now().toUtc().toIso8601String()})
            .eq('id', doc['id'] as String),
      );
      await _load();
    } catch (e) {
      if (mounted) showDocSnack(context, friendlyDocError(e), error: true);
    }
  }

  Future<void> _issue() async {
    if (_schoolId == null) return;
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _IssueDocSheet(
        schoolId: _schoolId!,
        session: _session,
        term: _term,
        classes: _classes,
      ),
    );
    if (created == true) {
      if (mounted) showDocSnack(context, 'Sent to the teachers of that subject.');
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = TD.dark(context);
    if (_loading) return const TLoading(title: "Curriculum");

    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final d in _docs) {
      if (d['deleted_at'] != null) continue;
      grouped.putIfAbsent(d['class_name'].toString(), () => []).add(d);
    }

    return TPage(
      title: "Curriculum",
      onRefresh: _load,
      trailing: TRoundButton(icon: Icons.upload_file_rounded, tooltip: "Send document", onTap: _issue),
      children: [
        TMaxWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TCard(
                color: TD.yellow(isDark),
                icon: Icons.upload_file_rounded,
                title: "Send a document",
                subtitle: "Syllabus or scheme of work for a subject's teachers",
                trailing: const TPill("Send"),
                onTap: _issue,
              ),
              if (grouped.isEmpty)
                const TEmpty(
                  icon: Icons.menu_book_rounded,
                  title: "No documents yet",
                  message: "Send a syllabus or scheme of work, and the teachers of that subject can download it.",
                )
              else
                for (final entry in grouped.entries) ...[
                  TLabel(entry.key),
                  TGroup(
                    children: [
                      for (final d in entry.value)
                        TRow(
                          leading: TChip(icon: Icons.picture_as_pdf_rounded, size: 44, background: TD.red(isDark)),
                          title: d['title'].toString(),
                          subtitle:
                              '${d['subject_name']} · ${kindLabel(d['kind'].toString())} · ${d['session']}${d['term'] != null ? ' · ${d['term']}' : ''}\nSent ${formatShortDate(d['created_at'])}',
                          onTap: () => _open(d),
                          trailing: PopupMenuButton<String>(
                            icon: Icon(Icons.more_horiz_rounded, color: TD.muted(isDark)),
                            onSelected: (v) => v == 'open' ? _open(d) : _remove(d),
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'open', child: Text('Open')),
                              PopupMenuItem(value: 'remove', child: Text('Remove')),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
            ],
          ),
        ),
      ],
    );
  }
}

class _IssueDocSheet extends StatefulWidget {
  final String schoolId;
  final String session;
  final String term;
  final List<Map<String, dynamic>> classes;
  const _IssueDocSheet({
    required this.schoolId,
    required this.session,
    required this.term,
    required this.classes,
  });

  @override
  State<_IssueDocSheet> createState() => _IssueDocSheetState();
}

class _IssueDocSheetState extends State<_IssueDocSheet> {
  final _supabase = Supabase.instance.client;
  final _titleController = TextEditingController();
  String _kind = 'syllabus';
  String? _classId;
  String? _className;
  List<String> _subjects = [];
  String? _subject;
  PickedPdf? _pdf;
  bool _busy = false;
  bool _loadingSubjects = false;

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  void _autoTitle() {
    if (_subject != null && _className != null) {
      _titleController.text = '$_subject ${kindLabel(_kind)} - $_className';
    }
  }

  Future<void> _onClassChanged(String? id) async {
    if (id == null) return;
    final cls = widget.classes.firstWhere((c) => c['id'] == id);
    setState(() {
      _classId = id;
      _className = cls['name'].toString();
      _subjects = [];
      _subject = null;
      _loadingSubjects = true;
    });
    try {
      final rows = await retryRead(
        () async => await _supabase
            .from('class_subjects')
            .select('subject_name')
            .eq('school_id', widget.schoolId)
            .eq('class_id', id)
            .order('subject_name'),
      );
      if (!mounted) return;
      setState(() {
        _subjects = rows.map((r) => r['subject_name'].toString()).toList();
        _loadingSubjects = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loadingSubjects = false);
        showDocSnack(context, friendlyDocError(e), error: true);
      }
    }
  }

  Future<void> _pick() async {
    try {
      final p = await DocsStorage.pickPdf(maxBytes: DocsStorage.maxCurriculumBytes);
      if (p != null && mounted) setState(() => _pdf = p);
    } catch (e) {
      if (mounted) showDocSnack(context, friendlyDocError(e), error: true);
    }
  }

  Future<void> _send() async {
    if (_className == null || _subject == null || _pdf == null || _titleController.text.trim().isEmpty) {
      showDocSnack(context, 'Choose the class, the subject and a PDF file first.', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final docId = newRequestId();
      final uploaded = await DocsStorage.upload(
        table: 'curriculum_docs',
        docId: docId,
        schoolId: widget.schoolId,
        bytes: _pdf!.bytes,
      );
      await retryIdempotent(
        () async => await _supabase.from('curriculum_docs').insert({
          'id': docId,
          'school_id': widget.schoolId,
          'class_name': _className,
          'subject_name': _subject,
          'kind': _kind,
          'session': widget.session,
          'term': _kind == 'scheme' ? widget.term : null,
          'title': _titleController.text.trim(),
          'file_key': uploaded.fileKey,
          'file_size': uploaded.fileSize,
        }),
        maxAttempts: 2,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showDocSnack(context, friendlyDocError(e), error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Send a document', style: TD.h(d, size: 20)),
            const SizedBox(height: 4),
            Text('Teachers of that subject and class can download it.', style: TD.u(d, size: 13.5)),
            const SizedBox(height: 16),
            TSegmented(
              labels: const ['Syllabus', 'Scheme of work'],
              index: _kind == 'syllabus' ? 0 : 1,
              onChanged: (i) => setState(() {
                _kind = i == 0 ? 'syllabus' : 'scheme';
                _autoTitle();
              }),
            ),
            const SizedBox(height: 14),
            LabeledDropdown<String>(
              label: 'Class',
              value: _classId,
              items: [
                for (final c in widget.classes)
                  DropdownMenuItem(value: c['id'] as String, child: Text(c['name'].toString())),
              ],
              onChanged: _busy ? null : _onClassChanged,
            ),
            const SizedBox(height: 12),
            LabeledDropdown<String>(
              label: _loadingSubjects ? 'Subject (loading…)' : 'Subject',
              value: _subject,
              items: [for (final s in _subjects) DropdownMenuItem(value: s, child: Text(s))],
              onChanged: _busy
                  ? null
                  : (v) => setState(() {
                      _subject = v;
                      _autoTitle();
                    }),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: TTag(
                _kind == 'scheme' ? '${widget.term}, ${widget.session}' : '${widget.session} session',
                tone: TTone.info,
                icon: Icons.event_rounded,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _titleController,
              textCapitalization: TextCapitalization.sentences,
              enabled: !_busy,
              maxLength: 200,
              decoration: const InputDecoration(labelText: 'Title'),
            ),
            const SizedBox(height: 4),
            PdfPickerTile(pdf: _pdf, onPick: _busy ? null : _pick),
            const SizedBox(height: 16),
            TButton(_busy ? 'Sending…' : 'Send to teachers', icon: Icons.send_rounded, loading: _busy, onPressed: _busy ? null : _send),
          ],
        ),
      ),
    );
  }
}
