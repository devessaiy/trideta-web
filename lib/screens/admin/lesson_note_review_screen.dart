import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/services/docs_storage.dart';
import 'package:trideta_v2/utils/resilient_request.dart';
import 'package:trideta_v2/widgets/docs_widgets.dart';
import 'package:trideta_v2/screens/admin/quiz_settings_screen.dart';
import 'package:trideta_v2/screens/shared/quiz_questions_screen.dart';
import 'package:trideta_v2/screens/shared/quiz_results_screen.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

class LessonNoteReviewScreen extends StatefulWidget {
  const LessonNoteReviewScreen({super.key});

  @override
  State<LessonNoteReviewScreen> createState() => _LessonNoteReviewScreenState();
}

class _LessonNoteReviewScreenState extends State<LessonNoteReviewScreen> {
  final _supabase = Supabase.instance.client;
  bool _loading = true;
  List<Map<String, dynamic>> _notes = [];
  Map<String, String> _teacherNames = {};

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
      final notes = await retryRead(
        () async => await _supabase
            .from('lesson_notes')
            .select(
              'id, class_name, subject_name, term, week_no, topic, status, review_comment, teacher_id, submitted_at, reviewed_at, updated_at',
            )
            .eq('school_id', schoolId)
            .neq('status', 'draft')
            .order('updated_at', ascending: false),
      );
      final list = List<Map<String, dynamic>>.from(notes);
      final ids = list.map((n) => n['teacher_id'].toString()).toSet().toList();
      final names = <String, String>{};
      if (ids.isNotEmpty) {
        final people = await retryRead(
          () async => await _supabase
              .from('profiles')
              .select('id, full_name')
              .inFilter('id', ids),
        );
        for (final p in people) {
          names[p['id'].toString()] = (p['full_name'] ?? 'Teacher').toString();
        }
      }
      if (!mounted) return;
      setState(() {
        _notes = list;
        _teacherNames = names;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showDocSnack(context, friendlyDocError(e), error: true);
      }
    }
  }

  Future<void> _review(Map<String, dynamic> note) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ReviewSheet(
        note: note,
        teacherName: _teacherNames[note['teacher_id'].toString()] ?? 'Teacher',
      ),
    );
    if (changed == true) await _load();
  }

  List<Map<String, dynamic>> _by(String status) => _notes.where((n) => n['status'] == status).toList();

  static const _tabs = ['submitted', 'approved', 'returned'];
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final isDark = TD.dark(context);
    if (_loading) return const TLoading(title: "Lesson notes");

    final items = _by(_tabs[_tab]);
    const empties = [
      'No lesson notes are waiting for review.',
      'No approved lesson notes yet.',
      'No returned lesson notes.',
    ];

    return TPage(
      title: "Lesson notes",
      onRefresh: _load,
      trailing: TRoundButton(
        icon: Icons.insights_rounded,
        tooltip: 'Quiz results',
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const QuizResultsScreen())),
      ),
      children: [
        TMaxWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _AiQuizSwitch(),
              TSegmented(
                labels: ['Waiting (${_by('submitted').length})', 'Approved', 'Returned'],
                index: _tab,
                onChanged: (i) => setState(() => _tab = i),
              ),
              const SizedBox(height: 12),
              if (items.isEmpty)
                TEmpty(icon: Icons.inventory_2_outlined, title: empties[_tab])
              else
                TGroup(
                  children: [
                    for (final n in items)
                      TRow(
                        leading: TChip(
                          icon: Icons.menu_book_rounded,
                          size: 44,
                          background: _tab == 0 ? TD.yellow(isDark) : (_tab == 1 ? TD.mint(isDark) : TD.red(isDark)),
                        ),
                        title: '${n['topic']}',
                        subtitle:
                            '${n['class_name']} · ${n['subject_name']} · Week ${n['week_no']}\n${_teacherNames[n['teacher_id'].toString()] ?? 'Teacher'} · ${formatShortDate(n['submitted_at'] ?? n['updated_at'])}',
                        chevron: true,
                        onTap: () => _review(n),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReviewSheet extends StatefulWidget {
  final Map<String, dynamic> note;
  final String teacherName;
  const _ReviewSheet({required this.note, required this.teacherName});

  @override
  State<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<_ReviewSheet> {
  final _supabase = Supabase.instance.client;
  final _comment = TextEditingController();
  bool _busy = false;
  bool _returning = false;

  String get _id => widget.note['id'] as String;
  String get _status => widget.note['status'].toString();

  @override
  void initState() {
    super.initState();
    _comment.text = (widget.note['review_comment'] ?? '').toString();
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _decide(String status) async {
    if (status == 'returned' && _comment.text.trim().isEmpty) {
      showDocSnack(
        context,
        'Please write a comment for the teacher.',
        error: true,
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await retryIdempotent(
        () async => await _supabase
            .from('lesson_notes')
            .update({
              'status': status,
              if (status == 'returned') 'review_comment': _comment.text.trim(),
            })
            .eq('id', _id),
        maxAttempts: 2,
      );
      if (mounted) {
        showDocSnack(
          context,
          status == 'approved' ? 'Approved.' : 'Returned to the teacher.',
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
    final n = widget.note;
    final d = TD.dark(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text('Week ${n['week_no']}: ${n['topic']}', style: TD.h(d, size: 20))),
                const SizedBox(width: 10),
                NoteStatusChip(status: _status),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${n['class_name']} · ${n['subject_name']} · ${n['term']}\nBy ${widget.teacherName}',
              style: TD.u(d, size: 13.5).copyWith(height: 1.4),
            ),
            const SizedBox(height: 16),
            TGroup(
              color: TD.bg(d),
              children: [
                TRow(
                  leading: TChip(icon: Icons.picture_as_pdf_rounded, size: 44, background: TD.red(d)),
                  title: 'Open lesson note',
                  chevron: true,
                  onTap: _busy
                      ? null
                      : () => DocsStorage.open('lesson_notes', _id).catchError((e) {
                            if (mounted) showDocSnack(context, friendlyDocError(e), error: true);
                          }),
                ),
                if (_status == 'approved')
                  TRow(
                    leading: TChip(icon: Icons.quiz_rounded, size: 44, background: TD.purple(d)),
                    title: 'Quiz questions',
                    chevron: true,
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
              ],
            ),
            const SizedBox(height: 16),
            if (_status == 'submitted' || _status == 'approved') ...[
              if (_returning || _status == 'approved') ...[
                TextField(
                  controller: _comment,
                  textCapitalization: TextCapitalization.sentences,
                  enabled: !_busy,
                  maxLines: 3,
                  maxLength: 1000,
                  decoration: InputDecoration(
                    labelText: 'Comment for the teacher',
                    hintText: 'What should be corrected?',
                    fillColor: TD.bg(d),
                  ),
                ),
                const SizedBox(height: 8),
                TButton(
                  'Return to teacher',
                  icon: Icons.reply_rounded,
                  danger: true,
                  loading: _busy,
                  onPressed: _busy ? null : () => _decide('returned'),
                ),
              ],
              if (_status == 'submitted') ...[
                if (!_returning)
                  Row(
                    children: [
                      Expanded(
                        child: TButton(
                          'Return',
                          secondary: true,
                          onPressed: _busy ? null : () => setState(() => _returning = true),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TButton(
                          'Approve',
                          icon: Icons.check_rounded,
                          loading: _busy,
                          onPressed: _busy ? null : () => _decide('approved'),
                        ),
                      ),
                    ],
                  )
                else ...[
                  const SizedBox(height: 8),
                  TButton('Cancel', secondary: true, onPressed: _busy ? null : () => setState(() => _returning = false)),
                ],
              ],
            ] else if (_status == 'returned') ...[
              TNotice(
                (n['review_comment'] ?? '').toString(),
                title: 'Your feedback',
                tone: TTone.danger,
                icon: Icons.comment_rounded,
              ),
              Text(
                'Waiting for the teacher to fix it and send it again.',
                textAlign: TextAlign.center,
                style: TD.u(d, size: 13),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The admin switches AI quiz generation on or off for the school.
class _AiQuizSwitch extends StatefulWidget {
  const _AiQuizSwitch();

  @override
  State<_AiQuizSwitch> createState() => _AiQuizSwitchState();
}

class _AiQuizSwitchState extends State<_AiQuizSwitch> {
  final _supabase = Supabase.instance.client;
  bool _loaded = false;
  bool _busy = false;
  bool _on = false;
  String? _schoolId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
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
      final id = profile['school_id'] as String;
      final school = await retryRead(
        () async => await _supabase
            .from('schools')
            .select('ai_quiz_enabled')
            .eq('id', id)
            .single(),
      );
      if (mounted) {
        setState(() {
          _schoolId = id;
          _on = school['ai_quiz_enabled'] == true;
          _loaded = true;
        });
      }
    } catch (_) {}
  }

  Future<void> _toggle(bool value) async {
    if (_schoolId == null) return;
    if (value) {
      final ok = await showTConfirm(
        context,
        icon: Icons.auto_awesome_rounded,
        title: 'Switch on AI quiz questions?',
        message:
            'When a lesson note is approved, its PDF is sent to Google\'s Gemini to write quiz questions. '
            'Only the lesson note is sent, never student names or answers. '
            'On Google\'s free service, Google may use what it receives to improve its products.\n\n'
            'Teachers check every question before students can see it. '
            'Approved notes of the current term are queued now.',
        confirmLabel: 'Switch on',
        cancelLabel: 'Not now',
      );
      if (!ok) return;
    }
    setState(() => _busy = true);
    try {
      await retryIdempotent(
        () async => await _supabase
            .from('schools')
            .update({'ai_quiz_enabled': value})
            .eq('id', _schoolId!),
        maxAttempts: 2,
      );
      if (mounted) setState(() => _on = value);
    } catch (e) {
      if (mounted) showDocSnack(context, friendlyDocError(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    final d = TD.dark(context);
    final card = TCard(
      color: _on ? TD.purple(d) : TD.card(d),
      child: Row(
        children: [
          const TChip(icon: Icons.auto_awesome_rounded, size: 44),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('AI quiz questions', style: TD.t(d).copyWith(fontSize: 15.5)),
                const SizedBox(height: 2),
                Text(
                  _on
                      ? 'On. Approved notes get quiz questions for teachers to check.'
                      : 'Off. Switch on to make quiz questions from approved notes.',
                  style: TD.u(d, size: 12.5),
                ),
              ],
            ),
          ),
          Switch(value: _on, onChanged: _busy ? null : _toggle),
        ],
      ),
    );
    if (!_on || _schoolId == null) return card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card,
        const SizedBox(height: 10),
        TGroup(
          margin: EdgeInsets.zero,
          children: [
            TRow(
              icon: Icons.tune_rounded,
              title: 'Quiz settings',
              subtitle: 'Questions per note and which classes take quizzes',
              chevron: true,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => QuizSettingsScreen(schoolId: _schoolId!)),
              ),
            ),
            TRow(
              icon: Icons.emoji_events_outlined,
              title: 'Weekly quiz stars',
              subtitle: 'Leaderboard, and post the top children with their parents\' permission',
              chevron: true,
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const QuizToppersScreen())),
            ),
          ],
        ),
      ],
    );
  }
}
