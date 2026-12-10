import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/services/docs_storage.dart';
import 'package:trideta_v2/utils/resilient_request.dart';
import 'package:trideta_v2/widgets/docs_widgets.dart';
import 'package:trideta_v2/screens/shared/quiz_questions_screen.dart';
import 'package:trideta_v2/screens/shared/quiz_results_screen.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// Teachers download the syllabus and scheme of work from the admin, and send
/// their lesson notes (PDF) back for approval.
class TeacherDocumentsScreen extends StatefulWidget {
  const TeacherDocumentsScreen({super.key});

  @override
  State<TeacherDocumentsScreen> createState() => _TeacherDocumentsScreenState();
}

class _TeacherDocumentsScreenState extends State<TeacherDocumentsScreen> {
  final _supabase = Supabase.instance.client;
  bool _loading = true;
  String? _schoolId;
  String _session = '';
  String _term = '';
  List<Map<String, dynamic>> _docs = [];
  List<Map<String, dynamic>> _notes = [];
  List<Map<String, String>> _assignments = []; // class + subject pairs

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
      final assignRows = await retryRead(
        () async => await _supabase
            .from('staff_assignments')
            .select('class_assigned, subject_assigned')
            .eq('staff_id', user.id),
      );
      final docs = await retryRead(
        () async => await _supabase
            .from('curriculum_docs')
            .select(
              'id, class_name, subject_name, kind, session, term, title, created_at',
            )
            .order('class_name')
            .order('subject_name')
            .order('created_at', ascending: false),
      );
      final notes = await retryRead(
        () async => await _supabase
            .from('lesson_notes')
            .select(
              'id, class_name, subject_name, session, term, week_no, topic, status, review_comment, file_size, updated_at',
            )
            .eq('teacher_id', user.id)
            .order('updated_at', ascending: false),
      );

      final seen = <String>{};
      final pairs = <Map<String, String>>[];
      for (final r in assignRows) {
        final c = (r['class_assigned'] ?? '').toString().trim();
        final s = (r['subject_assigned'] ?? '').toString().trim();
        if (c.isEmpty || s.isEmpty) continue;
        if (seen.add('${c.toLowerCase()}|${s.toLowerCase()}')) {
          pairs.add({'class': c, 'subject': s});
        }
      }
      if (!mounted) return;
      setState(() {
        _schoolId = schoolId;
        _session = (school['current_session'] ?? '').toString();
        _term = (school['current_term'] ?? '').toString();
        _assignments = pairs;
        _docs = List<Map<String, dynamic>>.from(docs);
        _notes = List<Map<String, dynamic>>.from(notes);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showDocSnack(context, friendlyDocError(e), error: true);
      }
    }
  }

  Future<void> _openDoc(String table, String id) async {
    try {
      await DocsStorage.open(table, id);
    } catch (e) {
      if (mounted) showDocSnack(context, friendlyDocError(e), error: true);
    }
  }

  Future<void> _newNote() async {
    if (_schoolId == null) return;
    if (_assignments.isEmpty) {
      showDocSnack(
        context,
        'You have no class and subject assigned yet. Ask your school admin to assign them to you.',
        error: true,
      );
      return;
    }
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _NewNoteSheet(
        schoolId: _schoolId!,
        session: _session,
        term: _term,
        assignments: _assignments,
      ),
    );
    if (created == true) await _load();
  }

  Future<void> _noteActions(Map<String, dynamic> note) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _NoteSheet(note: note, schoolId: _schoolId!),
    );
    if (changed == true) await _load();
  }

  // ===========================================================================
  // 🖼️ UI ONLY — presentation below. Loading, opening files and the two
  // bottom-sheet launchers above are untouched.
  // ===========================================================================
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    if (_loading) return const TLoading(title: 'Lesson notes');
    return TPage(
      title: 'Lesson notes',
      trailing: TRoundButton(
        icon: Icons.insights_rounded,
        tooltip: 'Quiz results',
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const QuizResultsScreen())),
      ),
      onRefresh: _load,
      bottom: _tab == 1 ? TButton('New lesson note', icon: Icons.note_add_rounded, onPressed: _newNote) : null,
      children: [
        TMaxWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TSegmented(
                labels: ['My notes · ${_notes.length}', 'From admin · ${_docs.length}'],
                index: _tab == 1 ? 0 : 1,
                onChanged: (i) => setState(() => _tab = i == 0 ? 1 : 0),
              ),
              const SizedBox(height: 14),
              if (_tab == 1) ..._buildNotes(d) else ..._buildDocs(d),
            ],
          ),
        ),
      ],
    );
  }

  // Curriculum documents sent by the admin
  List<Widget> _buildDocs(bool d) {
    if (_docs.isEmpty) {
      return const [
        TEmpty(
          icon: Icons.folder_open_rounded,
          title: 'Nothing here yet',
          message: 'When your admin sends the syllabus or scheme of work for a subject you teach, it shows here.',
        ),
      ];
    }
    return [
      TGroup(
        children: [
          for (final doc in _docs)
            TRow(
              leading: TChip(icon: Icons.picture_as_pdf_rounded, background: TD.red(d)),
              title: doc['title'].toString(),
              subtitle:
                  '${doc['class_name']} · ${doc['subject_name']}\n${kindLabel(doc['kind'].toString())} · ${doc['session']}${doc['term'] != null ? ' · ${doc['term']}' : ''} · ${formatShortDate(doc['created_at'])}',
              subtitleLines: 3,
              trailing: Icon(Icons.download_rounded, color: TD.ink(d)),
              chevron: false,
              onTap: () => _openDoc('curriculum_docs', doc['id'] as String),
            ),
        ],
      ),
    ];
  }

  // The teacher's own lesson notes
  List<Widget> _buildNotes(bool d) {
    if (_notes.isEmpty) {
      return const [
        TEmpty(
          icon: Icons.menu_book_rounded,
          title: 'No lesson notes yet',
          message: 'Tap New lesson note to send a PDF to your admin for approval.',
        ),
      ];
    }
    return [
      for (int i = 0; i < _notes.length; i++)
        TCard(
          onTap: () => _noteActions(_notes[i]),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TChip(icon: Icons.menu_book_rounded, background: TD.pastel(i, d)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Week ${_notes[i]['week_no']}: ${_notes[i]['topic']}', style: TD.t(d).copyWith(fontSize: 15)),
                    const SizedBox(height: 3),
                    Text('${_notes[i]['class_name']} · ${_notes[i]['subject_name']} · ${_notes[i]['term']}', style: TD.u(d, size: 12.5)),
                    const SizedBox(height: 8),
                    NoteStatusChip(status: _notes[i]['status'].toString()),
                    if (_notes[i]['status'] == 'returned' && (_notes[i]['review_comment'] ?? '').toString().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Admin: ${_notes[i]['review_comment']}',
                        style: TextStyle(color: TD.danger(d), fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: TD.muted(d)),
            ],
          ),
        ),
    ];
  }
}

// ============================================================================
// New lesson note
// ============================================================================
class _NewNoteSheet extends StatefulWidget {
  final String schoolId;
  final String session;
  final String term;
  final List<Map<String, String>> assignments;
  const _NewNoteSheet({
    required this.schoolId,
    required this.session,
    required this.term,
    required this.assignments,
  });

  @override
  State<_NewNoteSheet> createState() => _NewNoteSheetState();
}

class _NewNoteSheetState extends State<_NewNoteSheet> {
  final _supabase = Supabase.instance.client;
  final _topic = TextEditingController();
  int _pair = 0;
  int _week = 1;
  PickedPdf? _pdf;
  bool _busy = false;

  @override
  void dispose() {
    _topic.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final p = await DocsStorage.pickPdf(
        maxBytes: DocsStorage.maxLessonNoteBytes,
      );
      if (p != null && mounted) setState(() => _pdf = p);
    } catch (e) {
      if (mounted) showDocSnack(context, friendlyDocError(e), error: true);
    }
  }

  Future<void> _save({required bool submit}) async {
    if (_pdf == null || _topic.text.trim().isEmpty) {
      showDocSnack(
        context,
        'Enter the topic and choose your PDF first.',
        error: true,
      );
      return;
    }
    final a = widget.assignments[_pair];
    setState(() => _busy = true);
    try {
      final docId = newRequestId();
      final uploaded = await DocsStorage.upload(
        table: 'lesson_notes',
        docId: docId,
        schoolId: widget.schoolId,
        bytes: _pdf!.bytes,
        className: a['class'],
        subjectName: a['subject'],
      );
      await retryIdempotent(
        () async => await _supabase.from('lesson_notes').insert({
          'id': docId,
          'school_id': widget.schoolId,
          'class_name': a['class'],
          'subject_name': a['subject'],
          'session': widget.session,
          'term': widget.term,
          'week_no': _week,
          'topic': _topic.text.trim(),
          'file_key': uploaded.fileKey,
          'file_size': uploaded.fileSize,
          'status': submit ? 'submitted' : 'draft',
        }),
        maxAttempts: 2,
      );
      if (mounted) {
        showDocSnack(
          context,
          submit ? 'Sent to your admin for approval.' : 'Saved as a draft.',
        );
        Navigator.pop(context, true);
      }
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
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('New lesson note', style: TD.h(d, size: 22)),
                const SizedBox(height: 2),
                Text('${widget.term}, ${widget.session}', style: TD.u(d, size: 13.5)),
                const SizedBox(height: 18),
                LabeledDropdown<int>(
                  label: 'Class and subject',
                  value: _pair,
                  items: [
                    for (var i = 0; i < widget.assignments.length; i++)
                      DropdownMenuItem(value: i, child: Text('${widget.assignments[i]['class']} · ${widget.assignments[i]['subject']}')),
                  ],
                  onChanged: _busy ? null : (v) => setState(() => _pair = v ?? 0),
                ),
                const SizedBox(height: 14),
                LabeledDropdown<int>(
                  label: 'Week',
                  value: _week,
                  items: [for (var w = 1; w <= 20; w++) DropdownMenuItem(value: w, child: Text('Week $w'))],
                  onChanged: _busy ? null : (v) => setState(() => _week = v ?? 1),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _topic,
                  textCapitalization: TextCapitalization.sentences,
                  enabled: !_busy,
                  maxLength: 200,
                  decoration: InputDecoration(labelText: 'Topic', fillColor: TD.bg(d)),
                ),
                const SizedBox(height: 6),
                PdfPickerTile(pdf: _pdf, onPick: _busy ? null : _pick),
                const SizedBox(height: 6),
                Text('Use a typed PDF of 2 MB or less.', style: TD.u(d, size: 12)),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(child: TButton('Save draft', secondary: true, onPressed: _busy ? null : () => _save(submit: false))),
                    const SizedBox(width: 10),
                    Expanded(child: TButton('Submit', icon: Icons.send_rounded, loading: _busy, onPressed: _busy ? null : () => _save(submit: true))),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// One lesson note: open, replace the file, submit, withdraw, remove
// ============================================================================
class _NoteSheet extends StatefulWidget {
  final Map<String, dynamic> note;
  final String schoolId;
  const _NoteSheet({required this.note, required this.schoolId});

  @override
  State<_NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends State<_NoteSheet> {
  final _supabase = Supabase.instance.client;
  bool _busy = false;

  String get _id => widget.note['id'] as String;
  String get _status => widget.note['status'].toString();

  Future<void> _run(Future<void> Function() action, String okMessage) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) {
        showDocSnack(context, okMessage);
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showDocSnack(context, friendlyDocError(e), error: true);
      }
    }
  }

  Future<void> _setStatus(String status) async {
    await retryIdempotent(
      () async => await _supabase
          .from('lesson_notes')
          .update({'status': status})
          .eq('id', _id),
      maxAttempts: 2,
    );
  }

  Future<void> _replaceFile({required bool thenSubmit}) async {
    final PickedPdf? pdf;
    try {
      pdf = await DocsStorage.pickPdf(maxBytes: DocsStorage.maxLessonNoteBytes);
    } catch (e) {
      if (mounted) showDocSnack(context, friendlyDocError(e), error: true);
      return;
    }
    if (pdf == null) return;
    await _run(() async {
      final uploaded = await DocsStorage.upload(
        table: 'lesson_notes',
        docId: _id,
        schoolId: widget.schoolId,
        bytes: pdf!.bytes,
        className: widget.note['class_name'].toString(),
        subjectName: widget.note['subject_name'].toString(),
      );
      await retryIdempotent(
        () async => await _supabase
            .from('lesson_notes')
            .update({
              'file_key': uploaded.fileKey,
              'file_size': uploaded.fileSize,
              if (thenSubmit) 'status': 'submitted',
            })
            .eq('id', _id),
        maxAttempts: 2,
      );
    }, thenSubmit ? 'New file sent for approval.' : 'File replaced.');
  }

  Future<void> _remove() async {
    final ok = await showTConfirm(
      context,
      icon: Icons.delete_outline_rounded,
      title: 'Remove this lesson note?',
      message: 'It will be removed from your list.',
      confirmLabel: 'Remove',
      danger: true,
    );
    if (!ok) return;
    await _run(() async {
      await retryIdempotent(
        () async => await _supabase
            .from('lesson_notes')
            .update({'deleted_at': DateTime.now().toUtc().toIso8601String()})
            .eq('id', _id),
        maxAttempts: 2,
      );
    }, 'Removed.');
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.note;
    final editable = _status == 'draft' || _status == 'returned';
    final d = TD.dark(context);

    void openPdf() => DocsStorage.open('lesson_notes', _id).catchError((e) {
      if (context.mounted) showDocSnack(context, friendlyDocError(e), error: true);
    });

    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Week ${n['week_no']}: ${n['topic']}', style: TD.h(d, size: 20)),
                        const SizedBox(height: 4),
                        Text('${n['class_name']} · ${n['subject_name']} · ${n['term']}', style: TD.u(d, size: 13)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  NoteStatusChip(status: _status),
                ],
              ),
              const SizedBox(height: 16),
              if (_status == 'returned' && (n['review_comment'] ?? '').toString().isNotEmpty) ...[
                TNotice(n['review_comment'].toString(), title: 'Admin feedback', tone: TTone.danger, icon: Icons.comment_rounded),
                const SizedBox(height: 12),
              ],
              if (_status == 'approved') ...[
                const TNotice(
                  'This note is approved and locked. Quiz questions come from it.',
                  tone: TTone.success,
                  icon: Icons.verified_rounded,
                ),
                const SizedBox(height: 12),
              ],
              TGroup(
                color: TD.bg(d),
                children: [
                  TRow(icon: Icons.picture_as_pdf_rounded, title: 'Open PDF', onTap: _busy ? null : openPdf),
                  if (editable) TRow(icon: Icons.swap_horiz_rounded, title: 'Replace the PDF', onTap: _busy ? null : () => _replaceFile(thenSubmit: false)),
                  if (_status == 'submitted')
                    TRow(
                      icon: Icons.undo_rounded,
                      title: 'Withdraw to edit',
                      subtitle: 'Takes it back from your admin',
                      onTap: _busy ? null : () => _run(() => _setStatus('draft'), 'Withdrawn. You can edit it now.'),
                    ),
                  if (_status == 'approved')
                    TRow(
                      icon: Icons.quiz_rounded,
                      title: 'Quiz questions',
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => QuizQuestionsScreen(
                            noteId: _id,
                            title: '${n['class_name']} · ${n['subject_name']} · Week ${n['week_no']}: ${n['topic']}',
                          ),
                        ),
                      ),
                    ),
                  if (editable)
                    TRow(
                      leading: TChip(icon: Icons.delete_outline_rounded, background: TD.red(d), color: TD.danger(d)),
                      title: 'Delete this note',
                      titleColor: TD.danger(d),
                      onTap: _busy ? null : _remove,
                    ),
                ],
              ),
              if (editable) ...[
                const SizedBox(height: 16),
                TButton(
                  _status == 'returned' ? 'Submit again' : 'Submit for approval',
                  icon: Icons.send_rounded,
                  loading: _busy,
                  onPressed: _busy ? null : () => _run(() => _setStatus('submitted'), 'Sent to your admin for approval.'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
