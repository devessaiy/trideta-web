import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/widgets/trideta_ui_kit.dart';

/// Staff: how students did in the practice quizzes they take in the parent
/// app. Per lesson note: who tried, best score, number of tries, and who in
/// the class has not tried yet. Read only.
///
/// Admins see every quiz in their school. A teacher sees the quizzes made
/// from their own lesson notes (lesson notes are private to their author
/// and the admin, so other notes do not load).
class QuizResultsScreen extends StatefulWidget {
  const QuizResultsScreen({super.key});

  @override
  State<QuizResultsScreen> createState() => _QuizResultsScreenState();
}

const _accent = Color(0xFF6D28D9);

class _NoteSummary {
  final String noteId;
  final Map<String, dynamic> note;
  final Map<String, _StudentResult> students = {};
  _NoteSummary(this.noteId, this.note);

  double get averageBest {
    if (students.isEmpty) return 0;
    return students.values.map((s) => s.bestPct).reduce((a, b) => a + b) / students.length;
  }

  DateTime? get lastTaken => students.values
      .map((s) => s.last)
      .whereType<DateTime>()
      .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
}

class _StudentResult {
  final String studentId;
  final String name;
  int tries = 0;
  int best = 0;
  int bestTotal = 1;
  DateTime? last;
  _StudentResult(this.studentId, this.name);
  double get bestPct => bestTotal == 0 ? 0 : best / bestTotal;
}

class _QuizResultsScreenState extends State<QuizResultsScreen> {
  final _db = Supabase.instance.client;
  bool _loading = true;
  String? _error;
  String? _schoolId;
  List<_NoteSummary> _notes = [];
  String? _class; // null = all classes

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final uid = _db.auth.currentUser?.id;
      if (uid == null) throw 'Please sign in again.';
      final profile = await _db.from('profiles').select('school_id').eq('id', uid).single();
      _schoolId = profile['school_id']?.toString();
      if (_schoolId == null) throw 'No school found for this account.';

      final rows = await _db
          .from('quiz_attempts')
          .select('student_id, lesson_note_id, score, total, created_at, '
              'students(first_name, last_name), '
              'lesson_notes(subject_name, topic, week_no, class_name, term, session)')
          .eq('school_id', _schoolId!)
          .order('created_at', ascending: false)
          .limit(5000);

      final byNote = <String, _NoteSummary>{};
      for (final r in rows) {
        final note = r['lesson_notes'];
        final student = r['students'];
        if (note == null || student == null) continue; // removed note or student
        final noteId = r['lesson_note_id'].toString();
        final summary = byNote.putIfAbsent(noteId, () => _NoteSummary(noteId, Map<String, dynamic>.from(note)));
        final sid = r['student_id'].toString();
        final s = summary.students.putIfAbsent(
          sid,
          () => _StudentResult(sid, '${student['first_name'] ?? ''} ${student['last_name'] ?? ''}'.trim()),
        );
        final score = (r['score'] as num).toInt();
        final total = (r['total'] as num).toInt();
        s.tries++;
        if (s.tries == 1 || score / total > s.bestPct) {
          s.best = score;
          s.bestTotal = total;
        }
        final at = DateTime.tryParse(r['created_at']?.toString() ?? '')?.toLocal();
        if (at != null && (s.last == null || at.isAfter(s.last!))) s.last = at;
      }
      final notes = byNote.values.toList()
        ..sort((a, b) => (b.lastTaken ?? DateTime(2000)).compareTo(a.lastTaken ?? DateTime(2000)));
      if (!mounted) return;
      setState(() {
        _notes = notes;
        if (_class != null && !notes.any((n) => n.note['class_name'] == _class)) _class = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is String ? e : 'Could not load quiz results. Check your connection.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = Theme.of(context).brightness == Brightness.dark;
    final classes = _notes.map((n) => n.note['class_name']?.toString() ?? '').toSet().toList()..sort();
    final shown = _class == null ? _notes : _notes.where((n) => n.note['class_name'] == _class).toList();
    return Scaffold(
      backgroundColor: PUi.bg(d),
      appBar: AppBar(title: const Text('Quiz results')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!),
                    const SizedBox(height: 8),
                    OutlinedButton(onPressed: _load, child: const Text('Try again')),
                  ]),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 860),
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          Text(
                            'Students take these practice quizzes on their parent\'s phone. '
                            'The best score of each student is shown.',
                            style: TextStyle(color: PUi.muted(d), fontSize: 13),
                          ),
                          if (classes.length > 1) ...[
                            const SizedBox(height: 12),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(children: [
                                _chip('All classes', _class == null, () => setState(() => _class = null)),
                                for (final c in classes) _chip(c, _class == c, () => setState(() => _class = c)),
                              ]),
                            ),
                          ],
                          const SizedBox(height: 16),
                          if (shown.isEmpty)
                            const PEmptyState(
                              title: 'No quiz results yet',
                              message: 'Results appear when students take quizzes made from approved lesson notes.',
                              accent: _accent,
                            )
                          else
                            for (final n in shown) ...[
                              _NoteCard(
                                summary: n,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => _QuizNoteResultsScreen(summary: n, schoolId: _schoolId!),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                            ],
                        ],
                      ),
                    ),
                  ),
                ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(label: Text(label), selected: selected, onSelected: (_) => onTap()),
      );
}

Color _pctColor(double p) => p >= 0.7 ? Colors.green : (p >= 0.5 ? Colors.orange : Colors.red);

String _date(DateTime? t) {
  if (t == null) return '';
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${t.day} ${m[t.month - 1]} ${t.year}';
}

class _NoteCard extends StatelessWidget {
  final _NoteSummary summary;
  final VoidCallback onTap;
  const _NoteCard({required this.summary, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final d = Theme.of(context).brightness == Brightness.dark;
    final n = summary.note;
    final avg = summary.averageBest;
    return PCard(
      padding: const EdgeInsets.all(14),
      radius: 18,
      onTap: onTap,
      child: Row(children: [
        PIconBadge(icon: Icons.quiz_outlined, color: _pctColor(avg)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${n['subject_name'] ?? ''} · ${n['class_name'] ?? ''}',
                style: TextStyle(fontWeight: FontWeight.w800, color: PUi.ink(d))),
            Text(n['topic'] ?? '', maxLines: 2, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: PUi.ink(d), fontSize: 13.5)),
            const SizedBox(height: 4),
            Text(
              [
                if (n['week_no'] != null) 'Week ${n['week_no']}',
                n['term'],
                '${summary.students.length} student${summary.students.length == 1 ? '' : 's'} tried',
              ].where((x) => x != null && x.toString().isNotEmpty).join(' · '),
              style: TextStyle(color: PUi.muted(d), fontSize: 12),
            ),
          ]),
        ),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          PPill(text: 'AVG ${(avg * 100).round()}%', color: _pctColor(avg)),
          const SizedBox(height: 4),
          Text(_date(summary.lastTaken), style: TextStyle(fontSize: 11, color: PUi.muted(d))),
        ]),
      ]),
    );
  }
}

class _QuizNoteResultsScreen extends StatefulWidget {
  final _NoteSummary summary;
  final String schoolId;
  const _QuizNoteResultsScreen({required this.summary, required this.schoolId});

  @override
  State<_QuizNoteResultsScreen> createState() => _QuizNoteResultsScreenState();
}

class _QuizNoteResultsScreenState extends State<_QuizNoteResultsScreen> {
  List<String>? _notTried;

  @override
  void initState() {
    super.initState();
    _loadNotTried();
  }

  // Students in the class who have not taken this quiz yet.
  Future<void> _loadNotTried() async {
    try {
      final rows = await Supabase.instance.client
          .from('students')
          .select('id, first_name, last_name')
          .eq('school_id', widget.schoolId)
          .eq('class_level', widget.summary.note['class_name'])
          .isFilter('deleted_at', null)
          .order('first_name')
          .limit(500);
      final tried = widget.summary.students.keys.toSet();
      if (!mounted) return;
      setState(() {
        _notTried = [
          for (final r in rows)
            if (!tried.contains(r['id'].toString())) '${r['first_name'] ?? ''} ${r['last_name'] ?? ''}'.trim(),
        ];
      });
    } catch (_) {
      if (mounted) setState(() => _notTried = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = Theme.of(context).brightness == Brightness.dark;
    final n = widget.summary.note;
    final list = widget.summary.students.values.toList()
      ..sort((a, b) => b.bestPct.compareTo(a.bestPct) != 0 ? b.bestPct.compareTo(a.bestPct) : a.name.compareTo(b.name));
    return Scaffold(
      backgroundColor: PUi.bg(d),
      appBar: AppBar(title: Text('${n['subject_name'] ?? ''} · ${n['class_name'] ?? ''}')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(n['topic'] ?? '', style: PUi.title(d, size: 20)),
              const SizedBox(height: 4),
              Text(
                [if (n['week_no'] != null) 'Week ${n['week_no']}', n['term'], n['session']]
                    .where((x) => x != null && x.toString().isNotEmpty)
                    .join(' · '),
                style: TextStyle(color: PUi.muted(d)),
              ),
              const SizedBox(height: 16),
              Text('TRIED (${list.length})', style: PUi.sectionLabel(d)),
              const SizedBox(height: 8),
              PCard(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  for (var i = 0; i < list.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: PUi.border(d)),
                    ListTile(
                      title: Text(list[i].name, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text('${list[i].tries} ${list[i].tries == 1 ? 'try' : 'tries'} · last ${_date(list[i].last)}'),
                      trailing: PPill(
                        text: '${list[i].best}/${list[i].bestTotal}',
                        color: _pctColor(list[i].bestPct),
                      ),
                    ),
                  ],
                ]),
              ),
              const SizedBox(height: 20),
              Text(_notTried == null ? 'NOT TRIED YET' : 'NOT TRIED YET (${_notTried!.length})',
                  style: PUi.sectionLabel(d)),
              const SizedBox(height: 8),
              if (_notTried == null)
                const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator()))
              else if (_notTried!.isEmpty)
                Text('Everyone in the class has tried this quiz.', style: TextStyle(color: PUi.muted(d)))
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [for (final s in _notTried!) Chip(label: Text(s))],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
