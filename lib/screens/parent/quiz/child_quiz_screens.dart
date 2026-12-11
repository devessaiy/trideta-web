import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// Practice quizzes, taken by the child on the parent's phone.
///
/// There are no student logins: the parent picks a child ("Switch to
/// child") and the child answers. The server only hands out questions
/// without answers, marks the quiz itself and keeps every attempt against
/// the child (`quiz_attempts`), so the school can see how they did.

/// Children who take quizzes: their school has AI quizzes on and the admin
/// has not switched quizzes off for their class. [markQuizChildren] asks the
/// server; until it has, the school's switch is used.
List<Map<String, dynamic>> quizChildren(List<Map<String, dynamic>> children) => children
    .where((c) => c['deleted_at'] == null && (c['quiz_on'] ?? c['schools']?['ai_quiz_enabled']) == true)
    .toList();

/// Marks each child with `quiz_on` (true when their class takes quizzes).
/// A child whose class is off gets no child profile, no quizzes and no
/// Social Space. If the server can't be reached the children stay unmarked
/// (the server refuses quizzes for switched-off classes anyway).
Future<void> markQuizChildren(List<Map<String, dynamic>> children) async {
  if (children.isEmpty) return;
  try {
    final rows = await Supabase.instance.client.rpc('my_quiz_children_ids');
    final on = {for (final r in (rows as List)) r.toString()};
    for (final c in children) {
      c['quiz_on'] = on.contains(c['id']?.toString());
    }
  } catch (_) {}
}

String _childName(Map<String, dynamic> c) =>
    '${c['first_name'] ?? ''} ${c['last_name'] ?? ''}'.trim();

String _quizError(Object e) {
  if (e is PostgrestException) {
    if (e.code == '42501') return 'This child is not linked to your account.';
    if (e.code == 'P0001') return e.message;
  }
  return 'Could not reach the server. Check your connection and try again.';
}

/// Card for the parent home tab.
class ChildQuizCard extends StatelessWidget {
  final List<Map<String, dynamic>> children;
  const ChildQuizCard({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final kids = quizChildren(children);
    if (kids.isEmpty) return const SizedBox.shrink();
    return TCard(
      color: TD.purple(TD.dark(context)),
      icon: Icons.quiz_outlined,
      title: 'Practice quizzes',
      subtitle: kids.length == 1
          ? "Let ${kids.first['first_name'] ?? 'your child'} practise this week's lessons"
          : "Switch to a child and practise this week's lessons",
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChildQuizHubScreen(children: kids))),
    );
  }
}

// ------------------------------------------------------------------- hub

class ChildQuizHubScreen extends StatefulWidget {
  final List<Map<String, dynamic>> children;
  const ChildQuizHubScreen({super.key, required this.children});

  @override
  State<ChildQuizHubScreen> createState() => _ChildQuizHubScreenState();
}

class _ChildQuizHubScreenState extends State<ChildQuizHubScreen> {
  final _db = Supabase.instance.client;
  late Map<String, dynamic> _child = widget.children.first;
  List<Map<String, dynamic>> _quizzes = [];
  bool _loading = true;
  String? _error;
  int _ticket = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ticket = ++_ticket;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _db.rpc('quiz_list_for_student', params: {'p_student_id': _child['id']});
      if (ticket != _ticket || !mounted) return;
      setState(() {
        _quizzes = List<Map<String, dynamic>>.from(rows as List);
        _loading = false;
      });
    } catch (e) {
      if (ticket != _ticket || !mounted) return;
      setState(() {
        _error = _quizError(e);
        _loading = false;
      });
    }
  }

  Future<void> _switchChild() async {
    final picked = await showTSheet<Map<String, dynamic>>(
      context,
      builder: (ctx) {
        final d = TD.dark(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.children.map((c) => _childName(c).toLowerCase()).toSet().length == 1
                  ? 'Which school?'
                  : 'Who is taking the quiz?',
              style: TD.h(d, size: 20),
            ),
            const SizedBox(height: 14),
            TGroup(
              color: TD.bg(d),
              children: [
                for (final c in widget.children)
                  TRow(
                    leading: _ChildAvatar(child: c),
                    title: _childName(c),
                    subtitle: [c['class_level'], (c['schools'] as Map?)?['name']].where((x) => x != null).join(' · '),
                    trailing: c['id'] == _child['id'] ? Icon(Icons.check_circle_rounded, color: TD.success(d)) : null,
                    chevron: false,
                    onTap: () => Navigator.pop(ctx, c),
                  ),
              ],
            ),
          ],
        );
      },
    );
    if (picked != null && picked['id'] != _child['id']) {
      setState(() => _child = picked);
      _load();
    }
  }

  Future<void> _open(Map<String, dynamic> quiz) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => QuizTakeScreen(child: _child, quiz: quiz)),
    );
    _load(); // best score and tries may have changed
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return TPage(
      title: 'Practice quizzes',
      onRefresh: _load,
      children: [
        TMaxWidth(
          maxWidth: 680,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(color: TD.purple(d), borderRadius: BorderRadius.circular(28)),
                child: Row(
                  children: [
                    _ChildAvatar(child: _child, radius: 26),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Hi ${_child['first_name'] ?? ''}!', style: TD.h(d, size: 20)),
                          Text(
                            '${_child['class_level'] ?? ''} · ${_child['schools']?['name'] ?? ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: TD.ink(d), fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    if (widget.children.length > 1)
                      TPill('Switch', small: true, background: TD.card(d), leading: const Icon(Icons.swap_horiz_rounded, size: 15), onTap: _switchChild),
                  ],
                ),
              ),
              const TLabel('Quizzes'),
              if (_loading)
                Padding(padding: const EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: TD.ink(d))))
              else if (_error != null)
                TEmpty(
                  icon: Icons.cloud_off_rounded,
                  title: 'Could not load quizzes',
                  message: _error,
                  action: TButton('Try again', secondary: true, expand: false, onPressed: _load),
                )
              else if (_quizzes.isEmpty)
                const TEmpty(
                  icon: Icons.quiz_outlined,
                  title: 'No quizzes yet',
                  message: "Quizzes appear when the teachers' lesson notes for this class are approved.",
                )
              else
                for (final q in _quizzes) _QuizTile(quiz: q, onTap: () => _open(q)),
            ],
          ),
        ),
      ],
    );
  }
}

class _ChildAvatar extends StatelessWidget {
  final Map<String, dynamic> child;
  final double radius;
  const _ChildAvatar({required this.child, this.radius = 20});

  @override
  Widget build(BuildContext context) {
    final name = _childName(child);
    return TAvatar(
      imageUrl: PhotoStore.isUsable(child['passport_url']?.toString()) ? child['passport_url'].toString() : null,
      name: name.isEmpty ? '?' : name,
      size: radius * 2,
      background: TD.card(TD.dark(context)),
    );
  }
}

TTone _scoreTone(double? pct) => pct == null ? TTone.purple : (pct >= 0.7 ? TTone.success : pct >= 0.5 ? TTone.warning : TTone.danger);

class _QuizTile extends StatelessWidget {
  final Map<String, dynamic> quiz;
  final VoidCallback onTap;
  const _QuizTile({required this.quiz, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final tries = (quiz['attempts'] as num?)?.toInt() ?? 0;
    final best = (quiz['best_score'] as num?)?.toInt();
    final total = (quiz['best_total'] as num?)?.toInt();
    final pct = best != null && total != null && total > 0 ? best / total : null;
    return TCard(
      onTap: onTap,
      child: Row(
        children: [
          TChip(icon: Icons.menu_book_rounded, background: TD.toneBg(_scoreTone(pct), d)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(quiz['subject_name'] ?? '', style: TD.t(d).copyWith(fontSize: 15)),
                Text(quiz['topic'] ?? '', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: TD.ink(d), fontSize: 13.5)),
                const SizedBox(height: 3),
                Text(
                  [
                    if (quiz['week_no'] != null) 'Week ${quiz['week_no']}',
                    quiz['term'],
                    '${quiz['question_count']} questions',
                  ].where((x) => x != null && x.toString().isNotEmpty).join(' · '),
                  style: TD.u(d, size: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          tries == 0
              ? const TTag('New', tone: TTone.purple)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    TTag('Best $best/$total', tone: _scoreTone(pct)),
                    const SizedBox(height: 4),
                    Text('$tries ${tries == 1 ? 'try' : 'tries'}', style: TD.u(d, size: 11.5)),
                  ],
                ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ take

class QuizTakeScreen extends StatefulWidget {
  final Map<String, dynamic> child;
  final Map<String, dynamic> quiz;
  const QuizTakeScreen({super.key, required this.child, required this.quiz});

  @override
  State<QuizTakeScreen> createState() => _QuizTakeScreenState();
}

class _QuizTakeScreenState extends State<QuizTakeScreen> {
  final _db = Supabase.instance.client;
  List<Map<String, dynamic>> _questions = [];
  final Map<String, int> _answers = {};
  int _index = 0;
  bool _loading = true;
  bool _submitting = false;
  String? _error;
  Map<String, dynamic>? _result;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    setState(() {
      _loading = true;
      _error = null;
      _result = null;
      _answers.clear();
      _index = 0;
    });
    try {
      final data = await _db.rpc('quiz_start', params: {
        'p_student_id': widget.child['id'],
        'p_lesson_note_id': widget.quiz['lesson_note_id'],
      });
      if (!mounted) return;
      setState(() {
        _questions = List<Map<String, dynamic>>.from(data as List);
        _loading = false;
        if (_questions.isEmpty) _error = 'This quiz has no questions yet.';
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = _quizError(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _submit() async {
    final missing = _questions.length - _answers.length;
    if (missing > 0) {
      final go = await showTConfirm(
        context,
        icon: Icons.flag_rounded,
        title: 'Finish the quiz?',
        message: '$missing question${missing == 1 ? ' is' : 's are'} not answered yet. Unanswered questions count as wrong.',
        confirmLabel: 'Finish',
        cancelLabel: 'Keep going',
      );
      if (!go) return;
    }
    setState(() => _submitting = true);
    try {
      final res = await _db.rpc('quiz_submit', params: {
        'p_student_id': widget.child['id'],
        'p_lesson_note_id': widget.quiz['lesson_note_id'],
        'p_answers': _answers,
      });
      if (!mounted) return;
      setState(() {
        _result = Map<String, dynamic>.from(res as Map);
        _submitting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      showTSnack(context, _quizError(e), error: true);
    }
  }

  Future<bool> _confirmLeave() async {
    if (_result != null || _answers.isEmpty) return true;
    return showTConfirm(
      context,
      icon: Icons.logout_rounded,
      title: 'Leave the quiz?',
      message: 'The answers so far will not be saved.',
      confirmLabel: 'Leave',
      cancelLabel: 'Stay',
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return PopScope(
      canPop: _result != null || _answers.isEmpty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
                child: THeader(title: widget.quiz['subject_name'] ?? 'Quiz'),
              ),
              Expanded(
                child: _loading
                    ? Center(child: CircularProgressIndicator(color: TD.ink(d)))
                    : _error != null
                    ? TEmpty(
                        icon: Icons.cloud_off_rounded,
                        title: 'Could not start the quiz',
                        message: _error,
                        action: TButton('Try again', secondary: true, expand: false, onPressed: _start),
                      )
                    : _result != null
                    ? _results(d)
                    : _question(d),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _question(bool d) {
    final q = _questions[_index];
    final id = q['id'].toString();
    final options = List<String>.from((q['options'] as List).map((o) => o.toString()));
    final last = _index == _questions.length - 1;
    return TMaxWidth(
      maxWidth: 640,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: (_index + 1) / _questions.length,
                minHeight: 8,
                color: TD.ink(d),
                backgroundColor: TD.chip(d),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text('Question ${_index + 1} of ${_questions.length}', style: TD.u(d, size: 13)),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(color: TD.purple(d), borderRadius: BorderRadius.circular(28)),
                  child: Text(q['question'] ?? '', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: TD.ink(d), height: 1.4)),
                ),
                const SizedBox(height: 16),
                for (var i = 0; i < options.length; i++)
                  _OptionTile(
                    letter: String.fromCharCode(65 + i),
                    text: options[i],
                    selected: _answers[id] == i,
                    onTap: () => setState(() => _answers[id] = i),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
            child: Row(
              children: [
                if (_index > 0) ...[
                  Expanded(child: TButton('Back', secondary: true, onPressed: () => setState(() => _index--))),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  flex: 2,
                  child: TButton(
                    last ? 'Finish' : 'Next',
                    icon: last ? Icons.flag_rounded : Icons.arrow_forward_rounded,
                    loading: _submitting,
                    onPressed: _submitting ? null : (last ? _submit : () => setState(() => _index++)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _results(bool d) {
    final r = _result!;
    final score = (r['score'] as num).toInt();
    final total = (r['total'] as num).toInt();
    final pct = total == 0 ? 0.0 : score / total;
    final byId = {for (final q in _questions) q['id'].toString(): q};
    final results = List<Map<String, dynamic>>.from(r['results'] as List);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
      children: [
        TMaxWidth(
          maxWidth: 640,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              THero(
                color: TD.toneBg(_scoreTone(pct), d),
                label: pct >= 0.7 ? 'Well done, ${widget.child['first_name'] ?? ''}!' : 'Good try, ${widget.child['first_name'] ?? ''}!',
                value: '$score / $total',
                caption: '${(pct * 100).round()}% correct',
                trailing: TChip(icon: pct >= 0.7 ? Icons.emoji_events_rounded : Icons.trending_up_rounded, size: 48),
              ),
              Row(
                children: [
                  Expanded(child: TButton('Done', secondary: true, onPressed: () => Navigator.pop(context))),
                  const SizedBox(width: 10),
                  Expanded(child: TButton('Try again', icon: Icons.refresh_rounded, onPressed: _start)),
                ],
              ),
              const TLabel('Answers'),
              for (var i = 0; i < results.length; i++)
                _AnswerCard(number: i + 1, result: results[i], question: byId[results[i]['id'].toString()]),
            ],
          ),
        ),
      ],
    );
  }
}

class _OptionTile extends StatelessWidget {
  final String letter;
  final String text;
  final bool selected;
  final VoidCallback onTap;
  const _OptionTile({required this.letter, required this.text, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: selected ? TD.mint(d) : TD.card(d),
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                TChip(
                  letter: letter,
                  size: 36,
                  background: selected ? TD.ink(d) : TD.chip(d),
                  color: selected ? TD.onInk(d) : TD.ink(d),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(text, style: TextStyle(fontSize: 15, color: TD.ink(d), fontWeight: selected ? FontWeight.w700 : FontWeight.w500))),
                if (selected) Icon(Icons.check_circle_rounded, color: TD.ink(d)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AnswerCard extends StatelessWidget {
  final int number;
  final Map<String, dynamic> result;
  final Map<String, dynamic>? question;
  const _AnswerCard({required this.number, required this.result, required this.question});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final options = List<String>.from(((question?['options'] as List?) ?? const []).map((o) => o.toString()));
    final chosen = (result['chosen'] as num?)?.toInt();
    final correct = (result['correct_index'] as num?)?.toInt();
    final right = chosen != null && chosen == correct;
    String opt(int? i) => i == null ? 'No answer' : (i >= 0 && i < options.length ? '${String.fromCharCode(65 + i)}. ${options[i]}' : '—');
    return TCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TChip(
                icon: right ? Icons.check_rounded : Icons.close_rounded,
                size: 32,
                background: right ? TD.mint(d) : TD.red(d),
                color: right ? TD.success(d) : TD.danger(d),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text('$number. ${question?['question'] ?? ''}', style: TD.t(d).copyWith(fontSize: 14.5))),
            ],
          ),
          const SizedBox(height: 8),
          if (!right) Text('Your answer: ${opt(chosen)}', style: TextStyle(color: TD.danger(d), fontSize: 13.5, fontWeight: FontWeight.w600)),
          Text('Correct answer: ${opt(correct)}', style: TextStyle(color: TD.success(d), fontSize: 13.5, fontWeight: FontWeight.w600)),
          if ((result['explanation'] ?? '').toString().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(result['explanation'], style: TD.u(d, size: 13)),
          ],
        ],
      ),
    );
  }
}
