import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/utils/db_messages.dart';
import 'package:trideta_v2/services/read_through.dart';
import 'package:trideta_v2/services/offline_queue.dart';
import 'package:trideta_v2/utils/resilient_request.dart';
import 'package:trideta_v2/widgets/sync_status_banner.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/screens/admin/report_designs/report_card_data.dart';
import 'package:trideta_v2/screens/admin/remark_bands.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AffectiveDomainScreen extends StatefulWidget {
  const AffectiveDomainScreen({super.key});

  @override
  State<AffectiveDomainScreen> createState() => _AffectiveDomainScreenState();
}

class _AffectiveDomainScreenState extends State<AffectiveDomainScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  bool _isLoading = true;
  String? _schoolId;
  String _userRole = 'teacher';

  late List<String> _sessions;
  final List<String> _terms = ['1st Term', '2nd Term', '3rd Term'];
  String? _selectedSession;
  String? _selectedTerm;

  String? _globalSession;
  String? _globalTerm;

  String? _selectedClass;
  List<String> _activeClasses = [];

  final Map<String, String> _classNameToIdMap = {};

  /// True when this class's results for the term are published (locked):
  /// ratings can no longer change; the principal's remark still can.
  bool _isLocked = false;
  // Bumped after remarks are filled for the whole class, so the remark boxes
  // show the new text.
  int _fillVersion = 0;

  List<Map<String, dynamic>> _students = [];
  final Map<String, Map<String, dynamic>> _affectiveData = {};

  @override
  void initState() {
    super.initState();
    _sessions = _generateDynamicSessions();
    _fetchInitialData();
  }

  List<String> _generateDynamicSessions() {
    int currentYear = DateTime.now().year;
    List<String> list = [];
    for (int i = 2020; i <= currentYear + 3; i++) {
      list.add("$i/${i + 1}");
    }
    return list;
  }

  Future<void> _fetchInitialData() async {
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;

      final profile = await readThrough(
        '350688ab|profiles|${user.id}',
        () async => await _supabase
            .from('profiles')
            .select('school_id, role')
            .eq('id', user.id)
            .single(),
        fresh: const Duration(minutes: 10),
      );
      _schoolId = profile['school_id'];
      _userRole = profile['role']?.toString().toLowerCase() ?? 'teacher';

      final school = await readThrough(
        'b6eeb681|schools|${_schoolId!}',
        () async => await _supabase
            .from('schools')
            .select('current_session, current_term')
            .eq('id', _schoolId!)
            .single(),
      );

      int currentYr = DateTime.now().year;
      _globalSession =
          school['current_session'] ?? "$currentYr/${currentYr + 1}";
      _globalTerm = school['current_term'] ?? _terms[0];

      if (!_sessions.contains(_globalSession)) {
        _sessions.add(_globalSession!);
      }

      List<String> fetchedClasses = [];
      _classNameToIdMap.clear();

      if (_userRole == 'admin' || _userRole == 'principal') {
        final classesData = await readThrough(
          'a623c3c2|classes|${_schoolId!}',
          () async => await _supabase
              .from('classes')
              .select('id, name')
              .eq('school_id', _schoolId!)
              .order('list_order', ascending: true),
          fresh: const Duration(minutes: 2),
        );
        for (var c in classesData) {
          String cName = c['name'].toString();
          _classNameToIdMap[cName] = c['id'].toString();
          fetchedClasses.add(cName);
        }
      } else {
        final classesData = await readThrough(
          'a623c3c2|classes|${_schoolId!}',
          () async => await _supabase
              .from('classes')
              .select('id, name')
              .eq('school_id', _schoolId!)
              .order('list_order', ascending: true),
          fresh: const Duration(minutes: 2),
        );

        final assignments = await readThrough(
          '5804df06|staff_assignments|${user.id}',
          () async => await _supabase
              .from('staff_assignments')
              .select('class_id, class_assigned')
              .eq('staff_id', user.id),
          fresh: const Duration(minutes: 2),
        );

        final Set<String> assignedKeys = {};
        for (var a in assignments) {
          if (a['class_id'] != null) assignedKeys.add(a['class_id'].toString());
          if (a['class_assigned'] != null) {
            assignedKeys.add(a['class_assigned'].toString());
          }
        }

        for (var c in classesData) {
          String cId = c['id'].toString();
          String cName = c['name'].toString();

          if (assignedKeys.contains(cId) || assignedKeys.contains(cName)) {
            _classNameToIdMap[cName] = cId;
            fetchedClasses.add(cName);
          }
        }
        fetchedClasses.sort();
      }

      if (mounted) {
        setState(() {
          _selectedSession = _globalSession;
          _selectedTerm = _globalTerm;
          _activeClasses = fetchedClasses;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog("Failed to initialize. Check connection.");
      }
    }
  }

  Future<void> _fetchStudentsAndTraits() async {
    if (_selectedClass == null) return;
    setState(() => _isLoading = true);

    try {
      final pub = await _supabase
          .from('result_publications')
          .select('class_id')
          .eq('school_id', _schoolId!)
          .eq('class_id', _classNameToIdMap[_selectedClass]!)
          .eq('academic_session', _selectedSession!)
          .eq('term', _selectedTerm!)
          .limit(1);
      _isLocked = pub.isNotEmpty;
    } catch (_) {
      // Offline: the database refuses changes to published ratings anyway.
    }

    try {
      final studentsData = await readThrough(
        '0482a9f4|students|${_schoolId!}|${_classNameToIdMap[_selectedClass]!}',
        () async => await _supabase
            .from('students')
            .select('id, first_name, last_name')
            .eq('school_id', _schoolId!)
            .eq('class_id', _classNameToIdMap[_selectedClass]!)
            .order('first_name', ascending: true),
      );

      final traitsData = await readThrough(
        '2922a5a8|affective_traits|${_schoolId!}|${_selectedSession!}|${_selectedTerm!}|${_classNameToIdMap[_selectedClass]!}',
        () async => await _supabase
            .from('affective_traits')
            .select(
              'student_id, punctuality, neatness, honesty, peer_relationship, manual_dexterity, class_teacher_remark',
            )
            .eq('school_id', _schoolId!)
            .eq('academic_session', _selectedSession!)
            .eq('term', _selectedTerm!)
            .eq('class_id', _classNameToIdMap[_selectedClass]!),
      );
      final resultsData = await readThrough(
        '622e2f8a|term_results|${_schoolId!}|${_selectedSession!}|${_selectedTerm!}|${_classNameToIdMap[_selectedClass]!}',
        () async => await _supabase
            .from('term_results')
            .select('student_id, principal_remark, average_score')
            .eq('school_id', _schoolId!)
            .eq('academic_session', _selectedSession!)
            .eq('term', _selectedTerm!)
            .eq('class_id', _classNameToIdMap[_selectedClass]!),
      );

      Map<String, dynamic> existingTraits = {
        for (var item in traitsData) item['student_id'].toString(): item,
      };
      // Ratings saved on this phone but not yet uploaded are newer than the
      // server copy, so they are shown instead of it.
      await OfflineQueue.instance.ready();
      for (final r in OfflineQueue.instance.queuedRows('affective_traits')) {
        if (r['academic_session'] == _selectedSession &&
            r['term'] == _selectedTerm &&
            r['class_level'] == _selectedClass) {
          existingTraits[r['student_id'].toString()] = r;
        }
      }
      Map<String, dynamic> existingResults = {
        for (var item in resultsData) item['student_id'].toString(): item,
      };

      _affectiveData.clear();
      for (var s in studentsData) {
        String sId = s['id'].toString();
        var trait = existingTraits[sId];
        var result = existingResults[sId];

        _affectiveData[sId] = {
          'punctuality': trait?['punctuality'] ?? 3,
          'neatness': trait?['neatness'] ?? 3,
          'honesty': trait?['honesty'] ?? 3,
          'peer_relationship': trait?['peer_relationship'] ?? 3,
          'manual_dexterity': trait?['manual_dexterity'] ?? 3,
          'class_teacher_remark': trait?['class_teacher_remark'] ?? "",
          'principal_remark': result?['principal_remark'] ?? "",
          'average_score': (result?['average_score'] as num?)?.toDouble(),
          // The head's remark is kept on the published result, so it can
          // only be saved once this student's result exists.
          'has_result': result != null,
        };
      }

      if (mounted) {
        setState(() {
          _students = List<Map<String, dynamic>>.from(studentsData);
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog("Failed to load students.");
      }
    }
  }

  Future<void> _saveAllTraits() async {
    setState(() => _isLoading = true);
    bool isAdmin = _userRole == 'admin' || _userRole == 'principal';

    if (_isLocked && !isAdmin) {
      setState(() => _isLoading = false);
      showAuthErrorDialog(
        "The results for $_selectedClass ($_selectedTerm, $_selectedSession) have been published, so the ratings can no longer be changed.",
      );
      return;
    }

    final String headTitle = ReportCardData.headTitleFor(_selectedClass ?? "");
    int headWanted = 0;
    int headSaved = 0;
    bool queued = false;
    try {
      // Published (locked): a teacher can no longer change anything here, but
      // the school admin still can, as the database allows (see the
      // affective_traits guard). Before this, the admin's ratings and class
      // teacher's remarks on a published class were skipped without a word.
      if (!_isLocked || isAdmin) {
        // ⚡ One request for the whole class instead of a read plus a write
        // per student. The table has one row per (student, session, term),
        // so "insert, or update the row that is already there" is exactly
        // what the old row-by-row save did, with the same values.
        final payloads = [
          for (final student in _students)
            () {
              final sId = student['id'].toString();
              final data = _affectiveData[sId]!;
              return {
                'school_id': _schoolId,
                'student_id': sId,
                'academic_session': _selectedSession,
                'term': _selectedTerm,
                'class_id': _classNameToIdMap[_selectedClass],
                'class_level': _selectedClass,
                'punctuality': data['punctuality'],
                'neatness': data['neatness'],
                'honesty': data['honesty'],
                'peer_relationship': data['peer_relationship'],
                'manual_dexterity': data['manual_dexterity'],
                'class_teacher_remark': data['class_teacher_remark'],
              };
            }(),
        ];
        const int chunk = 200;
        try {
          for (int i = 0; i < payloads.length; i += chunk) {
            final part =
                payloads.sublist(i, (i + chunk).clamp(0, payloads.length));
            // Saving the same rows again only updates them, so a retry after
            // a bad connection is harmless.
            await retryIdempotent(
              () async => await _supabase.from('affective_traits').upsert(
                    part,
                    onConflict: 'student_id,academic_session,term',
                  ),
              maxAttempts: 2,
              timeout: const Duration(seconds: 20),
            );
          }
          // This save is newer than anything still waiting on the phone.
          await OfflineQueue.instance.dropSuperseded(
            table: 'affective_traits',
            savedRows: payloads,
            keyOf: (r) =>
                '${r['student_id']}|${r['academic_session']}|${r['term']}',
          );
        } catch (e) {
          if (!isTransientError(e)) rethrow;
          // No usable internet: keep the whole class's ratings safely on the
          // phone and upload them automatically later.
          await OfflineQueue.instance.enqueueUpsert(
            label:
                'Ratings and remarks - $_selectedClass ($_selectedSession, $_selectedTerm)',
            table: 'affective_traits',
            onConflict: 'student_id,academic_session,term',
            rows: payloads,
          );
          queued = true;
        }
      }

      // The principal's remarks live on each student's term result. Same
      // updates as before, sent 6 at a time instead of one after another.
      // They need the internet, so they are skipped when it is down.
      if (isAdmin && !queued) {
        headWanted = _students
            .where((st) => (_affectiveData[st['id'].toString()]!['principal_remark'] ?? '')
                .toString()
                .trim()
                .isNotEmpty)
            .length;
        final remarks = <MapEntry<String, String>>[
          for (final student in _students)
            if (_affectiveData[student['id'].toString()]!['has_result'] == true &&
                (_affectiveData[student['id'].toString()]!['principal_remark'] ?? '')
                    .toString()
                    .isNotEmpty)
              MapEntry(
                student['id'].toString(),
                _affectiveData[student['id'].toString()]!['principal_remark']
                    .toString(),
              ),
        ];
        const int parallel = 6;
        for (int i = 0; i < remarks.length; i += parallel) {
          await Future.wait([
            for (final r in remarks.skip(i).take(parallel))
              _supabase
                  .from('term_results')
                  .update({'principal_remark': r.value})
                  .eq('student_id', r.key)
                  .eq('academic_session', _selectedSession!)
                  .eq('term', _selectedTerm!)
                  .eq('class_id', _classNameToIdMap[_selectedClass]!)
                  .select('student_id')
                  .then((rows) => headSaved += rows.length),
          ]);
        }
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              queued
                  ? "No usable internet. The ratings and class teacher's remarks are saved on this phone and will upload automatically.${isAdmin ? " Save again when you are online to save the $headTitle's remarks." : ""}"
                  : headSaved < headWanted
                  ? "Saved. ${headWanted - headSaved} $headTitle's remark${headWanted - headSaved == 1 ? '' : 's'} could not be saved: publish this class's results first, then add them."
                  : "Ratings and remarks saved.",
            ),),
        );
        setState(() => _isLoading = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        if (isResultsLocked(e)) {
          setState(() => _isLocked = true);
          showAuthErrorDialog(
            "The results for $_selectedClass ($_selectedTerm, $_selectedSession) have been published, so the ratings can no longer be changed.",
          );
        } else {
          showAuthErrorDialog("Failed to save traits. Check connection.");
        }
      }
    }
  }

  /// Each student's average score this term: from the published result, or
  /// worked out from the subject scores when the class isn't published yet.
  Future<Map<String, double>> _averages() async {
    final out = <String, double>{};
    final missing = <String>[];
    for (final st in _students) {
      final id = st['id'].toString();
      final a = _affectiveData[id]?['average_score'] as double?;
      if (a != null) {
        out[id] = a;
      } else {
        missing.add(id);
      }
    }
    if (missing.isEmpty) return out;
    final rows = await readThrough(
      'remark-fill|exam_scores|${_schoolId!}|${_selectedSession!}|${_selectedTerm!}|${_classNameToIdMap[_selectedClass]!}',
      () async => await _supabase
          .from('exam_scores')
          .select('student_id, total_score')
          .eq('school_id', _schoolId!)
          .eq('academic_session', _selectedSession!)
          .eq('term', _selectedTerm!)
          .eq('class_id', _classNameToIdMap[_selectedClass]!),
    );
    final totals = <String, List<num?>>{};
    for (final r in rows) {
      totals.putIfAbsent(r['student_id'].toString(), () => []).add(r['total_score'] as num?);
    }
    for (final id in missing) {
      final avg = RemarkBands.averageOf(totals[id] ?? const []);
      if (avg != null) out[id] = avg;
    }
    return out;
  }

  /// Lets the school admin fill one remark for every student, or a remark by
  /// each student's average score. It only fills the boxes on this phone:
  /// nothing is saved until the admin checks them and taps Save.
  Future<void> _openFillRemarks(String headTitle) async {
    int target = 0; // 0 = form teacher's remark, 1 = head's remark
    int mode = 0; // 0 = same for everyone, 1 = by average score
    bool keepTyped = true;
    final sameCtrl = TextEditingController();
    final bands = [
      for (final b in RemarkBands.defaults)
        (
          TextEditingController(text: b.min.toStringAsFixed(0)),
          TextEditingController(text: b.text),
        ),
    ];
    final headReady = _students
        .where((st) => _affectiveData[st['id'].toString()]?['has_result'] == true)
        .length;

    final apply = await showTSheet<bool>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final d = TD.dark(ctx);
          return SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 16),
                Text("Fill remarks for $_selectedClass", style: TD.t(d).copyWith(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                TSegmented(
                  labels: ["Form teacher's", "$headTitle's"],
                  index: target,
                  onChanged: (i) => setSheet(() => target = i),
                ),
                if (target == 1 && headReady < _students.length) ...[
                  const SizedBox(height: 8),
                  TNotice(
                    "$headReady of ${_students.length} students have published results, so only they can get the $headTitle's remark.",
                    tone: TTone.warning,
                  ),
                ],
                const SizedBox(height: 12),
                TSegmented(
                  labels: const ["Same for everyone", "By average score"],
                  index: mode,
                  onChanged: (i) => setSheet(() => mode = i),
                ),
                const SizedBox(height: 12),
                if (mode == 0)
                  TextField(
                    controller: sameCtrl,
                    textCapitalization: TextCapitalization.sentences,
                    maxLines: 2,
                    decoration: InputDecoration(labelText: "Remark for every student", fillColor: TD.bg(d)),
                  )
                else ...[
                  Text("A student gets the remark of the highest score they reach.", style: TD.u(d, size: 13)),
                  const SizedBox(height: 8),
                  for (final b in bands)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 78,
                            child: TextField(
                              controller: b.$1,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: InputDecoration(labelText: "From", fillColor: TD.bg(d)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: b.$2,
                              textCapitalization: TextCapitalization.sentences,
                              decoration: InputDecoration(labelText: "Remark", fillColor: TD.bg(d)),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: keepTyped,
                  onChanged: (v) => setSheet(() => keepTyped = v),
                  title: Text("Keep remarks already typed", style: TD.t(d).copyWith(fontSize: 14.5)),
                  subtitle: Text(
                    keepTyped ? "Only empty remarks are filled." : "Every remark is replaced.",
                    style: TD.u(d, size: 12.5),
                  ),
                ),
                const SizedBox(height: 8),
                TButton("Fill remarks", onPressed: () => Navigator.pop(ctx, true)),
                const SizedBox(height: 8),
                TButton("Cancel", secondary: true, height: 48, onPressed: () => Navigator.pop(ctx, false)),
              ],
            ),
          );
        },
      ),
    );
    if (apply != true || !mounted) return;

    final key = target == 0 ? 'class_teacher_remark' : 'principal_remark';
    Map<String, double> averages = const {};
    final parsedBands = [
      for (final b in bands)
        if (double.tryParse(b.$1.text.trim()) != null)
          RemarkBand(double.parse(b.$1.text.trim()), b.$2.text),
    ];
    if (mode == 0 && sameCtrl.text.trim().isEmpty) {
      showTSnack(context, "Type the remark first.", error: true);
      return;
    }
    if (mode == 1) {
      try {
        averages = await _averages();
      } catch (_) {
        if (mounted) showTSnack(context, "Could not read the scores. Check the internet and try again.", error: true);
        return;
      }
    }

    int filled = 0, kept = 0, noScore = 0, notPublished = 0;
    for (final st in _students) {
      final id = st['id'].toString();
      final data = _affectiveData[id]!;
      if (target == 1 && data['has_result'] != true) {
        notPublished++;
        continue;
      }
      if (keepTyped && (data[key] ?? '').toString().trim().isNotEmpty) {
        kept++;
        continue;
      }
      final String? text = mode == 0
          ? sameCtrl.text.trim()
          : RemarkBands.remarkFor(averages[id], parsedBands);
      if (text == null) {
        noScore++;
        continue;
      }
      data[key] = text;
      filled++;
    }
    if (!mounted) return;
    setState(() => _fillVersion++);
    final notes = [
      if (kept > 0) "$kept kept as typed",
      if (noScore > 0) "$noScore with no scores left empty",
      if (notPublished > 0) "$notPublished without published results left empty",
    ];
    showTSnack(
      context,
      "Filled $filled remark${filled == 1 ? '' : 's'}${notes.isEmpty ? '' : ' (${notes.join(', ')})'}. Check them, then tap Save.",
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = TD.dark(context);
    final bool isAdmin = _userRole == 'admin' || _userRole == 'principal';

    // The same rule the report card uses, so the label here matches it.
    final String headTitle = ReportCardData.headTitleFor(_selectedClass ?? "");

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            TTag(_selectedSession ?? "No session", tone: TTone.info, icon: Icons.event_rounded),
            TTag(_selectedTerm ?? "No term", tone: TTone.info, icon: Icons.schedule_rounded),
          ],
        ),
        const SizedBox(height: 12),
        if (_activeClasses.isNotEmpty)
          TDropdown<String>(
            label: "Class",
            icon: Icons.class_rounded,
            items: _activeClasses,
            value: _selectedClass,
            onChanged: (val) {
              setState(() {
                _selectedClass = val;
                if (val != null) {
                  _selectedSession = _globalSession;
                  _selectedTerm = _globalTerm;
                }
              });
              _fetchStudentsAndTraits();
            },
          ),
        if (isAdmin && _selectedClass != null)
          TNotice(
            "$headTitle remarks only save for students whose results are published in the broadsheet.",
            tone: TTone.warning,
            icon: Icons.info_outline_rounded,
          ),
        if (isAdmin && !_isLoading && _students.isNotEmpty) ...[
          const SizedBox(height: 10),
          TButton(
            "Fill remarks for the whole class",
            icon: Icons.auto_fix_high_rounded,
            secondary: true,
            height: 48,
            onPressed: () => _openFillRemarks(headTitle),
          ),
          const SizedBox(height: 6),
        ],
        if (!_isLoading && _students.isNotEmpty) TLabel("${_students.length} students"),
      ],
    );

    Widget? empty;
    if (_isLoading) {
      empty = Padding(
        padding: const EdgeInsets.only(top: 60),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2.6, color: TD.ink(isDark))),
      );
    } else if (_students.isEmpty) {
      empty = const TEmpty(
        icon: Icons.psychology_alt_rounded,
        title: "Pick a class",
        message: "Rate each student's behaviour and add remarks for the report card.",
      );
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 6),
              child: THeader(title: "Behaviour and remarks"),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: SyncStatusBanner(),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                itemCount: 1 + (empty == null ? _students.length : 1),
                itemBuilder: (context, i) {
                  Widget child;
                  if (i == 0) {
                    child = header;
                  } else if (empty != null) {
                    child = empty;
                  } else {
                    final s = _students[i - 1];
                    child = _buildStudentTraitCard(
                      s['id'].toString(),
                      "${s['last_name']} ${s['first_name']}",
                      headTitle,
                      isAdmin,
                      isDark,
                    );
                  }
                  return TMaxWidth(maxWidth: 800, child: child);
                },
              ),
            ),
            if (_students.isNotEmpty)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: TMaxWidth(
                    maxWidth: 800,
                    child: TButton(
                      "Save",
                      icon: Icons.save_rounded,
                      onPressed: _isLoading ? null : _saveAllTraits,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  static const _traits = [
    ("Punctuality", 'punctuality'),
    ("Neatness", 'neatness'),
    ("Honesty", 'honesty'),
    ("Peer relationship", 'peer_relationship'),
    ("Manual dexterity", 'manual_dexterity'),
  ];

  Widget _buildStudentTraitCard(String sId, String name, String headTitle, bool isAdmin, bool isDark) {
    final data = _affectiveData[sId]!;
    final bool hasRemark = (data['class_teacher_remark'] ?? '').toString().trim().isNotEmpty;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: TD.card(isDark), borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          leading: TAvatar(name: name, size: 40),
          iconColor: TD.ink(isDark),
          collapsedIconColor: TD.muted(isDark),
          title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TD.t(isDark).copyWith(fontSize: 15)),
          subtitle: Text(
            hasRemark ? "Remark added" : "Tap to rate and add remarks",
            style: TD.u(isDark, size: 12.5).copyWith(color: hasRemark ? TD.success(isDark) : null),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            for (final t in _traits) _buildRatingRow(t.$1, sId, t.$2, isDark),
            const SizedBox(height: 10),
            TextFormField(
              key: ValueKey('teacher-$sId-$_fillVersion'),
              initialValue: data['class_teacher_remark'],
              textCapitalization: TextCapitalization.sentences,
              onChanged: (val) => _affectiveData[sId]!['class_teacher_remark'] = val,
              maxLines: 2,
              decoration: InputDecoration(labelText: "Form teacher's remark", fillColor: TD.bg(isDark)),
            ),
            const SizedBox(height: 10),
            Builder(builder: (context) {
              // Saved on the student's published result, so it opens once
              // the class's results are published in the broadsheet.
              final bool canWrite = isAdmin && data['has_result'] == true;
              return TextFormField(
                key: ValueKey('head-$sId-$_fillVersion'),
                initialValue: data['principal_remark'],
                textCapitalization: TextCapitalization.sentences,
                onChanged: canWrite ? (val) => _affectiveData[sId]!['principal_remark'] = val : null,
                readOnly: !canWrite,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: "$headTitle's remark",
                  helperText: isAdmin && !canWrite ? "Publish this class's results first" : null,
                  fillColor: TD.bg(isDark),
                  suffixIcon: !canWrite ? Icon(Icons.lock_outline_rounded, color: TD.muted(isDark), size: 18) : null,
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildRatingRow(String title, String sId, String key, bool isDark) {
    final int currentValue = _affectiveData[sId]![key];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(child: Text(title, style: TD.t(isDark).copyWith(fontSize: 14, fontWeight: FontWeight.w500))),
          for (int v = 1; v <= 5; v++)
            GestureDetector(
              onTap: () => setState(() => _affectiveData[sId]![key] = v),
              child: Container(
                width: 34,
                height: 34,
                margin: const EdgeInsets.only(left: 5),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: v == currentValue ? TD.ink(isDark) : TD.bg(isDark),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  "$v",
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: v == currentValue ? TD.onInk(isDark) : TD.ink(isDark),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
