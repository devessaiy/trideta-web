import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/utils/fetch_all.dart';
import 'package:trideta_v2/services/holiday_gate.dart';
import 'package:trideta_v2/services/read_through.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/services/app_activity_logger.dart'; // 🚨 INJECTED LOGGER
import 'package:trideta_v2/utils/resilient_request.dart';
import 'package:trideta_v2/utils/db_messages.dart';

class MasterBroadsheetScreen extends StatefulWidget {
  const MasterBroadsheetScreen({super.key});

  @override
  State<MasterBroadsheetScreen> createState() => _MasterBroadsheetScreenState();
}

class _MasterBroadsheetScreenState extends State<MasterBroadsheetScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  bool _isLoading = true;
  bool _isComputing = false;
  bool _isPublished = false;

  // School holiday control (admin only)
  bool _onHoliday = false;
  DateTime? _resumesOn;
  bool _holidayBusy = false;
  int _classesWithStudents = 0;
  int _classesPublished = 0;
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

  List<String> _classSubjects = [];
  List<Map<String, dynamic>> _students = [];

  final Map<String, Map<String, dynamic>> _broadsheetData = {};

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
          '6a9467c4|classes|${_schoolId!}',
          () async => await _supabase
              .from('classes')
              .select('id, name, list_order')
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
        final assignments = await readThrough(
          'f97a3639|staff_assignments|${user.id}',
          () async => await _supabase
              .from('staff_assignments')
              .select('class_id')
              .eq('staff_id', user.id),
          fresh: const Duration(minutes: 2),
        );
        final Set<String> uniqueIds = {};
        for (var a in assignments) {
          if (a['class_id'] != null) uniqueIds.add(a['class_id'].toString());
        }
        if (uniqueIds.isNotEmpty) {
          final freshClasses = await readThrough(
            '4977419b|classes|${uniqueIds.toList()}',
            () async => await _supabase
                .from('classes')
                .select('id, name')
                .inFilter('id', uniqueIds.toList()),
            fresh: const Duration(minutes: 2),
          );
          for (var c in freshClasses) {
            String cName = c['name'].toString();
            _classNameToIdMap[cName] = c['id'].toString();
            fetchedClasses.add(cName);
          }
          fetchedClasses.sort();
        }
      }

      if (mounted) {
        setState(() {
          _selectedSession = _globalSession;
          _selectedTerm = _globalTerm;
          _activeClasses = fetchedClasses;
          _isLoading = false;
        });
        _loadHolidayStatus();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog("Failed to initialize. Check connection.");
      }
    }
  }

  Future<void> _generateBroadsheet() async {
    if (_selectedClass == null) return;

    setState(() {
      _isLoading = true;
      _students.clear();
      _classSubjects.clear();
      _broadsheetData.clear();
    });

    await _fetchBroadsheetData();
  }

  Future<void> _fetchBroadsheetData() async {
    try {
      final studentsData = await readThrough(
        '8411e4aa|students|${_schoolId!}|${_classNameToIdMap[_selectedClass]!}',
        () async => await _supabase
            .from('students')
            .select('id, first_name, last_name, admission_no')
            .eq('school_id', _schoolId!)
            .eq('class_id', _classNameToIdMap[_selectedClass]!)
            .order('first_name', ascending: true),
      );

      if (studentsData.isEmpty) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }

      final scoresData = await readThrough(
        'a6aa6aff|exam_scores|${_schoolId!}|${_selectedSession!}|${_selectedTerm!}|${_classNameToIdMap[_selectedClass]!}',
        () async => await _supabase
            .from('exam_scores')
            .select('student_id, subject_name, total_score')
            .eq('school_id', _schoolId!)
            .eq('academic_session', _selectedSession!)
            .eq('term', _selectedTerm!)
            .eq('class_id', _classNameToIdMap[_selectedClass]!),
      );

      Set<String> uniqueSubjects = {};
      for (var score in scoresData) {
        if (score['subject_name'] != null) {
          uniqueSubjects.add(score['subject_name'].toString());
        }
      }
      List<String> subjectList = uniqueSubjects.toList();
      subjectList.sort();

      final termResultsData = await readThrough(
        '98e8374d|term_results|${_schoolId!}|${_selectedSession!}|${_selectedTerm!}|${_classNameToIdMap[_selectedClass]!}',
        () async => await _supabase
            .from('term_results')
            .select(
              'student_id, total_score, average_score, position, position_suffix',
            )
            .eq('school_id', _schoolId!)
            .eq('academic_session', _selectedSession!)
            .eq('term', _selectedTerm!)
            .eq('class_id', _classNameToIdMap[_selectedClass]!),
      );

      // Has this class been published (and so locked) for this term?
      bool published = false;
      try {
        final pub = await _supabase
            .from('result_publications')
            .select('class_id')
            .eq('school_id', _schoolId!)
            .eq('class_id', _classNameToIdMap[_selectedClass]!)
            .eq('academic_session', _selectedSession!)
            .eq('term', _selectedTerm!)
            .limit(1);
        published = pub.isNotEmpty;
      } catch (_) {
        // Offline: the database still refuses changes to published results.
      }
      _isPublished = published;

      Map<String, dynamic> existingResults = {
        for (var item in termResultsData) item['student_id'].toString(): item,
      };

      Map<String, Map<String, dynamic>> tempGrid = {};

      for (var student in studentsData) {
        String sId = student['id'].toString();

        tempGrid[sId] = {
          'id': sId,
          'name': "${student['last_name']} ${student['first_name']}",
          'admission_no': student['admission_no'] ?? 'N/A',
          'Total': 0.0,
          'Average': 0.0,
          'Position': existingResults[sId]?['position']?.toString() ?? '-',
          'PositionSuffix': existingResults[sId]?['position_suffix'] ?? '',
        };

        for (String sub in subjectList) {
          tempGrid[sId]![sub] = null;
        }
      }

      for (var score in scoresData) {
        String sId = score['student_id'].toString();
        String subject = score['subject_name'].toString();
        double totalScore =
            double.tryParse(score['total_score']?.toString() ?? '0') ?? 0;

        if (tempGrid.containsKey(sId)) {
          tempGrid[sId]![subject] = totalScore;
          tempGrid[sId]!['Total'] =
              (tempGrid[sId]!['Total'] as double) + totalScore;
        }
      }

      for (var sId in tempGrid.keys) {
        int subjectsTaken = 0;
        for (String sub in subjectList) {
          if (tempGrid[sId]![sub] != null) subjectsTaken++;
        }
        if (subjectsTaken > 0) {
          tempGrid[sId]!['Average'] =
              (tempGrid[sId]!['Total'] as double) / subjectsTaken;
        }
      }

      if (mounted) {
        setState(() {
          _classSubjects = subjectList;
          _students = List<Map<String, dynamic>>.from(studentsData);
          _broadsheetData.addAll(tempGrid);
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog("Failed to load Broadsheet.");
      }
    }
  }

  Future<void> _computeAndSaveMasterBroadsheet() async {
    if (_selectedClass == null || _students.isEmpty) return;

    // Only the school admin can publish (the database checks this too).
    if (_userRole != 'admin') {
      showAuthErrorDialog(
        "Only the school admin can Compute & Publish results.",
      );
      return;
    }
    if (_isPublished) {
      showAuthErrorDialog(
        "These results are already published and locked. Contact Trideta IT Support if a published score is wrong.",
      );
      return;
    }

    bool confirm = await _showConfirmDialog();
    if (!confirm) return;

    setState(() => _isComputing = true);

    try {
      // The database works out totals, averages and positions from the saved
      // scores (never a copy on this phone), ranks by average, saves them and
      // locks the class for this term, all in one step. Repeating it is
      // harmless.
      final result = await retryIdempotent(
        () async => await _supabase.rpc(
          'publish_class_results',
          params: {
            'p_school_id': _schoolId,
            'p_class_id': _classNameToIdMap[_selectedClass],
            'p_session': _selectedSession,
            'p_term': _selectedTerm,
          },
        ),
        timeout: const Duration(seconds: 30),
      );

      // 🚨 INJECTED LOGGER
      if (_schoolId != null) {
        AppActivityLogger.log(
          schoolId: _schoolId!,
          module: 'academics',
          action: 'compute_broadsheet',
        );
      }

      final bool already =
          result is Map && result['status'] == 'already_published';
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              already
                  ? "These results were already published."
                  : "Results published. Scores for this class and term are now locked.",
            ),),
        );
        await _generateBroadsheet();
        _loadHolidayStatus();
      }
    } catch (e) {
      if (mounted) {
        showAuthErrorDialog(
          isTransientError(e)
              ? "Results were not published, because the connection dropped. Nothing was changed. Please try again."
              : "Results could not be published: ${friendlyDbMessage(e)}",
        );
      }
    } finally {
      if (mounted) setState(() => _isComputing = false);
    }
  }

  // ===========================================================================
  // SCHOOL HOLIDAY (declared by the admin once every class has been published)
  // ===========================================================================
  Future<void> _loadHolidayStatus() async {
    if (_userRole != 'admin' || _schoolId == null) return;
    try {
      final school = await retryRead(
        () async => await _supabase
            .from('schools')
            .select('is_on_holiday, holiday_resumes_on')
            .eq('id', _schoolId!)
            .single(),
        maxAttempts: 2,
        timeout: const Duration(seconds: 12),
      );

      final students = await retryRead(
        () async => await fetchAllRows(
          () => _supabase
              .from('students')
              .select('class_id')
              .eq('school_id', _schoolId!)
              .eq('is_active', true),
        ),
        maxAttempts: 2,
        timeout: const Duration(seconds: 15),
      );
      final published = await retryRead(
        () async => await fetchAllRows(
          () => _supabase
              .from('term_results')
              .select('class_id')
              .eq('school_id', _schoolId!)
              .eq('academic_session', _globalSession!)
              .eq('term', _globalTerm!),
        ),
        maxAttempts: 2,
        timeout: const Duration(seconds: 15),
      );

      final withStudents = <String>{
        for (final s in students)
          if (s['class_id'] != null) s['class_id'].toString(),
      };
      final publishedIds = <String>{
        for (final r in published)
          if (r['class_id'] != null) r['class_id'].toString(),
      };

      if (mounted) {
        setState(() {
          _onHoliday = school['is_on_holiday'] == true;
          _resumesOn = school['holiday_resumes_on'] == null
              ? null
              : DateTime.tryParse(school['holiday_resumes_on'].toString());
          _classesWithStudents = withStudents.length;
          _classesPublished = withStudents.intersection(publishedIds).length;
        });
      }
    } catch (e) {
      debugPrint("Holiday status load failed: $e");
    }
  }

  Future<DateTime?> _pickResumptionDate({DateTime? current}) {
    final today = HolidayGate.todayInNigeria;
    final first = today.add(const Duration(days: 1));
    final initial = (current != null && !current.isBefore(first))
        ? current
        : today.add(const Duration(days: 14));
    return showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: today.add(const Duration(days: 400)),
      helpText: 'RESUMPTION DATE',
    );
  }

  Future<void> _setHoliday(bool onHoliday) async {
    DateTime? date;
    if (onHoliday) {
      // The admin says when the school resumes. End of Term / End of Year can
      // only be run on or after that date.
      date = await _pickResumptionDate();
      if (date == null || !mounted) return;
    }

    final confirmed = await showTConfirm(
      context,
      icon: Icons.beach_access_rounded,
      title: onHoliday ? "Declare school holiday?" : "Cancel holiday?",
      message: onHoliday
              ? "The school will be on holiday until ${HolidayGate.formatDate(date!)}. Teachers cannot record attendance. On that date, run End of Term or End of Year to move the school to the new term and reopen attendance. Results can still be viewed and edited."
              : "Attendance will open again for teachers right away. Use this only if the holiday was declared by mistake.",
      confirmLabel: onHoliday ? "Declare holiday" : "Cancel holiday",
      cancelLabel: "Back",
    );
    if (!confirmed) return;

    await _saveHoliday(
      {
        'is_on_holiday': onHoliday,
        'holiday_started_at': onHoliday
            ? DateTime.now().toUtc().toIso8601String()
            : null,
        'holiday_resumes_on': date == null ? null : HolidayGate.isoDate(date),
        'holiday_last_reminder_on': null,
      },
      onHoliday
          ? "School is now on holiday until ${HolidayGate.formatDate(date!)}."
          : "Holiday cancelled. Attendance is open again.",
    );
  }

  Future<void> _changeResumptionDate() async {
    final date = await _pickResumptionDate(current: _resumesOn);
    if (date == null || !mounted) return;
    await _saveHoliday({
      'holiday_resumes_on': HolidayGate.isoDate(date),
      'holiday_last_reminder_on': null,
    }, "Resumption date changed to ${HolidayGate.formatDate(date)}.");
  }

  Future<void> _saveHoliday(
    Map<String, dynamic> changes,
    String successMessage,
  ) async {
    setState(() => _holidayBusy = true);
    try {
      await retryIdempotent(
        () async => await _supabase
            .from('schools')
            .update(changes)
            .eq('id', _schoolId!),
        maxAttempts: 2,
      );
      await _loadHolidayStatus();
      if (mounted) {
        setState(() => _holidayBusy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(successMessage),),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _holidayBusy = false);
        showAuthErrorDialog(
          "Could not update the holiday status. Please check your connection and try again.",
        );
      }
    }
  }

  Widget _buildHolidayCard(bool isDark, Color primaryColor) {
    final allPublished = _classesWithStudents > 0 && _classesPublished >= _classesWithStudents;

    Color bg;
    IconData icon;
    String title;
    String body;
    Widget? action;

    if (_onHoliday) {
      bg = TD.yellow(isDark);
      icon = Icons.beach_access_rounded;
      title = _resumesOn == null ? "School is on holiday" : "On holiday until ${HolidayGate.formatDate(_resumesOn!)}";
      body = _resumesOn == null
          ? "Set the date the school resumes. End of Term or End of Year can only run on that date."
          : "Attendance is closed. On the resumption date, run End of Term or End of Year to move to the new term and reopen attendance.";
      action = Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          TPill(
            _resumesOn == null ? "Set date" : "Change date",
            leading: const Icon(Icons.event_rounded, size: 16),
            onTap: _holidayBusy ? null : _changeResumptionDate,
          ),
          TPill(
            "Cancel holiday",
            leading: const Icon(Icons.close_rounded, size: 16),
            onTap: _holidayBusy ? null : () => _setHoliday(false),
          ),
        ],
      );
    } else if (allPublished) {
      bg = TD.mint(isDark);
      icon = Icons.check_circle_rounded;
      title = "All report cards are published";
      body = "$_classesPublished of $_classesWithStudents classes published. You can now declare the holiday and choose the resumption date.";
      action = TPill(
        "Declare school holiday",
        leading: const Icon(Icons.beach_access_rounded, size: 16),
        onTap: _holidayBusy ? null : () => _setHoliday(true),
      );
    } else {
      bg = TD.card(isDark);
      icon = Icons.hourglass_empty_rounded;
      title = "Holiday not available yet";
      body = _classesWithStudents == 0
          ? "There are no classes with students yet."
          : "Publish results for every class to unlock the holiday ($_classesPublished of $_classesWithStudents published this term).";
    }

    return TCard(
      color: bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TChip(icon: icon, size: 40),
              const SizedBox(width: 12),
              Expanded(child: Text(title, style: TD.t(isDark).copyWith(fontSize: 15))),
            ],
          ),
          const SizedBox(height: 8),
          Text(body, style: TD.u(isDark, size: 13).copyWith(color: TD.ink(isDark).withValues(alpha: 0.72), height: 1.4)),
          if (action != null) ...[const SizedBox(height: 12), action],
        ],
      ),
    );
  }

  Future<bool> _showConfirmDialog() {
    return showTConfirm(
      context,
      icon: Icons.calculate_rounded,
      title: "Compute and publish?",
      message:
          "This works out each student's total, average and class position (ranked by average) from the saved scores, then publishes the results to report cards and parents.\n\nAfter publishing, nobody can change this class's scores or behaviour ratings for this term. Make sure every subject is complete.",
      confirmLabel: "Compute and publish",
      danger: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = TD.dark(context);
    final bool isAdmin = _userRole == 'admin';

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 6),
              child: THeader(title: "Broadsheet"),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                children: [
                  TMaxWidth(
                    maxWidth: 1200,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (isAdmin) _buildHolidayCard(isDark, TD.ink(isDark)),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            TTag(_selectedSession ?? "No session", tone: TTone.info, icon: Icons.event_rounded),
                            TTag(_selectedTerm ?? "No term", tone: TTone.info, icon: Icons.schedule_rounded),
                            if (_isPublished) const TTag("Published", tone: TTone.success, icon: Icons.lock_rounded),
                          ],
                        ),
                        const SizedBox(height: 12),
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
                            _generateBroadsheet();
                          },
                        ),
                        if (_isLoading)
                          Padding(
                            padding: const EdgeInsets.only(top: 60),
                            child: Center(child: CircularProgressIndicator(strokeWidth: 2.6, color: TD.ink(isDark))),
                          )
                        else if (_students.isEmpty)
                          const TEmpty(
                            icon: Icons.table_chart_rounded,
                            title: "Pick a class",
                            message: "Every student's subject scores, total, average and position show here.",
                          )
                        else ...[
                          TLabel("${_students.length} students · ${_classSubjects.length} subjects"),
                          _buildBroadsheetGrid(isDark, TD.ink(isDark), TD.card(isDark)),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_students.isNotEmpty && isAdmin)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: TMaxWidth(
                    maxWidth: 1200,
                    child: TButton(
                      _isComputing ? "Computing…" : (_isPublished ? "Published and locked" : "Compute and publish"),
                      icon: _isPublished ? Icons.lock_rounded : Icons.calculate_rounded,
                      loading: _isComputing,
                      onPressed: (_isComputing || _isPublished) ? null : _computeAndSaveMasterBroadsheet,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBroadsheetGrid(bool isDark, Color primaryColor, Color cardColor) {
    final head = TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: TD.muted(isDark));
    final strong = TextStyle(fontWeight: FontWeight.w700, color: TD.ink(isDark));
    return Container(
      decoration: BoxDecoration(color: cardColor, borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowColor: WidgetStateProperty.all(TD.chip(isDark)),
          dividerThickness: 0.6,
          columnSpacing: 22,
          horizontalMargin: 16,
          columns: [
            DataColumn(label: Text("#", style: head)),
            DataColumn(label: Text("Name", style: head)),
            ..._classSubjects.map((sub) {
              final compact = sub.length > 5 ? sub.substring(0, 5).toUpperCase() : sub.toUpperCase();
              return DataColumn(label: Text(compact, style: head), tooltip: sub, numeric: true);
            }),
            DataColumn(label: Text("Total", style: head), numeric: true),
            DataColumn(label: Text("Avg", style: head), numeric: true),
            DataColumn(label: Text("Pos", style: head), numeric: true),
          ],
          rows: List<DataRow>.generate(_students.length, (index) {
            final sId = _students[index]['id'].toString();
            final rowData = _broadsheetData[sId]!;
            return DataRow(
              cells: [
                DataCell(Text("${index + 1}", style: TD.u(isDark))),
                DataCell(
                  SizedBox(
                    width: 150,
                    child: Text(rowData['name'], style: strong.copyWith(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                  ),
                ),
                ..._classSubjects.map((sub) {
                  final score = rowData[sub];
                  return DataCell(
                    Text(
                      score != null ? score.toStringAsFixed(0) : "–",
                      style: score != null ? strong.copyWith(fontWeight: FontWeight.w500) : TD.u(isDark),
                    ),
                  );
                }),
                DataCell(Text((rowData['Total'] as double).toStringAsFixed(1), style: strong)),
                DataCell(Text((rowData['Average'] as double).toStringAsFixed(1), style: strong.copyWith(color: TD.info(isDark)))),
                DataCell(
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: "${rowData['Position']}", style: strong.copyWith(fontSize: 15)),
                        TextSpan(text: "${rowData['PositionSuffix']}", style: TD.u(isDark, size: 11)),
                      ],
                    ),
                  ),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }
}
