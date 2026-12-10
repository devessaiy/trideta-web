import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/services/read_through.dart';
import 'package:trideta_v2/utils/resilient_request.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/utils/subscription_guard.dart';
import 'package:trideta_v2/services/offline_queue.dart';
import 'package:trideta_v2/widgets/sync_status_banner.dart';
import 'package:trideta_v2/services/app_activity_logger.dart'; // 🚨 INJECTED LOGGER
import 'package:trideta_v2/utils/db_messages.dart';

// --- MODELS --- //
class StudentScore {
  final String id;
  final String name;
  final String admissionNo;
  String? resultId;

  double caAttendance;
  double caAssignment;
  double caMidterm;
  double examScore;

  StudentScore({
    required this.id,
    required this.name,
    required this.admissionNo,
    this.resultId,
    this.caAttendance = 0,
    this.caAssignment = 0,
    this.caMidterm = 0,
    this.examScore = 0,
  });

  double get total => caAttendance + caAssignment + caMidterm + examScore;

  /// The value of one score column (see ScorePart.key).
  double valueOf(String key) {
    switch (key) {
      case 'ca_attendance':
        return caAttendance;
      case 'ca_assignment':
        return caAssignment;
      case 'ca_midterm':
        return caMidterm;
      default:
        return examScore;
    }
  }

  void setValue(String key, double v) {
    switch (key) {
      case 'ca_attendance':
        caAttendance = v;
      case 'ca_assignment':
        caAssignment = v;
      case 'ca_midterm':
        caMidterm = v;
      default:
        examScore = v;
    }
  }

  String get grade {
    if (total >= 75) return 'A';
    if (total >= 65) return 'B';
    if (total >= 50) return 'C';
    if (total >= 40) return 'D';
    if (total >= 35) return 'E';
    return 'F';
  }

  String get remark {
    if (total >= 75) return 'Excellent';
    if (total >= 65) return 'Very Good';
    if (total >= 50) return 'Credit';
    if (total >= 40) return 'Pass';
    if (total >= 35) return 'Poor';
    return 'Fail';
  }
}

/// One part of a subject's score (e.g. "1st CA", max 20), mapped onto one of
/// the four score columns. Comes from the school's result method.
class ScorePart {
  final String key; // ca_attendance, ca_assignment, ca_midterm or exam_score
  final String label;
  final double max;

  const ScorePart(this.key, this.label, this.max);

  static const List<ScorePart> standard = [
    ScorePart('ca_attendance', 'Attendance', 5),
    ScorePart('ca_assignment', 'Assignment', 10),
    ScorePart('ca_midterm', 'Mid-Term', 25),
    ScorePart('exam_score', 'Exam', 60),
  ];

  static List<ScorePart> fromJson(dynamic parts) {
    if (parts is! List || parts.isEmpty) return standard;
    final out = <ScorePart>[];
    for (final p in parts) {
      if (p is! Map) continue;
      final key = (p['key'] ?? '').toString();
      final max = (p['max'] is num) ? (p['max'] as num).toDouble() : 0.0;
      if (key.isEmpty || max <= 0) continue;
      out.add(ScorePart(key, (p['label'] ?? key).toString(), max));
    }
    return out.isEmpty ? standard : out;
  }

  /// Short label for the input box, e.g. "1st CA (20)".
  String get inputLabel {
    final m = max == max.roundToDouble()
        ? max.toStringAsFixed(0)
        : max.toStringAsFixed(1);
    return "$label ($m)";
  }
}

class ResultComputationScreen extends StatefulWidget {
  const ResultComputationScreen({super.key});

  @override
  State<ResultComputationScreen> createState() =>
      _ResultComputationScreenState();
}

class _ResultComputationScreenState extends State<ResultComputationScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  bool _isLoading = true;
  bool _isSaving = false;

  String? _schoolId;
  String? _userId;
  String _userRole = 'teacher';

  late List<String> _sessions;
  final List<String> _terms = ['1st Term', '2nd Term', '3rd Term'];
  String? _selectedSession;
  String? _selectedTerm;

  String? _globalSession;
  String? _globalTerm;

  List<Map<String, dynamic>> _activeClasses = [];
  List<Map<String, dynamic>> _classSubjects = [];

  String? _selectedClassId;
  String? _selectedClassName;

  String? _selectedSubjectId;
  String? _selectedSubjectName;

  List<StudentScore> _students = [];

  final Map<String, List<FocusNode>> _focusNodes = {};
  final Map<String, List<TextEditingController>> _controllers = {};

  /// The parts a subject's score is made of, from the school's result
  /// method (standard: Attendance 5, Assignment 10, Mid-Term 25, Exam 60).
  List<ScorePart> _parts = ScorePart.standard;

  /// True when this class's results for the chosen term are published
  /// (and so locked: nobody can change them).
  bool _isLocked = false;

  @override
  void initState() {
    super.initState();
    _sessions = _generateDynamicSessions();
    OfflineQueue.instance.start();
    _fetchInitialData();
  }

  @override
  void dispose() {
    for (var nodes in _focusNodes.values) {
      for (var node in nodes) {
        node.dispose();
      }
    }
    for (var ctrls in _controllers.values) {
      for (var ctrl in ctrls) {
        ctrl.dispose();
      }
    }
    super.dispose();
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
      _userId = user.id;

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

      // The school's result method (which parts, and their maximum marks).
      try {
        final parts = await readThrough(
          'resultparts|${_schoolId!}',
          () async => await _supabase.rpc(
            'school_result_parts',
            params: {'p_school_id': _schoolId},
          ),
          fresh: const Duration(minutes: 10),
        );
        _parts = ScorePart.fromJson(parts);
      } catch (_) {
        _parts = ScorePart.standard;
      }

      if (!_sessions.contains(_globalSession)) {
        _sessions.add(_globalSession!);
      }

      List<Map<String, dynamic>> fetchedClasses = [];

      final allClasses = await readThrough(
        'a623c3c2|classes|${_schoolId!}',
        () async => await _supabase
            .from('classes')
            .select('id, name')
            .eq('school_id', _schoolId!)
            .order('list_order', ascending: true),
        fresh: const Duration(minutes: 2),
      );

      if (_userRole == 'admin' || _userRole == 'principal') {
        fetchedClasses = List<Map<String, dynamic>>.from(allClasses);
      } else {
        final assignments = await readThrough(
          'dab6aead|staff_assignments|${user.id}',
          () async => await _supabase
              .from('staff_assignments')
              .select('class_assigned')
              .eq('staff_id', user.id),
          fresh: const Duration(minutes: 2),
        );

        final Set<String> assignedClasses = {};
        for (var a in assignments) {
          if (a['class_assigned'] != null) {
            assignedClasses.add(a['class_assigned'].toString());
          }
        }

        for (var c in allClasses) {
          if (assignedClasses.contains(c['id'].toString()) ||
              assignedClasses.contains(c['name'].toString())) {
            fetchedClasses.add(c);
          }
        }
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
        showAuthErrorDialog("Init Error: $e");
      }
    }
  }

  Future<void> _fetchSubjectsForClass(String classId) async {
    setState(() {
      _isLoading = true;
      _selectedSubjectId = null;
      _selectedSubjectName = null;
      _classSubjects = [];
      _students = [];
      _focusNodes.clear();
      _controllers.clear();
    });

    try {
      List<Map<String, dynamic>> subjects = [];

      final allSubjects = await readThrough(
        '6389e4f8|class_subjects|${_schoolId!}|$classId',
        () async => await _supabase
            .from('class_subjects')
            .select('id, subject_name')
            .eq('school_id', _schoolId!)
            .eq('class_id', classId)
            .order('subject_name'),
        fresh: const Duration(minutes: 2),
      );

      if (_userRole == 'admin' || _userRole == 'principal') {
        subjects = List<Map<String, dynamic>>.from(allSubjects);
      } else {
        final assignments = await readThrough(
          '170af377|staff_assignments|${_userId!}',
          () async => await _supabase
              .from('staff_assignments')
              .select('class_assigned, subject_assigned')
              .eq('staff_id', _userId!),
          fresh: const Duration(minutes: 2),
        );

        final Set<String> assignedSubjects = {};
        bool isFormMasterForThisClass = false;

        for (var a in assignments) {
          String? cAssigned = a['class_assigned']?.toString();
          if (cAssigned == classId || cAssigned == _selectedClassName) {
            if (a['subject_assigned'] != null) {
              assignedSubjects.add(a['subject_assigned'].toString());
            } else {
              isFormMasterForThisClass = true;
            }
          }
        }

        if (isFormMasterForThisClass) {
          subjects = List<Map<String, dynamic>>.from(allSubjects);
        } else {
          for (var s in allSubjects) {
            if (assignedSubjects.contains(s['id'].toString()) ||
                assignedSubjects.contains(s['subject_name'].toString())) {
              subjects.add(s);
            }
          }
        }
      }

      if (mounted) {
        setState(() {
          _classSubjects = subjects;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog("Subject Fetch Error: $e");
      }
    }
  }

  Map<String, dynamic> _scoreToJson(StudentScore s) => {
    'id': s.id,
    'name': s.name,
    'admissionNo': s.admissionNo,
    'resultId': s.resultId,
    'ca1': s.caAttendance,
    'ca2': s.caAssignment,
    'ca3': s.caMidterm,
    'exam': s.examScore,
  };

  StudentScore _scoreFromJson(Map<String, dynamic> j) => StudentScore(
    id: j['id'].toString(),
    name: (j['name'] ?? '').toString(),
    admissionNo: (j['admissionNo'] ?? 'N/A').toString(),
    resultId: j['resultId']?.toString(),
    caAttendance: (j['ca1'] as num?)?.toDouble() ?? 0,
    caAssignment: (j['ca2'] as num?)?.toDouble() ?? 0,
    caMidterm: (j['ca3'] as num?)?.toDouble() ?? 0,
    examScore: (j['exam'] as num?)?.toDouble() ?? 0,
  );

  /// Shows scores that are saved on the phone but not yet uploaded on top of
  /// the server copy, so the latest entries are never hidden.
  Future<void> _applyQueuedScores(List<StudentScore> list) async {
    await OfflineQueue.instance.ready();
    final byStudent = {for (final s in list) s.id: s};
    for (final r in OfflineQueue.instance.queuedRows('exam_scores')) {
      if (r['academic_session'] != _selectedSession ||
          r['term'] != _selectedTerm ||
          r['subject_name'] != _selectedSubjectName) {
        continue;
      }
      final s = byStudent[r['student_id'].toString()];
      if (s == null) continue;
      s.resultId = r['id']?.toString();
      s.caAttendance =
          double.tryParse(r['ca_attendance']?.toString() ?? '') ??
          s.caAttendance;
      s.caAssignment =
          double.tryParse(r['ca_assignment']?.toString() ?? '') ??
          s.caAssignment;
      s.caMidterm =
          double.tryParse(r['ca_midterm']?.toString() ?? '') ?? s.caMidterm;
      s.examScore =
          double.tryParse(r['exam_score']?.toString() ?? '') ?? s.examScore;
    }
  }

  Future<void> _fetchStudentsAndScores() async {
    if (_selectedClassId == null || _selectedSubjectId == null) return;

    setState(() {
      _isLoading = true;
      _focusNodes.clear();
      _controllers.clear();
    });

    final cacheKey =
        'scores:$_schoolId:$_selectedClassId:$_selectedSubjectName:$_selectedSession:$_selectedTerm';

    // Published results are locked: show them read-only.
    try {
      final pub = await _supabase
          .from('result_publications')
          .select('class_id')
          .eq('school_id', _schoolId!)
          .eq('class_id', _selectedClassId!)
          .eq('academic_session', _selectedSession!)
          .eq('term', _selectedTerm!)
          .limit(1);
      _isLocked = pub.isNotEmpty;
    } catch (_) {
      // Offline: keep the last known state; the database refuses changes to
      // published results anyway.
    }

    try {
      final studentsData = await retryRead(
        () async => await _supabase
            .from('students')
            .select('id, first_name, last_name, admission_no')
            .eq('school_id', _schoolId!)
            .eq('class_id', _selectedClassId!)
            .eq('is_active', true)
            .order('first_name'),
        maxAttempts: 2,
        timeout: const Duration(seconds: 15),
      );

      List<String> validStudentIds = studentsData
          .map((s) => s['id'].toString())
          .toList();

      Map<String, Map<String, dynamic>> existingScoreMap = {};

      if (validStudentIds.isNotEmpty) {
        final existingScoresData = await retryRead(
          () async => await _supabase
              .from('exam_scores')
              .select(
                'id, student_id, ca_attendance, ca_assignment, ca_midterm, exam_score',
              )
              .eq('school_id', _schoolId!)
              .inFilter('student_id', validStudentIds)
              .eq('academic_session', _selectedSession!)
              .eq('term', _selectedTerm!)
              .eq('subject_name', _selectedSubjectName!),
          maxAttempts: 2,
          timeout: const Duration(seconds: 15),
        );

        for (var score in existingScoresData) {
          existingScoreMap[score['student_id'].toString()] = score;
        }
      }

      final List<StudentScore> combinedList = [];
      for (var student in studentsData) {
        final String sId = student['id'].toString();
        final existing = existingScoreMap[sId];

        combinedList.add(
          StudentScore(
            id: sId,
            name: "${student['first_name']} ${student['last_name']}",
            admissionNo: student['admission_no'] ?? 'N/A',
            resultId: existing?['id'],
            caAttendance:
                double.tryParse(
                  existing?['ca_attendance']?.toString() ?? '0',
                ) ??
                0,
            caAssignment:
                double.tryParse(
                  existing?['ca_assignment']?.toString() ?? '0',
                ) ??
                0,
            caMidterm:
                double.tryParse(existing?['ca_midterm']?.toString() ?? '0') ??
                0,
            examScore:
                double.tryParse(existing?['exam_score']?.toString() ?? '0') ??
                0,
          ),
        );
      }

      // Keep a copy of this list on the phone (as the server has it), then
      // show any unsent entries on top.
      await LocalCache.put(cacheKey, combinedList.map(_scoreToJson).toList());
      await _applyQueuedScores(combinedList);

      if (mounted) {
        setState(() {
          _students = combinedList;
          _isLoading = false;
        });
      }
    } catch (e) {
      // No internet: reopen the last copy saved on this phone, if any.
      final cached = await LocalCache.get(cacheKey);
      if (cached is List && cached.isNotEmpty) {
        final list = cached
            .map((j) => _scoreFromJson(Map<String, dynamic>.from(j as Map)))
            .toList();
        await _applyQueuedScores(list);
        if (mounted) {
          setState(() {
            _students = list;
            _isLoading = false;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                "You are offline. Showing the last saved list. Scores you enter will upload when you are back online.",
              ),
              backgroundColor: Colors.orange,
            ),
          );
        }
        return;
      }
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog("Failed to load student list.");
      }
    }
  }

  Future<void> _saveAllScores() async {
    if (_selectedClassId == null ||
        _selectedSubjectId == null ||
        _students.isEmpty) {
      return;
    }

    if (_isLocked) {
      showAuthErrorDialog(
        "The results for $_selectedClassName ($_selectedTerm, $_selectedSession) have been published, so the scores can no longer be changed. Contact Trideta IT Support if a published score is wrong.",
      );
      return;
    }

    // Each part must be within the school's maximum (the database checks too).
    for (final s in _students) {
      for (final p in _parts) {
        final v = s.valueOf(p.key);
        if (v < 0 || v > p.max) {
          showAuthErrorDialog(
            "${s.name}: ${p.label} must be between 0 and ${p.inputLabel.split('(').last.replaceAll(')', '')}.",
          );
          return;
        }
      }
    }

    final subGuard = SubscriptionGuard();
    bool canProceed = await subGuard.canPerformAction(context);

    if (!canProceed) return;

    setState(() => _isSaving = true);

    try {
      final List<Map<String, dynamic>> allRows = [];

      for (var s in _students) {
        // Existing rows keep their id. New rows get an id now and keep it
        // even if this save fails, so tapping Save again can never create
        // a second copy of the same score.
        s.resultId ??= newRequestId();

        allRows.add({
          'id': s.resultId,
          'school_id': _schoolId,
          'student_id': s.id,
          'academic_session': _selectedSession,
          'term': _selectedTerm,
          'class_id': _selectedClassId,
          'subject_id': _selectedSubjectId,
          'class_level': _selectedClassName,
          'subject_name': _selectedSubjectName,
          'ca_attendance': s.caAttendance,
          'ca_assignment': s.caAssignment,
          'ca_midterm': s.caMidterm,
          'exam_score': s.examScore,
          'total_score': s.total,
          'grade': s.grade,
          'remark': s.remark,
          'recorded_by': _supabase.auth.currentUser!.id,
          'updated_at': DateTime.now().toIso8601String(),
        });
      }

      // ONE request for every row: either all the scores are saved or none
      // are, and repeating it after a bad connection is harmless.
      bool queued = false;
      try {
        await retryIdempotent(
          () async => await _supabase
              .from('exam_scores')
              .upsert(allRows, onConflict: 'id'),
          maxAttempts: 2,
          timeout: const Duration(seconds: 20),
        );
        // This save is newer than anything still waiting on the phone.
        await OfflineQueue.instance.dropSuperseded(
          table: 'exam_scores',
          savedRows: allRows,
          keyOf: (r) => r['id'].toString(),
        );
      } catch (e) {
        if (!isTransientError(e)) rethrow;
        // No usable internet: keep it safely on the phone and upload later.
        await OfflineQueue.instance.enqueueUpsert(
          label:
              'Scores - $_selectedClassName, $_selectedSubjectName ($_selectedSession, $_selectedTerm)',
          table: 'exam_scores',
          onConflict: 'id',
          rows: allRows,
        );
        queued = true;
      }

      // 🚨 INJECTED LOGGER
      if (!queued && _schoolId != null) {
        AppActivityLogger.log(
          schoolId: _schoolId!,
          module: 'academics',
          action: 'save_subject_scores',
        );
      }

      if (mounted) {
        showSuccessDialog(
          queued ? "Saved on this phone" : "Success",
          queued
              ? "There is no usable internet right now. The scores for $_selectedClassName - $_selectedSubjectName are saved on this phone and will upload automatically."
              : "All scores for $_selectedClassName - $_selectedSubjectName have been saved securely.",
        );
        await _fetchStudentsAndScores();
      }
    } catch (e) {
      if (mounted) {
        if (isResultsLocked(e)) {
          setState(() => _isLocked = true);
          showAuthErrorDialog(
            "The results for $_selectedClassName ($_selectedTerm, $_selectedSession) have been published, so the scores can no longer be changed. Contact Trideta IT Support if a published score is wrong.",
          );
        } else {
          showAuthErrorDialog(
            "The scores were not saved: ${friendlyDbMessage(e)}",
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = TD.dark(context);

    final picker = Column(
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
        TFieldPair(
          minFieldWidth: 200,
          first: TDropdown<String>(
            label: "Class",
            icon: Icons.class_rounded,
            items: _activeClasses.map((c) => c['id'].toString()).toList(),
            itemLabel: (id) => (_activeClasses.firstWhere(
              (c) => c['id'].toString() == id,
              orElse: () => {'name': id},
            )['name'] ?? id).toString(),
            value: _selectedClassId,
            onChanged: (val) {
              if (val != null) {
                final cls = _activeClasses.firstWhere((c) => c['id'].toString() == val);
                setState(() {
                  _selectedClassId = val;
                  _selectedClassName = cls['name'];
                  _selectedSession = _globalSession;
                  _selectedTerm = _globalTerm;
                });
                _fetchSubjectsForClass(val);
              }
            },
          ),
          second: TDropdown<String>(
            label: "Subject",
            icon: Icons.menu_book_rounded,
            items: _classSubjects.map((s) => s['id'].toString()).toList(),
            itemLabel: (id) => (_classSubjects.firstWhere(
              (s) => s['id'].toString() == id,
              orElse: () => {'subject_name': id},
            )['subject_name'] ?? id).toString(),
            value: _selectedSubjectId,
            onChanged: (val) {
              if (val != null) {
                final subName = _classSubjects.firstWhere((s) => s['id'].toString() == val)['subject_name'];
                setState(() {
                  _selectedSubjectId = val;
                  _selectedSubjectName = subName;
                });
                _fetchStudentsAndScores();
              }
            },
          ),
        ),
        const SizedBox(height: 4),
        const SyncStatusBanner(),
      ],
    );

    Widget content;
    final bool showCards = !_isLoading && _selectedClassId != null && _selectedSubjectId != null && _students.isNotEmpty;
    if (_isLoading) {
      content = Padding(
        padding: const EdgeInsets.only(top: 60),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2.6, color: TD.ink(isDark))),
      );
    } else if (_selectedClassId == null || _selectedSubjectId == null) {
      content = const TEmpty(
        icon: Icons.edit_note_rounded,
        title: "Pick a class and subject",
        message: "The students appear here so you can enter their scores.",
      );
    } else if (_students.isEmpty) {
      content = const TEmpty(icon: Icons.groups_rounded, title: "No students in this class");
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_isLocked)
            const TNotice(
              "Results for this term are published, so scores are locked.",
              title: "Published and locked",
              tone: TTone.warning,
              icon: Icons.lock_rounded,
            ),
          TLabel(
            "${_selectedSubjectName ?? 'Scores'} · ${_students.length} students",
          ),
        ],
      );
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 6),
              child: THeader(title: "Enter scores"),
            ),
            Expanded(
              // Lazy list: only the student cards on screen are built.
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                itemCount: 1 + (showCards ? _students.length : 0),
                itemBuilder: (context, i) => TMaxWidth(
                  maxWidth: 800,
                  child: i == 0
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [picker, content],
                        )
                      : _buildStudentGradeCard(_students[i - 1], i - 1, isDark, TD.ink(isDark)),
                ),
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
                      _isLocked ? "Published and locked" : "Save scores",
                      icon: _isLocked ? Icons.lock_rounded : Icons.save_rounded,
                      loading: _isSaving,
                      onPressed: (_isSaving || _isLocked) ? null : _saveAllScores,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildStudentGradeCard(StudentScore s, int index, bool isDark, Color primaryColor) {
    if (!_controllers.containsKey(s.id)) {
      String fmt(double val) {
        if (val == 0) return "";
        String str = val.toStringAsFixed(1);
        return str.endsWith(".0") ? str.substring(0, str.length - 2) : str;
      }

      _controllers[s.id] = [
        TextEditingController(text: fmt(s.caAttendance)),
        TextEditingController(text: fmt(s.caAssignment)),
        TextEditingController(text: fmt(s.caMidterm)),
        TextEditingController(text: fmt(s.examScore)),
      ];
    }
    if (!_focusNodes.containsKey(s.id)) {
      _focusNodes[s.id] = List.generate(4, (_) => FocusNode());
    }

    final ctrls = _controllers[s.id]!;
    final nodes = _focusNodes[s.id]!;
    final tone = _gradeTone(s.grade);

    return TCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              TChip(letter: "${index + 1}", size: 38, child: Text("${index + 1}", style: TD.h(isDark, size: 14))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TD.t(isDark).copyWith(fontSize: 15)),
                    Text(s.admissionNo, style: TD.u(isDark, size: 12.5)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: TD.toneBg(tone, isDark) == TD.card(isDark) ? TD.chip(isDark) : TD.toneBg(tone, isDark),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: s.total.toStringAsFixed(1), style: TD.h(isDark, size: 15)),
                      TextSpan(
                        text: "  ${s.grade}",
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: TD.toneFg(tone, isDark)),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              for (int i = 0; i < _parts.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  flex: _parts[i].key == 'exam_score' ? 2 : 1,
                  child: _buildScoreInput(
                    label: _parts[i].inputLabel,
                    ctrl: ctrls[_columnIndex(_parts[i].key)],
                    focusNode: nodes[_columnIndex(_parts[i].key)],
                    maxVal: _parts[i].max,
                    isDark: isDark,
                    enabled: !_isLocked,
                    onChanged: (val) => setState(() => s.setValue(_parts[i].key, val)),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildScoreInput({
    required String label,
    required TextEditingController ctrl,
    required FocusNode focusNode,
    required double maxVal,
    required bool isDark,
    required Function(double) onChanged,
    bool enabled = true,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TD.u(isDark, size: 11.5)),
        const SizedBox(height: 4),
        SizedBox(
          height: 44,
          child: TextField(
            controller: ctrl,
            focusNode: focusNode,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: TD.ink(isDark)),
            decoration: InputDecoration(
              fillColor: TD.bg(isDark),
              contentPadding: EdgeInsets.zero,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              disabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: TD.ink(isDark), width: 1.4),
              ),
            ),
            onChanged: (val) {
              double num = double.tryParse(val) ?? 0;
              if (num > maxVal) {
                num = maxVal;
                ctrl.text = maxVal.toStringAsFixed(0);
                ctrl.selection = TextSelection.fromPosition(TextPosition(offset: ctrl.text.length));
              }
              onChanged(num);
            },
          ),
        ),
      ],
    );
  }

  /// Position of a score column in each student's list of input boxes.
  int _columnIndex(String key) {
    switch (key) {
      case 'ca_attendance':
        return 0;
      case 'ca_assignment':
        return 1;
      case 'ca_midterm':
        return 2;
      default:
        return 3;
    }
  }

  TTone _gradeTone(String grade) {
    switch (grade) {
      case 'A':
        return TTone.success;
      case 'B':
        return TTone.info;
      case 'C':
      case 'D':
        return TTone.warning;
      case 'E':
      case 'F':
        return TTone.danger;
      default:
        return TTone.neutral;
    }
  }
}
