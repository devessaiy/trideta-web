import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:trideta_v2/widgets/trideta_ui_kit.dart';

/// Practice quizzes, taken by the child on the parent's phone.
///
/// There are no student logins: the parent picks a child ("Switch to
/// child") and the child answers. The server only hands out questions
/// without answers, marks the quiz itself and keeps every attempt against
/// the child (`quiz_attempts`), so the school can see how they did.
const _accent = Color(0xFF6D28D9);

/// Children whose school has AI quizzes switched on.
List<Map<String, dynamic>> quizChildren(List<Map<String, dynamic>> children) => children
    .where((c) => c['deleted_at'] == null && c['schools']?['ai_quiz_enabled'] == true)
    .toList();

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
    final d = Theme.of(context).brightness == Brightness.dark;
    final kids = quizChildren(children);
    if (kids.isEmpty) return const SizedBox.shrink();
    return PCard(
      padding: const EdgeInsets.all(18),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ChildQuizHubScreen(children: kids)),
      ),
      child: Row(
        children: [
          const PIconBadge(icon: Icons.quiz_outlined, color: _accent, size: 48, iconSize: 24),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Practice quizzes',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: PUi.ink(d))),
                const SizedBox(height: 2),
                Text(
                  kids.length == 1
                      ? 'Let ${kids.first['first_name'] ?? 'your child'} practise this week\'s lessons'
                      : 'Switch to a child and practise this week\'s lessons',
                  style: TextStyle(color: PUi.muted(d), fontSize: 13),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: PUi.muted(d)),
        ],
      ),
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
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Who is taking the quiz?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ),
          for (final c in widget.children)
            ListTile(
              leading: _ChildAvatar(child: c),
              title: Text(_childName(c)),
              subtitle: Text(c['class_level']?.toString() ?? ''),
              trailing: c['id'] == _child['id'] ? const Icon(Icons.check_circle, color: _accent) : null,
              onTap: () => Navigator.pop(ctx, c),
            ),
        ],
      ),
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
    final d = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: PUi.bg(d),
      appBar: AppBar(title: const Text('Practice quizzes')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            PCard(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                _ChildAvatar(child: _child, radius: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Hi ${_child['first_name'] ?? ''}!',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: PUi.ink(d))),
                    Text('${_child['class_level'] ?? ''} · ${_child['schools']?['name'] ?? ''}',
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: PUi.muted(d), fontSize: 13)),
                  ]),
                ),
                if (widget.children.length > 1)
                  TextButton.icon(
                    onPressed: _switchChild,
                    icon: const Icon(Icons.swap_horiz),
                    label: const Text('Switch'),
                  ),
              ]),
            ),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(children: [
                  Text(_error!, textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  OutlinedButton(onPressed: _load, child: const Text('Try again')),
                ]),
              )
            else if (_quizzes.isEmpty)
              const PEmptyState(
                title: 'No quizzes yet',
                message: 'Quizzes appear here when the teachers\' lesson notes for this class are approved.',
                accent: _accent,
              )
            else
              for (final q in _quizzes) ...[
                _QuizTile(quiz: q, onTap: () => _open(q)),
                const SizedBox(height: 10),
              ],
          ],
        ),
      ),
    );
  }
}

class _ChildAvatar extends StatelessWidget {
  final Map<String, dynamic> child;
  final double radius;
  const _ChildAvatar({required this.child, this.radius = 20});

  @override
  Widget build(BuildContext context) {
    final img = PhotoStore.provider(child['passport_url']?.toString());
    final name = _childName(child);
    return CircleAvatar(
      radius: radius,
      backgroundColor: _accent.withValues(alpha: 0.15),
      backgroundImage: img,
      onBackgroundImageError: img == null ? null : (_, _) {},
      child: img == null
          ? Text(name.isEmpty ? '?' : name[0].toUpperCase(),
              style: TextStyle(color: _accent, fontWeight: FontWeight.w800, fontSize: radius * 0.8))
          : null,
    );
  }
}

class _QuizTile extends StatelessWidget {
  final Map<String, dynamic> quiz;
  final VoidCallback onTap;
  const _QuizTile({required this.quiz, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final d = Theme.of(context).brightness == Brightness.dark;
    final tries = (quiz['attempts'] as num?)?.toInt() ?? 0;
    final best = (quiz['best_score'] as num?)?.toInt();
    final total = (quiz['best_total'] as num?)?.toInt();
    final pct = best != null && total != null && total > 0 ? best / total : null;
    final color = pct == null ? _accent : (pct >= 0.7 ? Colors.green : pct >= 0.5 ? Colors.orange : Colors.red);
    return PCard(
      padding: const EdgeInsets.all(14),
      radius: 18,
      onTap: onTap,
      child: Row(children: [
        PIconBadge(icon: Icons.menu_book_rounded, color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(quiz['subject_name'] ?? '',
                style: TextStyle(fontWeight: FontWeight.w800, color: PUi.ink(d))),
            Text(quiz['topic'] ?? '', maxLines: 2, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: PUi.ink(d), fontSize: 13.5)),
            const SizedBox(height: 4),
            Text(
              [
                if (quiz['week_no'] != null) 'Week ${quiz['week_no']}',
                quiz['term'],
                '${quiz['question_count']} questions',
              ].where((x) => x != null && x.toString().isNotEmpty).join(' · '),
              style: TextStyle(color: PUi.muted(d), fontSize: 12),
            ),
          ]),
        ),
        const SizedBox(width: 8),
        tries == 0
            ? const PPill(text: 'NEW', color: _accent)
            : Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                PPill(text: 'BEST $best/$total', color: color),
                const SizedBox(height: 4),
                Text('$tries ${tries == 1 ? 'try' : 'tries'}',
                    style: TextStyle(fontSize: 11, color: PUi.muted(d))),
              ]),
      ]),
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
      final go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Finish the quiz?'),
          content: Text('$missing question${missing == 1 ? ' is' : 's are'} not answered yet. '
              'Unanswered questions count as wrong.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep going')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Finish')),
          ],
        ),
      );
      if (go != true) return;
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
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_quizError(e))));
    }
  }

  Future<bool> _confirmLeave() async {
    if (_result != null || _answers.isEmpty) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Leave the quiz?'),
        content: const Text('The answers so far will not be saved.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Stay')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Leave')),
        ],
      ),
    );
    return leave == true;
  }

  @override
  Widget build(BuildContext context) {
    final d = Theme.of(context).brightness == Brightness.dark;
    return PopScope(
      canPop: _result != null || _answers.isEmpty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: PUi.bg(d),
        appBar: AppBar(title: Text(widget.quiz['subject_name'] ?? 'Quiz')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 8),
                        OutlinedButton(onPressed: _start, child: const Text('Try again')),
                      ]),
                    ),
                  )
                : _result != null
                    ? _results(d)
                    : _question(d),
      ),
    );
  }

  Widget _question(bool d) {
    final q = _questions[_index];
    final id = q['id'].toString();
    final options = List<String>.from((q['options'] as List).map((o) => o.toString()));
    final last = _index == _questions.length - 1;
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            children: [
              LinearProgressIndicator(
                value: (_index + 1) / _questions.length,
                color: _accent,
                backgroundColor: PUi.tint(_accent, d),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Text('QUESTION ${_index + 1} OF ${_questions.length}', style: PUi.sectionLabel(d)),
                    const SizedBox(height: 10),
                    Text(q['question'] ?? '',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: PUi.ink(d), height: 1.35)),
                    const SizedBox(height: 20),
                    for (var i = 0; i < options.length; i++) ...[
                      _OptionTile(
                        letter: String.fromCharCode(65 + i),
                        text: options[i],
                        selected: _answers[id] == i,
                        onTap: () => setState(() => _answers[id] = i),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: Row(children: [
                  if (_index > 0)
                    OutlinedButton(
                      style: PUi.outlinedPill(_accent, height: 48),
                      onPressed: () => setState(() => _index--),
                      child: const Text('Back'),
                    ),
                  const Spacer(),
                  FilledButton(
                    style: PUi.filledPill(_accent, height: 48),
                    onPressed: _submitting
                        ? null
                        : last
                            ? _submit
                            : () => setState(() => _index++),
                    child: _submitting
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Text(last ? 'Finish' : 'Next'),
                  ),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _results(bool d) {
    final r = _result!;
    final score = (r['score'] as num).toInt();
    final total = (r['total'] as num).toInt();
    final pct = total == 0 ? 0.0 : score / total;
    final color = pct >= 0.7 ? Colors.green : pct >= 0.5 ? Colors.orange : Colors.red;
    final byId = {for (final q in _questions) q['id'].toString(): q};
    final results = List<Map<String, dynamic>>.from(r['results'] as List);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            PCard(
              child: Column(children: [
                Text(pct >= 0.7 ? 'Well done, ${widget.child['first_name'] ?? ''}!' : 'Good try, ${widget.child['first_name'] ?? ''}!',
                    textAlign: TextAlign.center, style: PUi.title(d, size: 22)),
                const SizedBox(height: 12),
                Text('$score / $total',
                    style: TextStyle(fontSize: 40, fontWeight: FontWeight.w900, color: color)),
                Text('${(pct * 100).round()}%', style: TextStyle(color: PUi.muted(d))),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      style: PUi.outlinedPill(_accent, height: 46),
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Done'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      style: PUi.filledPill(_accent, height: 46),
                      onPressed: _start,
                      child: const Text('Try again'),
                    ),
                  ),
                ]),
              ]),
            ),
            const SizedBox(height: 20),
            Text('ANSWERS', style: PUi.sectionLabel(d)),
            const SizedBox(height: 8),
            for (var i = 0; i < results.length; i++) ...[
              _AnswerCard(number: i + 1, result: results[i], question: byId[results[i]['id'].toString()]),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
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
    final d = Theme.of(context).brightness == Brightness.dark;
    return PCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      radius: 16,
      shadow: false,
      onTap: onTap,
      color: selected ? PUi.tint(_accent, d, 0.12) : null,
      borderColor: selected ? _accent : null,
      borderWidth: selected ? 2 : 1,
      child: Row(children: [
        CircleAvatar(
          radius: 15,
          backgroundColor: selected ? _accent : PUi.surfaceAlt(d),
          child: Text(letter,
              style: TextStyle(fontWeight: FontWeight.w800, color: selected ? Colors.white : PUi.ink(d))),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: TextStyle(fontSize: 15, color: PUi.ink(d)))),
      ]),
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
    final d = Theme.of(context).brightness == Brightness.dark;
    final options = List<String>.from(((question?['options'] as List?) ?? const []).map((o) => o.toString()));
    final chosen = (result['chosen'] as num?)?.toInt();
    final correct = (result['correct_index'] as num?)?.toInt();
    final right = chosen != null && chosen == correct;
    String opt(int? i) => i == null
        ? 'No answer'
        : (i >= 0 && i < options.length ? '${String.fromCharCode(65 + i)}. ${options[i]}' : '—');
    return PCard(
      padding: const EdgeInsets.all(14),
      radius: 16,
      shadow: false,
      borderColor: right ? Colors.green.withValues(alpha: 0.5) : Colors.red.withValues(alpha: 0.5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(right ? Icons.check_circle : Icons.cancel, color: right ? Colors.green : Colors.red, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text('$number. ${question?['question'] ?? ''}',
                style: TextStyle(fontWeight: FontWeight.w700, color: PUi.ink(d))),
          ),
        ]),
        const SizedBox(height: 8),
        if (!right)
          Text('Your answer: ${opt(chosen)}', style: const TextStyle(color: Colors.red, fontSize: 13.5)),
        Text('Correct answer: ${opt(correct)}', style: const TextStyle(color: Colors.green, fontSize: 13.5)),
        if ((result['explanation'] ?? '').toString().isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(result['explanation'], style: TextStyle(color: PUi.muted(d), fontSize: 13)),
        ],
      ]),
    );
  }
}
