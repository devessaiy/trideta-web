import 'package:trideta_v2/utils/term_balances.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/utils/fetch_all.dart';
import 'package:trideta_v2/services/holiday_gate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/services/lookup_cache.dart';

import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:intl/intl.dart';

class EndOfYearProcessingScreen extends StatefulWidget {
  const EndOfYearProcessingScreen({super.key});

  @override
  State<EndOfYearProcessingScreen> createState() =>
      _EndOfYearProcessingScreenState();
}

class _EndOfYearProcessingScreenState extends State<EndOfYearProcessingScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  bool _isLoading = true;
  bool _isAnalyzing = false;
  bool _isExecuting = false;
  HolidayGate? _gate;
  String? _schoolId;

  // Global Calendar
  String _currentSession = "";
  late String _nextSession;
  final String _nextTerm = "1st Term"; // Hardcoded reset

  // Pipeline State
  List<Map<String, dynamic>> _allClasses = [];
  String _terminalAction = 'graduate'; // 'graduate' or 'create_class'
  final _newClassNameController = TextEditingController();

  // Unified Analytics Results (RAM)
  List<Map<String, dynamic>> _classSummaries = [];
  int _totalPromoted = 0;
  int _totalRetained = 0;
  int _totalGraduating = 0;
  double _totalDebtToLock = 0.0;

  // Payloads for Atomic Server-Side Execution
  final List<Map<String, dynamic>> _promotionsPayload = [];
  final List<String> _graduationsPayload = [];
  final List<Map<String, dynamic>> _debtsPayload = [];

  @override
  void initState() {
    super.initState();
    _fetchInitialData();
  }

  String _calculateNextSession(String session) {
    try {
      List<String> parts = session.split('/');
      int startYear = int.parse(parts[0]);
      int endYear = int.parse(parts[1]);
      return "${startYear + 1}/${endYear + 1}";
    } catch (e) {
      int currentYear = DateTime.now().year;
      return "$currentYear/${currentYear + 1}";
    }
  }

  Future<void> _fetchInitialData() async {
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;

      final profile = await _supabase
          .from('profiles')
          .select('school_id')
          .eq('id', user.id)
          .single();
      _schoolId = profile['school_id'];

      // Fetch Global Calendar
      final schoolData = await _supabase
          .from('schools')
          .select(
            'current_session, current_term, is_on_holiday, holiday_resumes_on, holiday_gate_enabled',
          )
          .eq('id', _schoolId!)
          .single();

      _currentSession = schoolData['current_session'] ?? "2025/2026";
      _gate = HolidayGate.fromSchool(schoolData);
      String currentTerm = schoolData['current_term'] ?? "";
      _nextSession = _calculateNextSession(_currentSession);

      // ==========================================
      // 🚨 END OF YEAR CONSTRAINT LOGIC
      // ==========================================
      if (currentTerm != '3rd Term') {
        if (mounted) {
          setState(() => _isLoading = false);
          showDialog(
            context: context,
            barrierDismissible: false,
            builder: (ctx) => TDialog(
              icon: Icons.block_rounded,
              danger: true,
              title: "Not available yet",
              message:
                  "End of Year can only run in the 3rd term. The school is in the $currentTerm.\n\nUse End of Term to move to the next term first.",
              actions: [
                Expanded(
                  child: TButton(
                    "Go back",
                    height: 52,
                    onPressed: () {
                      Navigator.pop(ctx);
                      Navigator.pop(context); // Leave the screen too.
                    },
                  ),
                ),
              ],
            ),
          );
        }
        return;
      }
      // ==========================================

      // Fetch Classes Ordered by Hierarchy
      final classesData = await _supabase
          .from('classes')
          .select('id, name, list_order, promotion_criteria')
          .eq('school_id', _schoolId!)
          .order('list_order', ascending: true);

      if (mounted) {
        setState(() {
          _allClasses = List<Map<String, dynamic>>.from(classesData).map((c) {
            return {
              'id': c['id'].toString(),
              'name': c['name'].toString(),
              'list_order': c['list_order'],
              'promotion_criteria':
                  c['promotion_criteria'] ??
                  {'pass_mark': 40, 'core_subjects': []},
            };
          }).toList();
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog("Failed to load school progression pipeline.");
      }
    }
  }

  // ===========================================================================
  // 🚨 THE UNIFIED SCHOOL-WIDE AUDIT (RAM)
  // ===========================================================================
  Future<void> _runUnifiedAnalytics() async {
    if (_allClasses.isEmpty) {
      showAuthErrorDialog("No classes found to process.");
      return;
    }

    if (_terminalAction == 'create_class' &&
        _newClassNameController.text.trim().isEmpty) {
      showAuthErrorDialog("Please enter a name for the new terminal class.");
      return;
    }

    setState(() {
      _isAnalyzing = true;
      _classSummaries.clear();
      _promotionsPayload.clear();
      _graduationsPayload.clear();
      _debtsPayload.clear();
      _totalPromoted = 0;
      _totalRetained = 0;
      _totalGraduating = 0;
      _totalDebtToLock = 0.0;
    });

    try {
      // 1. Fetch Shared Dependencies
      final studentsData = await fetchAllRows(
        () => _supabase
          .from('students')
          .select(
            'id, first_name, last_name, category, class_id, wallet_balance',
          )
          .eq('school_id', _schoolId!),
      );
      // 3rd Term fees still unpaid per student, from the database (End of
      // Year itself uses the same figures; the app no longer sends amounts).
      final thirdTerm = await TermBalances.forSchool(
        _supabase,
        schoolId: _schoolId!,
        session: _currentSession,
        term: '3rd Term',
      );

      List<Map<String, dynamic>> summaries = [];

      // 2. Process Class by Class
      for (int i = 0; i < _allClasses.length; i++) {
        var currentClass = _allClasses[i];
        String currentClassId = currentClass['id'];
        String currentClassName = currentClass['name'];

        final classGrades = await _fetchClassGrades(
          currentClassId,
          _currentSession,
        );

        String destinationName;
        String? destinationId;
        bool isTerminal = i == _allClasses.length - 1;

        if (isTerminal) {
          destinationName = _terminalAction == 'graduate'
              ? "GRADUATION"
              : _newClassNameController.text.trim().toUpperCase();
        } else {
          destinationName = _allClasses[i + 1]['name'];
          destinationId = _allClasses[i + 1]['id'];
        }

        Map<String, dynamic> promoCriteria = currentClass['promotion_criteria'];
        double passMark = (promoCriteria['pass_mark'] ?? 40).toDouble();
        List<String> coreSubjects = List<String>.from(
          promoCriteria['core_subjects'] ?? [],
        );

        var classStudents = studentsData
            .where((s) => s['class_id'] == currentClassId)
            .toList();

        int classPromoted = 0;
        int classRetained = 0;
        int classGraduating = 0;

        for (var student in classStudents) {
          // --- 3RD TERM FEES STILL UNPAID (worked out by the database, the
          // same amount End of Year will move to past arrears) ---
          double totalUnpaid =
              thirdTerm[student['id'].toString()]?.termUnpaid ?? 0.0;

          if (totalUnpaid > 0) {
            // 🚨 FLAWLESS MATH: We pass 'unpaid_amount' directly to the RPC.
            // The server natively updates: wallet_balance = wallet_balance - unpaid_amount
            _debtsPayload.add({
              'student_id': student['id'],
              'unpaid_amount': totalUnpaid,
            });
            _totalDebtToLock += totalUnpaid;
          }

          // --- ACADEMIC CHECK ---
          bool hasPassed = true;
          Map<String, dynamic> grades = classGrades[student['id']] ?? {};
          double average = (grades['average'] ?? 0.0).toDouble();

          if (average < passMark) {
            hasPassed = false;
          } else {
            for (String coreSub in coreSubjects) {
              double coreScore =
                  (grades['subjects']?[coreSub.toUpperCase().trim()] ?? 0.0)
                      .toDouble();
              if (coreScore < passMark) {
                hasPassed = false;
                break;
              }
            }
          }

          if (hasPassed) {
            if (isTerminal && _terminalAction == 'graduate') {
              _graduationsPayload.add(student['id']);
              classGraduating++;
              _totalGraduating++;
            } else {
              _promotionsPayload.add({
                'student_id': student['id'],
                'new_class_level': destinationName,
                'new_class_id': destinationId,
              });
              classPromoted++;
              _totalPromoted++;
            }
          } else {
            // Retained
            _promotionsPayload.add({
              'student_id': student['id'],
              'new_class_level': currentClassName,
              'new_class_id': currentClassId,
            });
            classRetained++;
            _totalRetained++;
          }
        }

        summaries.add({
          'class_name': currentClassName,
          'destination': destinationName,
          'promoted': classPromoted,
          'retained': classRetained,
          'graduating': classGraduating,
        });
      }

      if (mounted) {
        setState(() {
          _classSummaries = summaries;
          _isAnalyzing = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isAnalyzing = false);
        showAuthErrorDialog("Analytics failed. Please check connection.");
      }
    }
  }

  Future<Map<String, Map<String, dynamic>>> _fetchClassGrades(
    String classId,
    String targetSession,
  ) async {
    final response = await fetchAllRows(
      () => _supabase
          .from('exam_scores')
          .select('student_id, subject_name, total_score')
          .eq('class_id', classId)
          .eq('academic_session', targetSession),
    );

    Map<String, Map<String, List<double>>> rawScores = {};

    for (var row in response) {
      String sId = row['student_id'].toString();
      String subName = (row['subject_name'] ?? '')
          .toString()
          .toUpperCase()
          .trim();
      double score = (row['total_score'] ?? 0).toDouble();
      if (!rawScores.containsKey(sId)) rawScores[sId] = {};
      if (!rawScores[sId]!.containsKey(subName)) rawScores[sId]![subName] = [];
      rawScores[sId]![subName]!.add(score);
    }

    Map<String, Map<String, dynamic>> finalGrades = {};
    for (String sId in rawScores.keys) {
      double overallSum = 0;
      int subjectCount = 0;
      Map<String, double> subjectAverages = {};
      for (String subName in rawScores[sId]!.keys) {
        List<double> termScores = rawScores[sId]![subName]!;
        double subAvg = termScores.reduce((a, b) => a + b) / termScores.length;
        subjectAverages[subName] = subAvg;
        overallSum += subAvg;
        subjectCount++;
      }
      finalGrades[sId] = {
        'average': subjectCount > 0 ? (overallSum / subjectCount) : 0.0,
        'subjects': subjectAverages,
      };
    }
    return finalGrades;
  }

  // ===========================================================================
  // 🚨 THE SAFE ATOMIC TRIGGER (POWERED BY SERVER-SIDE RPC)
  // ===========================================================================
  Future<void> _executeUnifiedTrigger() async {
    final confirmController = TextEditingController();
    final bool isConfirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setD) => TDialog(
              icon: Icons.warning_rounded,
              danger: true,
              title: "Close the year?",
              message:
                  "The whole school moves to $_nextSession. Unpaid fees move to wallets, students are promoted or kept back, and the final class is handled as you chose. This cannot be undone. Type CONFIRM to continue.",
              content: TextField(
                controller: confirmController,
                textCapitalization: TextCapitalization.characters,
                autocorrect: false,
                onChanged: (_) => setD(() {}),
                decoration: const InputDecoration(hintText: "Type CONFIRM"),
              ),
              actions: [
                Expanded(
                  child: TButton("Cancel", secondary: true, height: 52, onPressed: () => Navigator.pop(ctx, false)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TButton(
                    "Close year",
                    danger: true,
                    height: 52,
                    onPressed: confirmController.text.trim().toUpperCase() == "CONFIRM"
                        ? () => Navigator.pop(ctx, true)
                        : null,
                  ),
                ),
              ],
            ),
          ),
        ) ??
        false;

    if (!isConfirmed) return;

    setState(() => _isExecuting = true);

    try {
      // 1. Pack New Classes if needed
      List<Map<String, dynamic>> newClassesPayload = [];
      if (_terminalAction == 'create_class' &&
          _newClassNameController.text.trim().isNotEmpty) {
        newClassesPayload.add({
          'name': _newClassNameController.text.trim().toUpperCase(),
          'list_order': _allClasses.length,
          'promotion_criteria': {'pass_mark': 40, 'core_subjects': []},
        });
      }

      // 🚨 2. FIRE THE SERVER-SIDE ATOMIC ENGINE (ONE NETWORK CALL)
      await _supabase.rpc(
        'execute_end_of_year_proceedings',
        params: {
          'p_school_id': _schoolId,
          'p_new_session': _nextSession,
          'p_new_term': _nextTerm,
          'p_new_classes': newClassesPayload,
          'p_promotions': _promotionsPayload,
          'p_graduations': _graduationsPayload,
          'p_debts': _debtsPayload,
        },
      );
      // New session and new balances: drop saved lookups, reload finance screens.
      FinanceSignal.changed();

      if (mounted) {
        showSuccessDialog(
          "Success",
          "School successfully advanced to $_nextSession. The financial engine has safely preserved the historical records.",
        );
        setState(() {
          _classSummaries.clear();
          _isExecuting = false;
        });
        _fetchInitialData();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isExecuting = false);
        showAuthErrorDialog(
          friendlyHolidayError(e) ??
              "Execution failed. Connection dropped or database error.",
        );
      }
    }
  }

  // ===========================================================================
  // 🚨 FLAT UI BUILDER
  // ===========================================================================
  @override
  Widget build(BuildContext context) {
    final bool isDark = TD.dark(context);
    if (_isLoading) return const TLoading(title: "End of year");

    if (_allClasses.isEmpty) {
      return const TPage(
        title: "End of year",
        children: [
          TEmpty(
            icon: Icons.class_rounded,
            title: "No classes yet",
            message: "Set up your school's classes first.",
          ),
        ],
      );
    }

    final String terminalClassName = _allClasses.last['name'];
    final f = NumberFormat.currency(symbol: '₦', decimalDigits: 0);

    Widget metric(String label, String value, Color bg) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TD.u(isDark, size: 12)),
                const SizedBox(height: 4),
                FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: TD.h(isDark, size: 20))),
              ],
            ),
          ),
        );

    Widget choice(String value, String title, String subtitle, IconData icon) {
      final bool sel = _terminalAction == value;
      return TRow(
        leading: TChip(icon: icon, size: 44, background: sel ? TD.mint(isDark) : TD.chip(isDark)),
        title: title,
        subtitle: subtitle,
        trailing: Icon(
          sel ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
          color: sel ? TD.ink(isDark) : TD.muted(isDark),
        ),
        onTap: () => setState(() => _terminalAction = value),
      );
    }

    return TPage(
      title: "End of year",
      children: [
        TMaxWidth(
          maxWidth: 800,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                "Moves the school to the next session and promotes every class at once, in class order.",
                style: TD.u(isDark, size: 14),
              ),
              const SizedBox(height: 14),
              THero(
                color: TD.blue(isDark),
                label: "Closing $_currentSession",
                value: _nextSession,
                caption: "Opens in $_nextTerm",
                trailing: TChip(icon: Icons.event_repeat_rounded, size: 44),
              ),
              TLabel("Final class · $terminalClassName"),
              TGroup(
                children: [
                  choice('graduate', "Graduate them", "Move this class to alumni", Icons.school_rounded),
                  choice('create_class', "Create the next class", "Add a new class above it", Icons.add_box_rounded),
                ],
              ),
              if (_terminalAction == 'create_class') ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _newClassNameController,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: "Name of the new class (e.g. SS 2)"),
                ),
              ],
              const SizedBox(height: 16),
              TButton(
                _isAnalyzing ? "Checking every class…" : "Preview the changes",
                icon: Icons.analytics_rounded,
                secondary: _classSummaries.isNotEmpty,
                loading: _isAnalyzing,
                onPressed: _isAnalyzing ? null : _runUnifiedAnalytics,
              ),
              if (_classSummaries.isNotEmpty) ...[
                const TLabel("Preview"),
                Row(
                  children: [
                    metric("Promoted", "$_totalPromoted", TD.mint(isDark)),
                    const SizedBox(width: 8),
                    metric("Kept back", "$_totalRetained", TD.yellow(isDark)),
                    const SizedBox(width: 8),
                    metric("Graduating", "$_totalGraduating", TD.purple(isDark)),
                  ],
                ),
                const SizedBox(height: 8),
                Row(children: [metric("Unpaid fees moved to wallets", f.format(_totalDebtToLock), TD.red(isDark))]),
                const SizedBox(height: 10),
                const TNotice(
                  "Only this term's (3rd term) unpaid fees are counted. They are added to each student's wallet as money owed.",
                  icon: Icons.info_outline_rounded,
                ),
                const TLabel("Classes"),
                TGroup(
                  children: [
                    for (final sum in _classSummaries)
                      TRow(
                        leading: TChip(
                          icon: sum['destination'] == 'GRADUATION' ? Icons.school_rounded : Icons.arrow_upward_rounded,
                          size: 44,
                          background: sum['destination'] == 'GRADUATION' ? TD.purple(isDark) : TD.mint(isDark),
                        ),
                        title: "${sum['class_name']}  →  ${sum['destination']}",
                        subtitle:
                            "${sum['promoted']} promoted · ${sum['retained']} kept back${sum['destination'] == 'GRADUATION' ? " · ${sum['graduating']} graduating" : ""}",
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_gate != null && !_gate!.canRun) HolidayGateBanner(gate: _gate!),
                TButton(
                  _isExecuting ? "Working…" : "Close the year",
                  icon: Icons.warning_rounded,
                  danger: true,
                  loading: _isExecuting,
                  onPressed: (_isExecuting || !(_gate?.canRun ?? true)) ? null : _executeUnifiedTrigger,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
