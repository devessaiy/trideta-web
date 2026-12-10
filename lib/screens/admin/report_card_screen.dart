import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/services/read_through.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:pdf/pdf.dart';

import 'package:trideta_v2/screens/admin/report_card_pdf_generator.dart';
import 'package:trideta_v2/screens/admin/report_designs/report_design_picker.dart';

class ReportCardScreen extends StatefulWidget {
  const ReportCardScreen({super.key});

  @override
  State<ReportCardScreen> createState() => _ReportCardScreenState();
}

class _ReportCardScreenState extends State<ReportCardScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  bool _isLoading = true;
  bool _isBulkGenerating = false;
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

  List<Map<String, dynamic>> _students = [];
  final Map<String, bool> _hasResultMap = {};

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

      // 🚨 PREVENT CRASH: Ensure the dynamically fetched session is injected into the list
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
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog("Failed to initialize. Check connection.");
      }
    }
  }

  Future<void> _fetchStudentsAndStatus() async {
    if (_selectedClass == null) return;
    setState(() => _isLoading = true);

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

      final resultsData = await readThrough(
        '1cb86a5c|term_results|${_schoolId!}|${_selectedSession!}|${_selectedTerm!}|${_classNameToIdMap[_selectedClass]!}',
        () async => await _supabase
          .from('term_results')
          .select('student_id')
          .eq('school_id', _schoolId!)
          .eq('academic_session', _selectedSession!)
          .eq('term', _selectedTerm!)
          .eq('class_id', _classNameToIdMap[_selectedClass]!),
      );

      final Set<String> studentsWithResults = resultsData
          .map((r) => r['student_id'].toString())
          .toSet();

      _hasResultMap.clear();
      for (var student in studentsData) {
        String sId = student['id'].toString();
        _hasResultMap[sId] = studentsWithResults.contains(sId);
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

  Future<void> _generatePDFForStudent(Map<String, dynamic> student) async {
    if (!_hasResultMap[student['id'].toString()]!) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            "Not ready yet. Publish the broadsheet for this class first.",
          ),
          backgroundColor: TD.warning(TD.dark(context)),
        ),
      );
      return;
    }

    String studentName = "${student['last_name']} ${student['first_name']}";

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.6, color: TD.ink(TD.dark(ctx)))),
              const SizedBox(width: 18),
              Text("Making report card…", style: TD.t(TD.dark(ctx))),
            ],
          ),
        ),
      ),
    );

    try {
      final bytes = await ReportCardPDFGenerator.generatePdfBytes(
        supabase: _supabase,
        studentId: student['id'].toString(),
        schoolId: _schoolId!,
        session: _selectedSession!,
        term: _selectedTerm!,
        className: _selectedClass!,
        studentName: studentName,
        admissionNo: student['admission_no']?.toString() ?? "N/A",
        format: PdfPageFormat.a4,
      );

      if (mounted) Navigator.pop(context);

      if (mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ReportCardPDFGenerator(
              studentId: student['id'].toString(),
              schoolId: _schoolId!,
              session: _selectedSession!,
              term: _selectedTerm!,
              className: _selectedClass!,
              studentName: studentName,
              admissionNo: student['admission_no']?.toString() ?? "N/A",
              precompiledPdfBytes: bytes,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) Navigator.pop(context);
      showAuthErrorDialog("Failed to generate: $e");
    }
  }

  Future<void> _bulkDownloadClassReports() async {
    setState(() => _isBulkGenerating = true);

    try {
      List<XFile> generatedPdfFiles = [];
      Directory? tempDir;

      // We only fetch a temporary directory if we are on a mobile device
      if (!kIsWeb) {
        tempDir = await getTemporaryDirectory();
      }

      for (var student in _students) {
        String sId = student['id'].toString();

        if (_hasResultMap[sId] == true) {
          String studentName =
              "${student['last_name'] ?? ''} ${student['first_name'] ?? ''}"
                  .trim();
          String admissionNo = student['admission_no']?.toString() ?? "N/A";

          Uint8List pdfBytes = await ReportCardPDFGenerator.generatePdfBytes(
            supabase: _supabase,
            studentId: sId,
            schoolId: _schoolId!,
            session: _selectedSession!,
            term: _selectedTerm!,
            className: _selectedClass!,
            studentName: studentName,
            admissionNo: admissionNo,
            format: PdfPageFormat.a4,
          );

          String safeName = studentName.replaceAll(
            RegExp(r'[^a-zA-Z0-9]'),
            '_',
          );
          String fileName = '${safeName}_ReportCard.pdf';

          if (kIsWeb) {
            generatedPdfFiles.add(
              XFile.fromData(
                pdfBytes,
                name: fileName,
                mimeType: 'application/pdf',
              ),
            );
          } else {
            File file = File('${tempDir!.path}/$fileName');
            await file.writeAsBytes(pdfBytes);
            generatedPdfFiles.add(XFile(file.path));
          }
        }
      }

      if (generatedPdfFiles.isNotEmpty) {
        await Share.shareXFiles(
          generatedPdfFiles,
          text: '$_selectedClass Report Cards - $_selectedTerm',
        );
      } else {
        if (mounted) {
          showAuthErrorDialog(
            "No results found!\n\nIt looks like the results for this class haven't been finalized yet. Please go to the 'Master Broadsheet' menu, select this class, and click 'Publish Rankings'.",
          );
        }
      }
    } catch (e) {
      debugPrint("💥 BULK GEN ERROR: $e");
      if (mounted) {
        showAuthErrorDialog("Developer Error Info:\n$e");
      }
    } finally {
      if (mounted) {
        setState(() => _isBulkGenerating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = TD.dark(context);
    final bool canDesign = _schoolId != null && (_userRole == 'admin' || _userRole == 'principal');
    final int ready = _students.where((s) => _hasResultMap[s['id'].toString()] ?? false).length;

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
                _students.clear();
              });
              _fetchStudentsAndStatus();
            },
          ),
        if (!_isLoading && _students.isNotEmpty) ...[
          const SizedBox(height: 4),
          THero(
            color: ready == _students.length ? TD.mint(isDark) : TD.yellow(isDark),
            label: "Ready to print",
            value: "$ready of ${_students.length}",
            caption: ready == _students.length
                ? "Every report card in $_selectedClass is ready."
                : "Publish the broadsheet to finish the rest.",
            trailing: TChip(icon: Icons.print_rounded, size: 44),
          ),
          const TLabel("Students"),
        ],
      ],
    );

    Widget? empty;
    if (_isLoading) {
      empty = Padding(
        padding: const EdgeInsets.only(top: 60),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2.6, color: TD.ink(isDark))),
      );
    } else if (_selectedClass == null) {
      empty = const TEmpty(
        icon: Icons.print_rounded,
        title: "Pick a class",
        message: "View, print and share each student's report card.",
      );
    } else if (_students.isEmpty) {
      empty = const TEmpty(icon: Icons.groups_rounded, title: "No students in this class");
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
              child: THeader(
                title: "Report cards",
                trailing: canDesign
                    ? TRoundButton(
                        icon: Icons.palette_outlined,
                        tooltip: "Report sheet design",
                        onTap: () => showReportDesignPicker(
                          context,
                          schoolId: _schoolId!,
                          isAdmin: _userRole == 'admin',
                          classId: _selectedClass == null ? null : _classNameToIdMap[_selectedClass],
                          className: _selectedClass,
                        ),
                      )
                    : null,
              ),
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
                    child = _buildStudentCard(_students[i - 1], isDark, i - 1);
                  }
                  return TMaxWidth(maxWidth: 800, child: child);
                },
              ),
            ),
            if (_students.isNotEmpty && _selectedClass != null)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: TMaxWidth(
                    maxWidth: 800,
                    child: TButton(
                      _isBulkGenerating ? "Packing files…" : "Download whole class",
                      icon: Icons.inventory_2_rounded,
                      loading: _isBulkGenerating,
                      onPressed: _isBulkGenerating ? null : _bulkDownloadClassReports,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// One row in the class list. Rows sit in a single rounded group.
  Widget _buildStudentCard(Map<String, dynamic> student, bool isDark, int index) {
    final String sId = student['id'].toString();
    final bool hasResult = _hasResultMap[sId] ?? false;
    final String fName = student['first_name']?.toString() ?? "";
    final String name = "${student['last_name'] ?? 'Unknown'} $fName".trim();
    final bool first = index == 0;
    final bool last = index == _students.length - 1;

    return Container(
      decoration: BoxDecoration(
        color: TD.card(isDark),
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(first ? 24 : 0),
          bottom: Radius.circular(last ? 24 : 0),
        ),
      ),
      child: Column(
        children: [
          TRow(
            leading: TAvatar(name: name, size: 44),
            title: name,
            subtitle: hasResult ? "Ready to print" : "Waiting for the broadsheet",
            trailing: TRoundButton(
              icon: hasResult ? Icons.picture_as_pdf_rounded : Icons.lock_outline_rounded,
              background: hasResult ? TD.ink(isDark) : TD.chip(isDark),
              color: hasResult ? TD.onInk(isDark) : TD.muted(isDark),
              tooltip: hasResult ? "Open report card" : "Not published yet",
              onTap: () => _generatePDFForStudent(student),
            ),
            onTap: () => _generatePDFForStudent(student),
          ),
          if (!last) Divider(height: 1, indent: 72, endIndent: 16, color: TD.line(isDark)),
        ],
      ),
    );
  }
}
