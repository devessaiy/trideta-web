import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/services/read_through.dart';
import 'package:trideta_v2/utils/resilient_request.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';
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
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color bgColor = isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC);
    Color cardColor = isDark ? const Color(0xFF1E1E1E) : Colors.white;
    Color primaryColor = Theme.of(context).primaryColor;
    Color textColor = isDark ? Colors.white : const Color(0xFF1A1A2E);

    Widget mainContent = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.only(
              left: 10,
              top: 16,
              bottom: 16,
              right: 24,
            ),
            child: Row(
              children: [
                BackButton(color: textColor),
                const SizedBox(width: 4),
                Text(
                  "Result Computation",
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    color: textColor,
                    letterSpacing: -0.5,
                  ),
                ),
              ],
            ),
          ),
        ),

        Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          decoration: BoxDecoration(
            color: cardColor,
            border: Border(
              bottom: BorderSide(
                color: isDark ? Colors.white10 : Colors.grey.shade200,
                width: 1,
              ),
            ),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _buildInfoField(
                      "Academic Session",
                      _selectedSession ?? "--",
                      isDark,
                      primaryColor,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildInfoField(
                      "Current Term",
                      _selectedTerm ?? "--",
                      isDark,
                      primaryColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: _buildClassDropdown(
                      hint: "Select Class",
                      value: _selectedClassId,
                      items: _activeClasses,
                      isDark: isDark,
                      primaryColor: primaryColor,
                      onChanged: (val) {
                        if (val != null) {
                          final cls = _activeClasses.firstWhere(
                            (c) => c['id'].toString() == val,
                          );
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
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildSubjectDropdown(
                      hint: "Select Subject",
                      value: _selectedSubjectId,
                      items: _classSubjects,
                      isDark: isDark,
                      primaryColor: primaryColor,
                      onChanged: (val) {
                        if (val != null) {
                          final subName = _classSubjects.firstWhere(
                            (s) => s['id'].toString() == val,
                          )['subject_name'];
                          setState(() {
                            _selectedSubjectId = val;
                            _selectedSubjectName = subName;
                          });
                          _fetchStudentsAndScores();
                        }
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SyncStatusBanner(),
        ),
        Expanded(
          child: _isLoading
              ? Center(child: TridetaLoader(color: primaryColor))
              : _selectedClassId == null || _selectedSubjectId == null
              ? const Center(
                  child: Text(
                    "Select a class and subject to begin grading.",
                    style: TextStyle(color: Colors.grey),
                  ),
                )
              : _students.isEmpty
              ? const Center(
                  child: Text(
                    "No students found in this class.",
                    style: TextStyle(color: Colors.grey),
                  ),
                )
              : ListView.separated(
                  padding: EdgeInsets.zero,
                  itemCount: _students.length,
                  separatorBuilder: (ctx, i) => Divider(
                    height: 1,
                    color: isDark ? Colors.white10 : Colors.grey.shade200,
                  ),
                  itemBuilder: (ctx, i) {
                    return _buildStudentGradeCard(
                      _students[i],
                      i,
                      isDark,
                      primaryColor,
                    );
                  },
                ),
        ),
      ],
    );

    return Scaffold(
      backgroundColor: bgColor,
      body: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth > 800) {
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 800),
                child: Container(
                  decoration: BoxDecoration(
                    color: bgColor,
                    border: Border.symmetric(
                      vertical: BorderSide(
                        color: isDark ? Colors.white10 : Colors.grey.shade200,
                      ),
                    ),
                  ),
                  child: mainContent,
                ),
              ),
            );
          } else {
            return mainContent;
          }
        },
      ),
      bottomNavigationBar: _students.isNotEmpty
          ? Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 800),
                  child: Container(
                    width: MediaQuery.of(context).size.width > 800
                        ? 800
                        : MediaQuery.of(context).size.width,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      color: cardColor,
                      border: Border(
                        top: BorderSide(
                          color: isDark ? Colors.white10 : Colors.grey.shade200,
                          width: 1,
                        ),
                      ),
                    ),
                    child: SafeArea(
                      child: SizedBox(
                        width: double.infinity,
                        height: 55,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: primaryColor,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: (_isSaving || _isLocked)
                              ? null
                              : _saveAllScores,
                          child: _isSaving
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: TridetaLoader(color: Colors.white),
                                )
                              : Text(
                                  _isLocked
                                      ? "PUBLISHED & LOCKED"
                                      : "SAVE SCORES",
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                    letterSpacing: 1.0,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            )
          : null,
    );
  }

  Widget _buildInfoField(
    String label,
    String value,
    bool isDark,
    Color primaryColor,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: Colors.grey.shade500,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w900,
            color: isDark ? Colors.white : Colors.black87,
          ),
        ),
      ],
    );
  }

  Widget _buildClassDropdown({
    required String hint,
    required String? value,
    required List<Map<String, dynamic>> items,
    required bool isDark,
    required Color primaryColor,
    required Function(String?)? onChanged,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.grey[50],
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? Colors.white10 : Colors.grey.shade300,
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          value: value,
          hint: Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Text(
              hint,
              style: const TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ),
          icon: Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Icon(Icons.arrow_drop_down, color: primaryColor),
          ),
          items: items
              .map(
                (c) => DropdownMenuItem<String>(
                  value: c['id'].toString(),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: Text(
                      c['name'],
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
          onChanged: onChanged,
          dropdownColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
        ),
      ),
    );
  }

  Widget _buildSubjectDropdown({
    required String hint,
    required String? value,
    required List<Map<String, dynamic>> items,
    required bool isDark,
    required Color primaryColor,
    required Function(String?)? onChanged,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: items.isEmpty
            ? (isDark ? Colors.white.withValues(alpha: 0.02) : Colors.grey[200])
            : (isDark ? Colors.white.withValues(alpha: 0.05) : Colors.grey[50]),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? Colors.white10 : Colors.grey.shade300,
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          value: value,
          hint: Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Text(
              hint,
              style: const TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ),
          icon: Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Icon(
              items.isEmpty ? Icons.lock_outline : Icons.arrow_drop_down,
              color: items.isEmpty ? Colors.grey : primaryColor,
              size: items.isEmpty ? 16 : 24,
            ),
          ),
          items: items
              .map(
                (s) => DropdownMenuItem<String>(
                  value: s['id'].toString(),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: Text(
                      s['subject_name'],
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
          onChanged: items.isEmpty ? null : onChanged,
          dropdownColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
        ),
      ),
    );
  }

  Widget _buildStudentGradeCard(
    StudentScore s,
    int index,
    bool isDark,
    Color primaryColor,
  ) {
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

    return Container(
      color: isDark ? const Color(0xFF121212) : Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "${index + 1}. ${s.name.toUpperCase()}",
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      s.admissionNo,
                      style: const TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: _getGradeColor(s.grade).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      "${s.total.toStringAsFixed(1)} ",
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      "(${s.grade})",
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: _getGradeColor(s.grade),
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),

          // One box per part of the school's result method.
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
                    onChanged: (val) {
                      setState(() => s.setValue(_parts[i].key, val));
                    },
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
        Text(
          label,
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: Colors.grey,
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 40,
          child: TextField(
            controller: ctrl,
            focusNode: focusNode,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.bold),
            decoration: InputDecoration(
              filled: true,
              fillColor: isDark
                  ? Colors.white.withValues(alpha: 0.05)
                  : Colors.grey.shade100,
              contentPadding: EdgeInsets.zero,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (val) {
              double num = double.tryParse(val) ?? 0;
              if (num > maxVal) {
                num = maxVal;
                ctrl.text = maxVal.toStringAsFixed(0);
                ctrl.selection = TextSelection.fromPosition(
                  TextPosition(offset: ctrl.text.length),
                );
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

  Color _getGradeColor(String grade) {
    switch (grade) {
      case 'A':
        return Colors.green;
      case 'B':
        return Colors.blue;
      case 'C':
        return Colors.orange;
      case 'D':
        return Colors.deepOrange;
      case 'E':
        return Colors.redAccent;
      case 'F':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }
}
