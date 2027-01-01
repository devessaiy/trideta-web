import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

String _err(Object e) {
  if (e is PostgrestException && e.code == 'P0001') return e.message;
  if (e is PostgrestException && e.code == '42501') return 'You are not allowed to do this.';
  return 'Could not reach the server. Check your connection and try again.';
}

void _snack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// The admin's quiz settings: how many questions each lesson note gets,
/// which classes take quizzes, and the weekly quiz stars.
///
/// A class that is switched off gets no new quiz questions, and its students
/// have no child profile, no quizzes and no Social Space in the parent app.
class QuizSettingsScreen extends StatefulWidget {
  final String schoolId;
  const QuizSettingsScreen({super.key, required this.schoolId});

  @override
  State<QuizSettingsScreen> createState() => _QuizSettingsScreenState();
}

class _QuizSettingsScreenState extends State<QuizSettingsScreen> {
  final _db = Supabase.instance.client;
  static const _counts = [5, 10, 15, 20, 25, 30, 40, 50];

  List<Map<String, dynamic>> _classes = [];
  int _tierMax = 10;
  int? _chosen;
  bool _loading = true;
  String? _error;
  final Set<String> _saving = {};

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
      final school = await _db
          .from('schools')
          .select('subscription_tier, is_free_granted, quiz_question_count')
          .eq('id', widget.schoolId)
          .single();
      var tierMax = 10;
      try {
        final tier = await _db
            .from('subscription_tiers')
            .select('max_quiz_questions')
            // Free access gets the biggest plan's limit.
            .eq('tier', school['is_free_granted'] == true
                ? 'tier_4'
                : (school['subscription_tier'] ?? 'tier_1').toString())
            .maybeSingle();
        tierMax = ((tier?['max_quiz_questions'] as num?) ?? 10).toInt().clamp(5, 50);
      } catch (_) {}
      final classes = await _db
          .from('classes')
          .select('id, name, quiz_enabled, list_order')
          .eq('school_id', widget.schoolId)
          .order('list_order', ascending: true)
          .order('name', ascending: true);
      if (!mounted) return;
      setState(() {
        _tierMax = tierMax;
        _chosen = (school['quiz_question_count'] as num?)?.toInt();
        _classes = List<Map<String, dynamic>>.from(classes);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = _err(e);
        });
      }
    }
  }

  int get _current => (_chosen ?? _tierMax).clamp(5, _tierMax);

  Future<void> _setCount(int n) async {
    final before = _chosen;
    setState(() => _chosen = n);
    try {
      await _db.from('schools').update({'quiz_question_count': n}).eq('id', widget.schoolId);
      if (mounted) _snack(context, 'Lesson notes approved from now on get $n questions.');
    } catch (e) {
      if (mounted) {
        setState(() => _chosen = before);
        _snack(context, _err(e));
      }
    }
  }

  Future<void> _setClass(Map<String, dynamic> c, bool on) async {
    final id = c['id'].toString();
    if (!on) {
      final ok = await showTConfirm(
        context,
        icon: Icons.quiz_outlined,
        title: 'Switch off quizzes for ${c['name']}?',
        message: 'Students in ${c['name']} will not get quizzes, a child profile or Social Space. '
            'Their past quiz results are kept. You can switch it back on at any time.',
        confirmLabel: 'Switch off',
      );
      if (!ok) return;
    }
    setState(() {
      _saving.add(id);
      c['quiz_enabled'] = on;
    });
    try {
      await _db.from('classes').update({'quiz_enabled': on}).eq('id', id);
    } catch (e) {
      if (mounted) {
        setState(() => c['quiz_enabled'] = !on);
        _snack(context, _err(e));
      }
    }
    if (mounted) setState(() => _saving.remove(id));
  }

  Future<void> _setAll(bool on) async {
    final ok = await showTConfirm(
      context,
      icon: Icons.quiz_outlined,
      title: on ? 'Switch quizzes on for every class?' : 'Switch quizzes off for every class?',
      message: on
          ? 'Every class gets quizzes from approved lesson notes.'
          : 'No class will get quizzes, child profiles or Social Space for students. Past results are kept.',
      confirmLabel: on ? 'Switch all on' : 'Switch all off',
    );
    if (!ok) return;
    setState(() => _loading = true);
    try {
      await _db.from('classes').update({'quiz_enabled': on}).eq('school_id', widget.schoolId).neq('quiz_enabled', on);
    } catch (e) {
      if (mounted) _snack(context, _err(e));
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final onCount = _classes.where((c) => c['quiz_enabled'] != false).length;
    return TPage(
      title: 'Quiz settings',
      onRefresh: _load,
      children: [
        TMaxWidth(
          maxWidth: 680,
          child: _loading && _classes.isEmpty
              ? Padding(padding: const EdgeInsets.only(top: 80), child: Center(child: CircularProgressIndicator(color: TD.ink(d))))
              : _error != null
                  ? TEmpty(
                      icon: Icons.cloud_off_rounded,
                      title: 'Could not load quiz settings',
                      message: _error,
                      action: TButton('Try again', secondary: true, expand: false, onPressed: _load),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TCard(
                          color: TD.yellow(d),
                          icon: Icons.emoji_events_outlined,
                          title: 'Weekly quiz stars',
                          subtitle: "See this week's leaderboard and celebrate the top children",
                          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const QuizToppersScreen())),
                        ),
                        const TLabel('Questions per lesson note'),
                        TChoiceRow(
                          options: [for (final n in _counts) if (n <= _tierMax) '$n'],
                          selected: '$_current',
                          onSelected: (v) => _setCount(int.parse(v)),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Your plan allows up to $_tierMax questions. The new number is used for lesson notes '
                          'approved from now on; quizzes already made keep their questions.',
                          style: TD.u(d, size: 13),
                        ),
                        TLabel(
                          'Classes ($onCount of ${_classes.length} on)',
                          trailing: _classes.isEmpty
                              ? null
                              : TPill(onCount == _classes.length ? 'All off' : 'All on',
                                  onTap: () => _setAll(onCount != _classes.length)),
                        ),
                        if (_classes.isEmpty)
                          const TEmpty(
                            icon: Icons.class_outlined,
                            title: 'No classes yet',
                            message: 'Add classes in school setup first.',
                          )
                        else ...[
                          TGroup(
                            children: [
                              for (final c in _classes)
                                TRow(
                                  icon: Icons.groups_2_outlined,
                                  title: (c['name'] ?? 'Class').toString(),
                                  subtitle: c['quiz_enabled'] == false
                                      ? 'Off: no quizzes, child profile or Social Space'
                                      : 'On',
                                  trailing: Switch(
                                    value: c['quiz_enabled'] != false,
                                    onChanged: _saving.contains(c['id'].toString()) ? null : (v) => _setClass(c, v),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Switching a class back on makes quizzes for its approved notes of this term.',
                            style: TD.u(d, size: 13),
                          ),
                        ],
                      ],
                    ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ toppers

/// This week's (or last week's) quiz leaderboard for the admin. The top
/// children can be posted to the school feed, but only once their parent has
/// said yes; the admin can ask the parent from here.
class QuizToppersScreen extends StatefulWidget {
  const QuizToppersScreen({super.key});

  @override
  State<QuizToppersScreen> createState() => _QuizToppersScreenState();
}

class _QuizToppersScreenState extends State<QuizToppersScreen> {
  final _db = Supabase.instance.client;
  int _week = 0; // 0 = this week, 1 = last week
  Map<String, dynamic>? _board;
  bool _loading = true;
  String? _error;
  final Set<String> _picked = {};
  final Set<String> _asking = {};
  bool _posting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  DateTime get _day => DateTime.now().subtract(Duration(days: 7 * _week));

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await _db.rpc('quiz_weekly_leaderboard', params: {
        'p_week': DateFormat('yyyy-MM-dd').format(_day),
      });
      if (!mounted) return;
      final board = Map<String, dynamic>.from(res as Map);
      final rows = List<Map<String, dynamic>>.from(board['rows'] ?? const []);
      setState(() {
        _board = board;
        _loading = false;
        // Suggest the top two whose parents have said yes.
        _picked
          ..clear()
          ..addAll(rows.where((r) => r['consent'] == 'allowed' && (r['rank'] as num) <= 10)
              .take(2)
              .map((r) => r['student_id'].toString()));
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = _err(e);
        });
      }
    }
  }

  Future<void> _ask(Map<String, dynamic> r) async {
    final id = r['student_id'].toString();
    setState(() => _asking.add(id));
    try {
      final res = await _db.rpc('ask_topper_consent', params: {'p_student': id});
      if (!mounted) return;
      setState(() => r['consent'] = res == 'allowed' ? 'allowed' : 'asked');
      _snack(context, res == 'allowed' ? 'Their parent has already said yes.' : "We've asked ${r['name']}'s parent.");
    } catch (e) {
      if (mounted) _snack(context, _err(e));
    }
    if (mounted) setState(() => _asking.remove(id));
  }

  Future<void> _post() async {
    final rows = List<Map<String, dynamic>>.from(_board?['rows'] ?? const []);
    final chosen = rows.where((r) => _picked.contains(r['student_id'].toString())).toList();
    if (chosen.isEmpty) return;
    var visibility = 'school';
    var forStudents = true;
    final go = await showTSheet<bool>(
      context,
      builder: (ctx) {
        final d = TD.dark(ctx);
        return StatefulBuilder(
          builder: (ctx, setSheet) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Post quiz stars?', style: TD.h(d, size: 20)),
              const SizedBox(height: 6),
              for (final r in chosen)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('${r['rank']}. ${r['name']} (${r['class_name'] ?? ''}) · ${r['points']} points',
                      style: TD.t(d).copyWith(fontSize: 15)),
                ),
              const SizedBox(height: 8),
              Text('Only first name, last initial and class are shown. No photos.', style: TD.u(d, size: 13)),
              const SizedBox(height: 14),
              Text('Who can see it', style: TD.u(d, size: 13)),
              const SizedBox(height: 6),
              TSegmented(
                labels: const ['School only', 'Public'],
                index: visibility == 'school' ? 0 : 1,
                onChanged: (i) => setSheet(() => visibility = i == 0 ? 'school' : 'public'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: forStudents,
                onChanged: (v) => setSheet(() => forStudents = v),
                title: Text('Show to students', style: TD.t(d).copyWith(fontSize: 15)),
                subtitle: Text('Children see it in their profile', style: TD.u(d, size: 12.5)),
              ),
              const SizedBox(height: 8),
              TButton('Post', icon: Icons.campaign_outlined, onPressed: () => Navigator.pop(ctx, true)),
            ],
          ),
        );
      },
    );
    if (go != true || !mounted) return;
    setState(() => _posting = true);
    try {
      await _db.rpc('post_quiz_toppers', params: {
        'p_week': _board!['week_start'],
        'p_students': chosen.map((r) => r['student_id']).toList(),
        'p_visibility': visibility,
        'p_for_students': forStudents,
      });
      if (!mounted) return;
      _snack(context, 'Posted to your school feed.');
      await _load();
    } catch (e) {
      if (mounted) _snack(context, _err(e));
    }
    if (mounted) setState(() => _posting = false);
  }

  Widget _consentTag(Map<String, dynamic> r) => switch (r['consent']) {
        'allowed' => const TTag('Parent said yes', tone: TTone.success),
        'asked' => const TTag('Asked parent', tone: TTone.warning),
        'declined' => const TTag('Parent said no', tone: TTone.danger),
        _ => const TTag('Not asked'),
      };

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final rows = List<Map<String, dynamic>>.from(_board?['rows'] ?? const []);
    final posted = _board?['posted'] == true;
    final start = DateTime.tryParse(_board?['week_start']?.toString() ?? '');
    final range = start == null
        ? ''
        : '${DateFormat('d MMM').format(start)} – ${DateFormat('d MMM').format(start.add(const Duration(days: 6)))}';

    return TPage(
      title: 'Weekly quiz stars',
      onRefresh: _load,
      bottom: rows.isEmpty || posted
          ? null
          : TButton(
              _picked.isEmpty ? 'Tick children to post' : 'Post ${_picked.length} quiz star${_picked.length == 1 ? '' : 's'}',
              icon: Icons.campaign_outlined,
              loading: _posting,
              onPressed: _picked.isEmpty || _posting ? null : _post,
            ),
      children: [
        TMaxWidth(
          maxWidth: 680,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TSegmented(
                labels: const ['This week', 'Last week'],
                index: _week,
                onChanged: (i) {
                  if (i == _week) return;
                  setState(() => _week = i);
                  _load();
                },
              ),
              const SizedBox(height: 12),
              if (_loading && _board == null)
                Padding(padding: const EdgeInsets.only(top: 60), child: Center(child: CircularProgressIndicator(color: TD.ink(d))))
              else if (_error != null)
                TEmpty(
                  icon: Icons.cloud_off_rounded,
                  title: 'Could not load the leaderboard',
                  message: _error,
                  action: TButton('Try again', secondary: true, expand: false, onPressed: _load),
                )
              else ...[
                TNotice(
                  'Points are each child\'s best mark (out of 100) on every quiz taken this week, added up. '
                  'A child can only be posted after their parent says yes.',
                  title: range,
                  icon: Icons.info_outline_rounded,
                ),
                if (posted) ...[
                  const SizedBox(height: 10),
                  const TNotice('Quiz stars for this week are already on your feed.',
                      tone: TTone.success, icon: Icons.check_circle_outline_rounded),
                ],
                const TLabel('Leaderboard'),
                if (rows.isEmpty)
                  const TEmpty(
                    icon: Icons.emoji_events_outlined,
                    title: 'No quizzes taken yet',
                    message: 'Children who take quizzes this week will show here.',
                  )
                else
                  TGroup(
                    children: [
                      for (final r in rows)
                        Builder(builder: (_) {
                          final id = r['student_id'].toString();
                          final rank = (r['rank'] as num).toInt();
                          final canPick = !posted && rank <= 10 && r['consent'] == 'allowed';
                          return TRow(
                            leading: CircleAvatar(
                              radius: 20,
                              backgroundColor: rank <= 3 ? TD.yellow(d) : TD.chip(d),
                              child: Text('$rank', style: TD.t(d).copyWith(fontSize: 15)),
                            ),
                            title: (r['name'] ?? '').toString(),
                            subtitle: '${r['class_name'] ?? ''} · ${r['points']} points · ${r['quizzes']} '
                                '${r['quizzes'] == 1 ? 'quiz' : 'quizzes'}',
                            onTap: canPick
                                ? () => setState(() => _picked.contains(id) ? _picked.remove(id) : _picked.length < 3 ? _picked.add(id) : null)
                                : null,
                            trailing: posted || rank > 10
                                ? null
                                : canPick
                                    ? Checkbox(
                                        value: _picked.contains(id),
                                        onChanged: (v) => setState(() {
                                          if (v == true && _picked.length < 3) {
                                            _picked.add(id);
                                          } else {
                                            _picked.remove(id);
                                          }
                                        }),
                                      )
                                    : r['consent'] == 'none' || r['consent'] == 'declined'
                                        ? Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment: CrossAxisAlignment.end,
                                            children: [
                                              _consentTag(r),
                                              const SizedBox(height: 4),
                                              TPill(
                                                _asking.contains(id) ? 'Asking…' : 'Ask parent',
                                                onTap: _asking.contains(id) ? null : () => _ask(r),
                                              ),
                                            ],
                                          )
                                        : _consentTag(r),
                          );
                        }),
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
