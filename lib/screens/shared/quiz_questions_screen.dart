import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/utils/resilient_request.dart';
import 'package:trideta_v2/widgets/docs_widgets.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// Shows the quiz questions made from one approved lesson note. The teacher
/// (or the admin) approves, removes or restores each question. Students will
/// only ever see approved questions.
class QuizQuestionsScreen extends StatefulWidget {
  final String noteId;
  final String title;
  const QuizQuestionsScreen({super.key, required this.noteId, required this.title});

  @override
  State<QuizQuestionsScreen> createState() => _QuizQuestionsScreenState();
}

class _QuizQuestionsScreenState extends State<QuizQuestionsScreen> {
  final _supabase = Supabase.instance.client;
  bool _loading = true;
  bool _busy = false;
  bool _aiEnabled = false;
  Map<String, dynamic>? _job;
  List<Map<String, dynamic>> _questions = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final note = await retryRead(
        () async => await _supabase
            .from('lesson_notes')
            .select('school_id')
            .eq('id', widget.noteId)
            .single(),
      );
      final school = await retryRead(
        () async => await _supabase
            .from('schools')
            .select('ai_quiz_enabled')
            .eq('id', note['school_id'] as String)
            .single(),
      );
      final job = await retryRead(
        () async => await _supabase
            .from('quiz_jobs')
            .select('status, last_error, attempts, regenerations, question_count')
            .eq('lesson_note_id', widget.noteId)
            .maybeSingle(),
      );
      final qs = await retryRead(
        () async => await _supabase
            .from('quiz_questions')
            .select('id, question, options, correct_index, explanation, status')
            .eq('lesson_note_id', widget.noteId)
            .order('created_at')
            .order('id'),
      );
      if (!mounted) return;
      setState(() {
        _aiEnabled = school['ai_quiz_enabled'] == true;
        _job = job == null ? null : Map<String, dynamic>.from(job);
        _questions = List<Map<String, dynamic>>.from(qs);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showDocSnack(context, friendlyDocError(e), error: true);
      }
    }
  }

  String _friendly(Object e) {
    final s = e.toString();
    if (s.contains('AI_QUIZ_OFF')) {
      return 'AI quiz generation is switched off for your school. Ask your admin to switch it on in Lesson Note Approvals.';
    }
    if (s.contains('REGEN_LIMIT')) {
      return 'A new set has already been made 3 times for this note.';
    }
    if (s.contains('NOTE_NOT_APPROVED')) {
      return 'Questions are made only from approved lesson notes.';
    }
    return friendlyDocError(e);
  }

  Future<void> _setStatus(String id, String status) async {
    setState(() => _busy = true);
    try {
      await retryIdempotent(
        () async => await _supabase
            .from('quiz_questions')
            .update({'status': status})
            .eq('id', id),
        maxAttempts: 2,
      );
      await _load();
    } catch (e) {
      if (mounted) showDocSnack(context, _friendly(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _approveAll() async {
    setState(() => _busy = true);
    try {
      await retryIdempotent(
        () async => await _supabase
            .from('quiz_questions')
            .update({'status': 'active'})
            .eq('lesson_note_id', widget.noteId)
            .eq('status', 'pending'),
        maxAttempts: 2,
      );
      await _load();
      if (mounted) showDocSnack(context, 'All waiting questions approved.');
    } catch (e) {
      if (mounted) showDocSnack(context, _friendly(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _regenerate() async {
    final ok = await showTConfirm(
      context,
      icon: Icons.autorenew_rounded,
      title: 'Make a new set of questions?',
      message: 'The current questions for this note will be removed and a new set made. You can do this up to 3 times for each note.',
      confirmLabel: 'Make new set',
      cancelLabel: 'Back',
    );
    if (!ok) return;
    setState(() => _busy = true);
    try {
      await _supabase.rpc('request_quiz_regeneration', params: {'p_note_id': widget.noteId});
      await _load();
      if (mounted) showDocSnack(context, 'A new set is being made. Check back in a minute.');
    } catch (e) {
      if (mounted) showDocSnack(context, _friendly(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final bool d = TD.dark(context);
    final pending = _questions.where((q) => q['status'] == 'pending').length;
    final active = _questions.where((q) => q['status'] == 'active').length;
    final jobStatus = _job?['status']?.toString();
    if (_loading) return const TLoading(title: 'Quiz questions');

    return TPage(
      title: 'Quiz questions',
      onRefresh: _load,
      children: [
        TMaxWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.title, style: TD.t(d).copyWith(fontSize: 15, height: 1.35)),
              const SizedBox(height: 12),
              _statusCard(jobStatus, pending, active, d),
              if (_questions.isNotEmpty && pending > 0) ...[
                const SizedBox(height: 12),
                TButton('Approve all waiting ($pending)', icon: Icons.done_all_rounded, loading: _busy, onPressed: _busy ? null : _approveAll),
              ],
              if (_aiEnabled && (jobStatus == 'done' || jobStatus == 'failed')) ...[
                const SizedBox(height: 10),
                TButton('Make a new set', icon: Icons.autorenew_rounded, secondary: true, onPressed: _busy ? null : _regenerate),
              ],
              if (_questions.isNotEmpty) const TLabel('Questions'),
              for (var i = 0; i < _questions.length; i++) _questionCard(i, _questions[i], d),
            ],
          ),
        ),
      ],
    );
  }

  Widget _statusCard(String? jobStatus, int pending, int active, bool d) {
    if (_questions.isNotEmpty) {
      return THero(
        color: TD.purple(d),
        label: 'Questions',
        value: '$active of ${_questions.length} approved',
        caption: pending > 0 ? '$pending waiting for your review. Students see only approved questions.' : 'Students see only approved questions.',
        trailing: const TChip(icon: Icons.quiz_rounded, size: 48),
      );
    }
    if (jobStatus == 'pending' || jobStatus == 'processing') {
      return const TNotice('The questions are being made. Pull down to refresh in a minute.', tone: TTone.warning, icon: Icons.hourglass_top_rounded);
    }
    if (jobStatus == 'failed') {
      final err = (_job?['last_error'] ?? '').toString();
      return TNotice('The questions could not be made${err.isNotEmpty ? ': $err' : '.'}', tone: TTone.danger, icon: Icons.error_outline_rounded);
    }
    if (!_aiEnabled) {
      return const TNotice(
        'AI quiz generation is switched off for your school. The admin can switch it on in Lesson note approvals.',
        tone: TTone.info,
        icon: Icons.info_outline_rounded,
      );
    }
    return const TEmpty(icon: Icons.quiz_outlined, title: 'No questions yet for this note');
  }

  Widget _questionCard(int index, Map<String, dynamic> q, bool d) {
    final status = q['status'].toString();
    final options = List<String>.from((q['options'] as List).map((o) => o.toString()));
    final correct = (q['correct_index'] as num).toInt();
    final removed = status == 'removed';
    const letters = ['A', 'B', 'C', 'D', 'E', 'F'];

    return Opacity(
      opacity: removed ? 0.55 : 1,
      child: TCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('Question ${index + 1}', style: TD.u(d, size: 12.5)),
                const Spacer(),
                _chip(status),
              ],
            ),
            const SizedBox(height: 8),
            Text(q['question'].toString(), style: TD.t(d).copyWith(fontSize: 15.5, height: 1.4)),
            const SizedBox(height: 10),
            for (var i = 0; i < options.length; i++)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(color: i == correct ? TD.mint(d) : TD.bg(d), borderRadius: BorderRadius.circular(14)),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${letters[i % letters.length]}.', style: TextStyle(fontWeight: FontWeight.w800, color: TD.ink(d))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        options[i],
                        style: TextStyle(color: TD.ink(d), fontWeight: i == correct ? FontWeight.w700 : FontWeight.w500, height: 1.35),
                      ),
                    ),
                    if (i == correct) Icon(Icons.check_circle_rounded, size: 18, color: TD.success(d)),
                  ],
                ),
              ),
            if (q['explanation'] != null && q['explanation'].toString().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(q['explanation'].toString(), style: TD.u(d, size: 12.5).copyWith(fontStyle: FontStyle.italic, height: 1.4)),
            ],
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (status != 'active' && !removed)
                  TPill(
                    'Approve',
                    small: true,
                    background: TD.ink(d),
                    color: TD.onInk(d),
                    leading: Icon(Icons.check_rounded, size: 15, color: TD.onInk(d)),
                    onTap: _busy ? null : () => _setStatus(q['id'] as String, 'active'),
                  ),
                if (!removed)
                  TPill(
                    'Remove',
                    small: true,
                    background: TD.red(d),
                    color: TD.danger(d),
                    leading: Icon(Icons.delete_outline_rounded, size: 15, color: TD.danger(d)),
                    onTap: _busy ? null : () => _setStatus(q['id'] as String, 'removed'),
                  )
                else
                  TPill(
                    'Restore',
                    small: true,
                    leading: const Icon(Icons.undo_rounded, size: 15),
                    onTap: _busy ? null : () => _setStatus(q['id'] as String, 'pending'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String status) => switch (status) {
    'active' => const TTag('Approved', tone: TTone.success),
    'removed' => const TTag('Removed', tone: TTone.danger),
    _ => const TTag('Waiting for review', tone: TTone.warning),
  };
}
