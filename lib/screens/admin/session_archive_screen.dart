import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:file_saver/file_saver.dart';

import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/utils/term_balances.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';

class SessionArchiveScreen extends StatefulWidget {
  const SessionArchiveScreen({super.key});

  @override
  State<SessionArchiveScreen> createState() => _SessionArchiveScreenState();
}

class _SessionArchiveScreenState extends State<SessionArchiveScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  bool _isLoading = true;
  bool _isGenerating = false;

  String? _schoolId;

  List<Map<String, dynamic>> _allClasses = [];

  String? _selectedArchiveClassId;
  late String _selectedArchiveSession;
  late String _selectedArchiveTerm;

  @override
  void initState() {
    super.initState();
    final dynamicSessions = _generateDynamicSessions();
    _selectedArchiveSession = dynamicSessions.contains("2026/2027")
        ? "2026/2027"
        : dynamicSessions.first;
    _selectedArchiveTerm = "3rd Term";
    _fetchInitialData();
  }

  // ===========================================================================
  // 🚨 LOGIC ENGINE: STRICTLY UNTOUCHED
  // ===========================================================================
  List<String> _generateDynamicSessions() {
    int currentYear = DateTime.now().year;
    List<String> sessions = [];
    for (int y = 2023; y <= currentYear + 2; y++) {
      sessions.add("$y/${y + 1}");
    }
    return sessions;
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

      final classesData = await _supabase
          .from('classes')
          .select('id, name')
          .eq('school_id', _schoolId!)
          .order('list_order', ascending: true);

      if (mounted) {
        setState(() {
          _allClasses = List<Map<String, dynamic>>.from(classesData).map((c) {
            return {'id': c['id'].toString(), 'name': c['name'].toString()};
          }).toList();

          if (_allClasses.isNotEmpty) {
            _selectedArchiveClassId = _allClasses.first['id'];
          }
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog(
          "Failed to load school data. Please check your connection.",
        );
      }
    }
  }

  /// One CSV cell: quoted, inner quotes doubled, and a leading = + - @ made
  /// harmless so a spreadsheet never runs a name as a formula.
  String _csv(Object? v) {
    String s = (v ?? '').toString();
    if (s.isNotEmpty && '=+-@'.contains(s[0])) s = "'$s";
    return '"${s.replaceAll('"', '""')}"';
  }

  String _money(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  // ===========================================================================
  // FINANCIAL CSV: the figures come from the database's balance rule
  // (student_term_balances), the same one End of Term, the debtors list and
  // the student profile use, so this report agrees with them.
  // ===========================================================================
  Future<void> _generateClassArchive() async {
    if (_selectedArchiveClassId == null) return;

    setState(() => _isGenerating = true);
    try {
      final selectedClass = _allClasses.firstWhere(
        (c) => c['id'].toString() == _selectedArchiveClassId,
      );
      final selectedClassName = selectedClass['name'];

      // 1. Students now in this class (not withdrawn or deleted).
      final studentsData = await _supabase
          .from('students')
          .select('id, first_name, middle_name, last_name')
          .eq('class_id', _selectedArchiveClassId!)
          .isFilter('deleted_at', null)
          .isFilter('exited_at', null);

      if (studentsData.isEmpty) {
        showAuthErrorDialog("No students found in $selectedClassName.");
        setState(() => _isGenerating = false);
        return;
      }
      final studentIds = studentsData.map((s) => s['id']).toList();

      final school = await _supabase
          .from('schools')
          .select('current_session, current_term')
          .eq('id', _schoolId!)
          .single();
      final bool isCurrentTerm =
          school['current_session'] == _selectedArchiveSession &&
          school['current_term'] == _selectedArchiveTerm;

      // 2. Each student's fees and payments for the chosen term.
      final balances = await TermBalances.forSchool(
        _supabase,
        schoolId: _schoolId!,
        session: _selectedArchiveSession,
        term: _selectedArchiveTerm,
      );

      // 3. The term's payments for these students, page by page.
      final List<Map<String, dynamic>> txData = [];
      const int pageSize = 1000;
      for (int from = 0; ; from += pageSize) {
        final page = await _supabase
            .from('transactions')
            .select(
              'student_id, student_name, created_at, receipt_no, category, payment_method, amount, fee_id',
            )
            .eq('academic_session', _selectedArchiveSession)
            .eq('academic_term', _selectedArchiveTerm)
            .inFilter('student_id', studentIds)
            .order('created_at', ascending: false)
            .range(from, from + pageSize - 1);
        txData.addAll(List<Map<String, dynamic>>.from(page));
        if (page.length < pageSize) break;
      }

      double totalClassExpected = 0.0;
      double totalClassPaid = 0.0;
      double totalClassUnpaid = 0.0;
      double totalClassOwedNow = 0.0;

      List<Map<String, dynamic>> studentFinancials = [];

      for (var student in studentsData) {
        final b = balances[student['id'].toString()];
        final double expected = b?.feesDue ?? 0.0;
        final double paid = b?.feesPaid ?? 0.0;
        final double unpaid = b?.termUnpaid ?? 0.0;
        final double wallet = b?.walletBalance ?? 0.0;
        final double owedNow = b?.totalOwed ?? 0.0;

        totalClassExpected += expected;
        totalClassPaid += paid;
        totalClassUnpaid += unpaid;
        totalClassOwedNow += owedNow;

        String cleanName = [
          student['first_name']?.toString() ?? '',
          student['middle_name']?.toString() ?? '',
          student['last_name']?.toString() ?? '',
        ].where((s) => s.trim().isNotEmpty).join(' ');

        studentFinancials.add({
          'name': cleanName,
          'expected': expected,
          'paid': paid,
          'unpaid': unpaid,
          'wallet': wallet,
          'owedNow': owedNow,
        });
      }

      // --- GENERATE CSV ---
      StringBuffer csvContent = StringBuffer();

      csvContent.writeln("=== CLASS FINANCIAL SUMMARY ===");
      csvContent.writeln("Class:,${_csv(selectedClassName)}");
      csvContent.writeln("Session:,$_selectedArchiveSession");
      csvContent.writeln("Term:,$_selectedArchiveTerm");
      csvContent.writeln("Students:,Students now in this class");
      csvContent.writeln("");
      csvContent.writeln(
        "Term Fees Expected:,NGN ${_money(totalClassExpected)}",
      );
      csvContent.writeln("Term Fees Collected:,NGN ${_money(totalClassPaid)}");
      csvContent.writeln(
        "Term Fees Unpaid:,NGN ${_money(totalClassUnpaid)}",
      );
      if (isCurrentTerm) {
        csvContent.writeln(
          "Total Owed Now (incl. past arrears; after credit):,NGN ${_money(totalClassOwedNow)}",
        );
      }

      csvContent.writeln("\n\n=== STUDENT FINANCIAL STATUS ROSTER ===");
      csvContent.writeln(
        "Student Name,Term Fees Expected,Term Fees Paid,Term Fees Unpaid,Wallet Today (+credit / -debt)${isCurrentTerm ? ',TOTAL OWED NOW' : ''}",
      );

      for (var s in studentFinancials) {
        csvContent.writeln(
          "${_csv(s['name'])},${_money(s['expected'])},${_money(s['paid'])},${_money(s['unpaid'])},${_money(s['wallet'])}${isCurrentTerm ? ',${_money(s['owedNow'])}' : ''}",
        );
      }

      csvContent.writeln("\n\n=== TRANSACTION HISTORY (LEDGER) ===");
      csvContent.writeln(
        "Date,Receipt No,Student Name,Payment Purpose,Payment Method,Amount",
      );

      for (var tx in txData) {
        DateTime date = DateTime.parse(tx['created_at']).toLocal();
        String formattedDate = DateFormat('yyyy-MM-dd HH:mm').format(date);
        csvContent.writeln(
          "$formattedDate,${_csv(tx['receipt_no'])},${_csv(tx['student_name'])},${_csv(tx['category'])},${_csv(tx['payment_method'])},${tx['amount']}",
        );
      }

      final Uint8List bytes = utf8.encode(csvContent.toString());
      String safeName = selectedClassName.replaceAll(' ', '_');
      String safeSession = _selectedArchiveSession.replaceAll('/', '-');
      String safeTerm = _selectedArchiveTerm.replaceAll(' ', '_');
      final String fileName =
          'Financial_Report_${safeName}_${safeSession}_$safeTerm';

      // 🚨 MOBILE APK FIX: Use saveAs on Mobile so Android/iOS saves to visible Downloads folder
      if (kIsWeb) {
        await FileSaver.instance.saveFile(
          name: fileName,
          bytes: bytes,
          fileExtension: 'csv',
          mimeType: MimeType.csv,
        );
      } else {
        final String? savedPath = await FileSaver.instance.saveAs(
          name: fileName,
          bytes: bytes,
          fileExtension: 'csv',
          mimeType: MimeType.csv,
        );
        if (savedPath == null || savedPath.isEmpty) {
          return;
        }
      }

      if (mounted) {
        showSuccessDialog(
          "Report Downloaded",
          "The comprehensive financial report for $selectedClassName has been downloaded. It includes total debt summaries, individual student balances, and full transaction logs.",
        );
      }
    } catch (e) {
      showAuthErrorDialog("Failed to generate CSV: $e");
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  // ===========================================================================
  // 🚨 UI BUILDER (CARDLESS, WHATSAPP-STYLE EDGE-TO-EDGE)
  // ===========================================================================
  @override
  Widget build(BuildContext context) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color bgColor = isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC);
    Color surfaceColor = isDark ? const Color(0xFF1E1E1E) : Colors.white;
    Color textColor = isDark ? Colors.white : const Color(0xFF1A1A2E);
    Color primaryColor = Theme.of(context).primaryColor;

    if (_isLoading) {
      return Scaffold(
        backgroundColor: bgColor,
        body: Center(child: TridetaLoader(color: primaryColor)),
      );
    }

    if (_allClasses.isEmpty) {
      return Scaffold(
        backgroundColor: bgColor,
        appBar: AppBar(
          title: const Text(
            "Financial Archives",
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          backgroundColor: bgColor,
          foregroundColor: textColor,
          elevation: 0,
          centerTitle: true,
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.folder_off_rounded,
                size: 60,
                color: Colors.grey.shade400,
              ),
              const SizedBox(height: 16),
              Text(
                "No classes configured.\nPlease set up your school structure first.",
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.grey.shade500,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget mainContent = CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        // ─── 1. EDGE-TO-EDGE HEADER & PERIOD SELECTORS ───
        SliverToBoxAdapter(
          child: Container(
            width: double.infinity,
            color: surfaceColor,
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: primaryColor.withValues(alpha: 0.1),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.table_view_rounded,
                        color: primaryColor,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "Export Financial Report (CSV)",
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                              color: textColor,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            "Includes expected revenue, student debt roster & ledger",
                            style: TextStyle(
                              color: Colors.grey.shade500,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                _buildLabel("ACADEMIC PERIOD", primaryColor),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _selectedArchiveSession,
                        dropdownColor: surfaceColor,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: textColor,
                          fontSize: 14,
                        ),
                        decoration: _inputStyle(
                          "Session",
                          Icons.history_edu_rounded,
                          isDark,
                          primaryColor,
                        ),
                        items: _generateDynamicSessions()
                            .map(
                              (e) => DropdownMenuItem(
                                value: e,
                                child: Text(e, overflow: TextOverflow.ellipsis),
                              ),
                            )
                            .toList(),
                        onChanged: (val) =>
                            setState(() => _selectedArchiveSession = val!),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _selectedArchiveTerm,
                        dropdownColor: surfaceColor,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: textColor,
                          fontSize: 14,
                        ),
                        decoration: _inputStyle(
                          "Term",
                          Icons.calendar_month_rounded,
                          isDark,
                          primaryColor,
                        ),
                        items: ["1st Term", "2nd Term", "3rd Term", "All Terms"]
                            .map(
                              (e) => DropdownMenuItem(
                                value: e,
                                child: Text(e, overflow: TextOverflow.ellipsis),
                              ),
                            )
                            .toList(),
                        onChanged: (val) =>
                            setState(() => _selectedArchiveTerm = val!),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        SliverToBoxAdapter(
          child: Divider(
            height: 1,
            color: isDark ? Colors.white10 : Colors.grey.shade200,
          ),
        ),

        // ─── 2. WHATSAPP-STYLE EDGE-TO-EDGE CLASS ROSTER ───
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
            child: _buildLabel("SELECT TARGET CLASS", primaryColor),
          ),
        ),

        SliverList(
          delegate: SliverChildBuilderDelegate((context, index) {
            final c = _allClasses[index];
            final bool isSelected = _selectedArchiveClassId == c['id'];

            return Container(
              color: isSelected
                  ? primaryColor.withValues(alpha: 0.08)
                  : surfaceColor,
              child: Column(
                children: [
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 6,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: isSelected
                          ? primaryColor
                          : primaryColor.withValues(alpha: 0.1),
                      child: Icon(
                        Icons.class_rounded,
                        color: isSelected ? Colors.white : primaryColor,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      c['name'],
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: textColor,
                      ),
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        "$_selectedArchiveSession • $_selectedArchiveTerm Spreadsheet",
                        style: TextStyle(
                          color: isSelected
                              ? primaryColor
                              : Colors.grey.shade500,
                          fontSize: 12,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                    trailing: Icon(
                      isSelected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: isSelected ? primaryColor : Colors.grey.shade400,
                      size: 22,
                    ),
                    onTap: () =>
                        setState(() => _selectedArchiveClassId = c['id']),
                  ),
                  if (index < _allClasses.length - 1)
                    Padding(
                      padding: const EdgeInsets.only(left: 88, right: 24),
                      child: Divider(
                        height: 1,
                        color: isDark ? Colors.white10 : Colors.grey.shade200,
                      ),
                    ),
                ],
              ),
            );
          }, childCount: _allClasses.length),
        ),

        const SliverToBoxAdapter(child: SizedBox(height: 40)),
      ],
    );

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: const Text(
          "Financial Archives",
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        backgroundColor: bgColor,
        foregroundColor: textColor,
        elevation: 0,
        centerTitle: true,
      ),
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
      bottomNavigationBar: Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        decoration: BoxDecoration(
          color: surfaceColor,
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
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: primaryColor,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: _isGenerating ? null : _generateClassArchive,
              icon: _isGenerating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.download_rounded, color: Colors.white),
              label: Text(
                _isGenerating ? "GENERATING CSV..." : "DOWNLOAD REPORT",
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.0,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLabel(String text, Color primaryColor) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, left: 4),
      child: Text(
        text,
        style: TextStyle(
          fontWeight: FontWeight.w900,
          fontSize: 11,
          color: primaryColor.withValues(alpha: 0.85),
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  // 🚨 UI FIX: Borderless, matte inputs matching RecordPaymentScreen
  InputDecoration _inputStyle(
    String label,
    IconData icon,
    bool isDark,
    Color pColor,
  ) {
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: Colors.grey.shade500, fontSize: 13),
      prefixIcon: Icon(icon, color: pColor, size: 18),
      filled: true,
      fillColor: isDark
          ? Colors.white.withValues(alpha: 0.05)
          : Colors.grey.shade100,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: pColor.withValues(alpha: 0.5), width: 2),
      ),
    );
  }
}
