import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/services/lookup_cache.dart';
import 'package:trideta_v2/services/offline_queue.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'package:trideta_v2/screens/parent/parent_financial_service.dart';
import 'package:trideta_v2/screens/parent/receipt_detail_view.dart';
import 'package:trideta_v2/screens/admin/report_card_pdf_generator.dart';

class ParentChildDetailScreen extends StatefulWidget {
  final Map<String, dynamic> childData;

  const ParentChildDetailScreen({super.key, required this.childData});

  @override
  State<ParentChildDetailScreen> createState() =>
      _ParentChildDetailScreenState();
}

class _ParentChildDetailScreenState extends State<ParentChildDetailScreen>
    with SingleTickerProviderStateMixin, AuthErrorHandler {
  final _supabase = Supabase.instance.client;
  final _financialService = ParentFinancialService();
  late TabController _tabController;

  bool _isLoading = true;
  bool _isFinanceActivated = true;

  // Academics
  String _attendancePercentage = "N/A";
  String _gradeAverage = "N/A";
  List<Map<String, dynamic>> _subjectGrades = [];

  // Finances
  double _totalExpected = 0.0;
  double _totalPaid = 0.0;
  double _balanceOwed = 0.0; // past terms + this term, after any credit
  double _pastArrears = 0.0; // debt carried from earlier terms
  double _thisTermOwed = 0.0;
  List<Map<String, dynamic>> _receipts = [];

  // PDF Engine
  bool _isGeneratingRecord = false;

  // Results are hidden by the school's database while fees are owed.
  bool _resultsLocked = false;
  double _lockOwed = 0.0;
  // Terms that have a report sheet (newest first).
  List<Map<String, dynamic>> _reportTerms = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    FinanceSignal.changes.addListener(_onFinanceChanged);
    _fetchDetails();
  }

  @override
  void dispose() {
    FinanceSignal.changes.removeListener(_onFinanceChanged);
    _tabController.dispose();
    super.dispose();
  }

  // Helper to get brand color safely
  Color _getSchoolColor(Color fallback) {
    // Soft Pastel: the school brand colour is only for IDs, report cards and
    // receipts, so screens use the app theme instead.
    return fallback;
  }

  String get _cacheKey =>
      'child:detail:${_supabase.auth.currentUser?.id}:${widget.childData['id']}';

  List<Map<String, dynamic>> _maps(dynamic v) =>
      [for (final x in (v as List? ?? const [])) Map<String, dynamic>.from(x as Map)];

  /// Shows the last saved copy at once; the server copy replaces it quietly.
  Future<bool> _showSaved() async {
    final c = await LocalCache.get(_cacheKey);
    if (c is! Map || !mounted) return false;
    double d(String k) => (c[k] as num?)?.toDouble() ?? 0.0;
    setState(() {
      _attendancePercentage = (c['att'] ?? "N/A").toString();
      _gradeAverage = (c['avg'] ?? "N/A").toString();
      _subjectGrades = _maps(c['grades']);
      _resultsLocked = c['locked'] == true;
      _lockOwed = d('lockOwed');
      _reportTerms = _maps(c['reportTerms']);
      _totalExpected = d('expected');
      _totalPaid = d('paid');
      _balanceOwed = d('balance');
      _pastArrears = d('arrears');
      _thisTermOwed = d('thisTerm');
      _receipts = _maps(c['receipts']);
      _isFinanceActivated = c['financeOn'] != false;
      _isLoading = false;
    });
    return true;
  }

  /// A payment or fee changed (or the app came back on screen): reload
  /// quietly, so the new balance shows without a spinner.
  void _onFinanceChanged() {
    if (mounted) _fetchDetails();
  }

  /// Pull-to-refresh: fresh lookups, then a quiet reload.
  Future<void> _refresh() {
    LookupCache.clear();
    return _fetchDetails();
  }

  bool _fetching = false;
  bool _fetchAgain = false;

  Future<void> _fetchDetails() async {
    // One load at a time; a change during a load runs one more after it.
    if (_fetching) {
      _fetchAgain = true;
      return;
    }
    _fetching = true;
    try {
      await _loadDetails();
    } finally {
      _fetching = false;
      if (_fetchAgain && mounted) {
        _fetchAgain = false;
        _fetchDetails();
      }
    }
  }

  Future<void> _loadDetails() async {
    final showing = !_isLoading || await _showSaved();
    try {
      final String studentId = widget.childData['id'].toString();
      final String schoolId = widget.childData['school_id'].toString();
      final String sClass = widget.childData['class_level']?.toString() ?? '';
      final String sCategory =
          widget.childData['category']?.toString() ?? 'Regular';

      // ⚡ The money figures do not depend on the term lookup below, so they
      // start straight away. Payments are always read from the server.
      final financeFuture = _financialService.getFinancialSummary(
        schoolId: schoolId,
        studentId: studentId,
        sClass: sClass,
        sCategory: sCategory,
        session: '', // not used by the calculation
      );
      final paymentsFuture = _supabase
          .from('transactions')
          .select()
          .eq('student_id', studentId)
          .order('created_at', ascending: false)
          .then((v) => v); // a plain Future: the request is sent once
      // Fees switched on = the school has at least one fee structure.
      final feesOnFuture = LookupCache.feeStructures(
        _supabase,
        schoolId,
      ).then((fees) => fees.isNotEmpty);
      final accessFuture = _supabase
          .rpc('my_child_results_access', params: {'p_student_id': studentId})
          .then<dynamic>((v) => v, onError: (Object _) => null);
      financeFuture.ignore();
      paymentsFuture.ignore();
      feesOnFuture.ignore();

      // The active session and term, as set by the school.
      final schoolData = await LookupCache.schoolTerm(_supabase, schoolId);

      final String currentSession =
          schoolData['current_session']?.toString() ?? '';
      final String currentTerm =
          schoolData['current_term']?.toString() ?? '1st Term';

      // --- ACADEMICS --- (three reads at the same time)
      final academics = await Future.wait<List<Map<String, dynamic>>>([
        _supabase
            .from('attendance')
            .select('date')
            .eq('class_level', sClass)
            .eq('academic_session', currentSession)
            .eq('term', currentTerm)
            .then((v) => v),
        _supabase
            .from('attendance')
            .select('status')
            .eq('student_id', studentId)
            .eq('academic_session', currentSession)
            .eq('term', currentTerm)
            .then((v) => v),
        _supabase
            .from('exam_scores')
            .select('subject_name, total_score, grade')
            .eq('student_id', studentId)
            .eq('academic_session', currentSession)
            .eq('term', currentTerm)
            .then((v) => v),
      ]);
      final classAttRes = academics[0];
      final stuAttRes = academics[1];
      final scoresRes = academics[2];

      final uniqueDates = classAttRes.map((r) => r['date'].toString()).toSet();
      int totalSchoolDays = uniqueDates.length;
      int presentCount = stuAttRes
          .where((r) => r['status'] == 'Punctual' || r['status'] == 'Late')
          .length;

      if (totalSchoolDays > 0) {
        double attPct = (presentCount / totalSchoolDays) * 100;
        _attendancePercentage =
            "${attPct.toStringAsFixed(1)}% ($presentCount/$totalSchoolDays Days)";
      } else {
        _attendancePercentage = "No class records";
      }

      if (scoresRes.isNotEmpty) {
        double totalSum = 0;
        List<Map<String, dynamic>> parsedGrades = [];
        for (var score in scoresRes) {
          double tot = (score['total_score'] as num?)?.toDouble() ?? 0.0;
          totalSum += tot;
          parsedGrades.add({
            'subject': score['subject_name'].toString(),
            'score': tot.toStringAsFixed(0),
            'grade': score['grade'].toString(),
          });
        }
        _gradeAverage = "${(totalSum / scoresRes.length).toStringAsFixed(1)}%";
        parsedGrades.sort((a, b) => a['subject'].compareTo(b['subject']));
        _subjectGrades = parsedGrades;
      } else {
        _subjectGrades = [];
        _gradeAverage = "N/A";
      }

      // --- RESULTS LOCK (decided by the server) and report sheet terms ---
      final access = await accessFuture;
      if (access is Map) {
        _resultsLocked = access['unlocked'] != true;
        _lockOwed = (access['total_owed'] as num?)?.toDouble() ?? 0.0;
      }
      _reportTerms = [];
      if (!_resultsLocked) {
        final terms = await _supabase
            .from('term_results')
            .select('academic_session, term, class_level')
            .eq('student_id', studentId);
        int termNo(String t) => t.startsWith('1')
            ? 1
            : t.startsWith('2')
                ? 2
                : 3;
        _reportTerms = List<Map<String, dynamic>>.from(terms)
          ..sort((a, b) {
            final s = (b['academic_session'] ?? '').toString().compareTo(
                  (a['academic_session'] ?? '').toString(),
                );
            if (s != 0) return s;
            return termNo((b['term'] ?? '').toString()) -
                termNo((a['term'] ?? '').toString());
          });
      }

      // --- FINANCES ---
      final financialSummary = await financeFuture;
      final paymentsRes = await paymentsFuture;
      final bool feesOn = await feesOnFuture;

      if (mounted) {
        setState(() {
          _totalExpected = financialSummary['expected']!;
          _totalPaid = financialSummary['paid']!;
          _balanceOwed = financialSummary['balance']!;
          _pastArrears = financialSummary['arrears'] ?? 0.0;
          _thisTermOwed = financialSummary['thisTermOwed'] ?? 0.0;
          _receipts = List<Map<String, dynamic>>.from(paymentsRes);
          _isFinanceActivated = feesOn;
          _isLoading = false;
        });
      }
      await LocalCache.put(_cacheKey, {
        'att': _attendancePercentage,
        'avg': _gradeAverage,
        'grades': _subjectGrades,
        'locked': _resultsLocked,
        'lockOwed': _lockOwed,
        'reportTerms': _reportTerms,
        'expected': _totalExpected,
        'paid': _totalPaid,
        'balance': _balanceOwed,
        'arrears': _pastArrears,
        'thisTerm': _thisTermOwed,
        'receipts': _receipts,
        'financeOn': _isFinanceActivated,
      });
    } catch (e) {
      debugPrint("Child Detail Fetch Error: $e");
      if (mounted) {
        setState(() => _isLoading = false);
        if (showing) return; // the saved copy stays on screen
        showAuthErrorDialog("Failed to load records. Check your connection.");
      }
    }
  }

  Future<void> _generateComprehensiveRecord() async {
    setState(() => _isGeneratingRecord = true);

    try {
      final schoolId = widget.childData['school_id'].toString();
      final studentId = widget.childData['id'].toString();

      final schoolData = await _supabase
          .from('schools')
          .select(
            'name, address, logo_url, current_session, current_term',
          ) // 🚨 Fetched dynamically
          .eq('id', schoolId)
          .single();

      final String currentSession =
          schoolData['current_session']?.toString() ?? '';
      final String currentTerm =
          schoolData['current_term']?.toString() ?? '1st Term';

      final termResults = await _supabase
          .from('term_results')
          .select()
          .eq('student_id', studentId)
          .order('academic_session', ascending: false);

      final attendanceData = await _supabase
          .from('attendance')
          .select('status')
          .eq('student_id', studentId)
          .eq('academic_session', currentSession)
          .eq('term', currentTerm);

      List<dynamic> financeData = [];
      try {
        financeData = await _supabase
            .from('transactions')
            .select()
            .eq('student_id', studentId)
            .order('created_at', ascending: false);
      } catch (_) {}

      int punctual = attendanceData
          .where((r) => r['status'] == 'Punctual')
          .length;
      int late = attendanceData.where((r) => r['status'] == 'Late').length;
      int absent = attendanceData.where((r) => r['status'] == 'Absent').length;
      int sick = attendanceData.where((r) => r['status'] == 'Sick').length;

      pw.ImageProvider? logoProvider;
      if (schoolData['logo_url'] != null) {
        try {
          logoProvider = await PhotoStore.pdfImage(schoolData['logo_url']);
        } catch (_) {}
      }

      pw.ImageProvider? studentPhotoProvider;
      final imagePath = widget.childData['passport_url'];
      if (imagePath != null && PhotoStore.isUsable(imagePath)) {
        try {
          studentPhotoProvider = await PhotoStore.pdfImage(imagePath);
        } catch (_) {}
      }

      final pdf = pw.Document();

      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(32),
          build: (pw.Context context) => [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                if (logoProvider != null)
                  pw.Container(
                    width: 60,
                    height: 60,
                    child: pw.Image(logoProvider, fit: pw.BoxFit.contain),
                  )
                else
                  pw.SizedBox(width: 60, height: 60),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      pw.Text(
                        (schoolData['name'] ?? 'School').toUpperCase(),
                        style: pw.TextStyle(
                          fontSize: 20,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.blue900,
                        ),
                        textAlign: pw.TextAlign.center,
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        schoolData['address'] ?? '',
                        style: const pw.TextStyle(
                          fontSize: 10,
                          color: PdfColors.grey700,
                        ),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(width: 60),
              ],
            ),
            pw.SizedBox(height: 15),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.symmetric(vertical: 8),
              decoration: pw.BoxDecoration(
                color: PdfColors.blue800,
                borderRadius: pw.BorderRadius.circular(5),
              ),
              child: pw.Text(
                "COMPREHENSIVE STUDENT DOSSIER",
                style: pw.TextStyle(
                  color: PdfColors.white,
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 14,
                ),
                textAlign: pw.TextAlign.center,
              ),
            ),
            pw.SizedBox(height: 20),

            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400),
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Row(
                children: [
                  if (studentPhotoProvider != null)
                    pw.Container(
                      width: 50,
                      height: 50,
                      margin: const pw.EdgeInsets.only(right: 15),
                      decoration: pw.BoxDecoration(
                        border: pw.Border.all(color: PdfColors.grey400),
                        image: pw.DecorationImage(
                          image: studentPhotoProvider,
                          fit: pw.BoxFit.cover,
                        ),
                      ),
                    )
                  else
                    pw.Container(
                      width: 50,
                      height: 50,
                      margin: const pw.EdgeInsets.only(right: 15),
                      color: PdfColors.grey200,
                    ),
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          "Name: ${widget.childData['first_name']?.toUpperCase() ?? ''} ${widget.childData['last_name']?.toUpperCase() ?? ''}",
                          style: pw.TextStyle(
                            fontSize: 12,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          "Admission No: ${widget.childData['admission_no'] ?? 'N/A'}",
                          style: const pw.TextStyle(fontSize: 11),
                        ),
                        pw.Text(
                          "Class: ${widget.childData['class_level']}",
                          style: const pw.TextStyle(fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        "Date Printed:",
                        style: const pw.TextStyle(
                          fontSize: 9,
                          color: PdfColors.grey,
                        ),
                      ),
                      pw.Text(
                        DateTime.now().toString().split(' ')[0],
                        style: pw.TextStyle(
                          fontSize: 10,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 25),

            pw.Text(
              "ACADEMIC HISTORY",
              style: pw.TextStyle(
                fontSize: 12,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.blue800,
              ),
            ),
            pw.SizedBox(height: 8),
            if (termResults.isEmpty)
              pw.Text(
                "No term results recorded yet.",
                style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey),
              )
            else
              pw.TableHelper.fromTextArray(
                headers: [
                  'Session',
                  'Term',
                  'Class',
                  'Average Score',
                  'Position',
                ],
                data: termResults
                    .map(
                      (r) => [
                        r['academic_session'] ?? '',
                        r['term'] ?? '',
                        r['class_level'] ?? '',
                        "${r['average_score'] ?? 0}%",
                        "${r['position'] ?? '-'}${r['position_suffix'] ?? ''}",
                      ],
                    )
                    .toList(),
                headerStyle: pw.TextStyle(
                  color: PdfColors.white,
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 10,
                ),
                headerDecoration: const pw.BoxDecoration(
                  color: PdfColors.blueGrey600,
                ),
                cellStyle: const pw.TextStyle(fontSize: 10),
              ),
            pw.SizedBox(height: 25),

            pw.Text(
              "ATTENDANCE SUMMARY",
              style: pw.TextStyle(
                fontSize: 12,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.blue800,
              ),
            ),
            pw.SizedBox(height: 8),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                _buildPdfStatBox(
                  "Punctual",
                  punctual.toString(),
                  PdfColors.green700,
                ),
                _buildPdfStatBox("Late", late.toString(), PdfColors.orange700),
                _buildPdfStatBox("Absent", absent.toString(), PdfColors.red700),
                _buildPdfStatBox(
                  "Sick/Excused",
                  sick.toString(),
                  PdfColors.purple700,
                ),
              ],
            ),
            pw.SizedBox(height: 25),

            pw.Text(
              "FINANCIAL RECORDS",
              style: pw.TextStyle(
                fontSize: 12,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.blue800,
              ),
            ),
            pw.SizedBox(height: 8),
            if (financeData.isEmpty)
              pw.Text(
                "No financial records found.",
                style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey),
              )
            else
              pw.TableHelper.fromTextArray(
                headers: [
                  'Date',
                  'Session/Term',
                  'Description',
                  'Amount Paid',
                  'Status',
                ],
                data: financeData
                    .map(
                      (f) => [
                        f['created_at']?.toString().split('T')[0] ?? '',
                        "${f['academic_session'] ?? ''}",
                        f['category'] ?? 'School Fees',
                        "NGN ${f['amount'] ?? 0}",
                        'Completed',
                      ],
                    )
                    .toList(),
                headerStyle: pw.TextStyle(
                  color: PdfColors.white,
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 10,
                ),
                headerDecoration: const pw.BoxDecoration(
                  color: PdfColors.blueGrey600,
                ),
                cellStyle: const pw.TextStyle(fontSize: 10),
              ),
          ],
        ),
      );

      final bytes = await pdf.save();

      if (mounted) {
        setState(() => _isGeneratingRecord = false);
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => Scaffold(
              body: SafeArea(
                child: Column(
                  children: [
                    const Padding(padding: EdgeInsets.fromLTRB(20, 8, 20, 6), child: THeader(title: "Record sheet")),
                    Expanded(
                      child: PdfPreview(
                build: (format) => bytes,
                pdfFileName: "${widget.childData['first_name']}_Report.pdf",
                allowPrinting: true,
                allowSharing: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isGeneratingRecord = false);
        showAuthErrorDialog("Error generating dossier: $e");
      }
    }
  }

  pw.Widget _buildPdfStatBox(String title, String val, PdfColor color) {
    return pw.Container(
      width: 100,
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: color, width: 1.5),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Column(
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(
              fontSize: 9,
              color: color,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 5),
          pw.Text(
            val,
            style: pw.TextStyle(
              fontSize: 16,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.black,
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 🖼️ UI ONLY — presentation below. Data fetching, the PDF dossier engine and
  // the fee lock rule above/inside are untouched.
  // ===========================================================================
  @override
  Widget build(BuildContext context) {
    final bool isDark = TD.dark(context);
    final Color schoolColor = _getSchoolColor(TD.ink(isDark));

    final String fName = widget.childData['first_name'] ?? '';
    final String lName = widget.childData['last_name'] ?? '';
    final String initial = fName.isNotEmpty ? fName[0] : '?';
    final String passport = widget.childData['passport_url'] ?? '';

    // What is really owed: past terms (negative wallet) + this term, after credit.
    double balance = _balanceOwed;
    if (balance < 0) balance = 0;

    // Pushed on phones (can go back) vs embedded in the desktop split view.
    final bool canGoBack = Navigator.of(context).canPop();

    return Scaffold(
      backgroundColor: TD.bg(isDark),
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, c) {
            final bool wide = c.maxWidth >= 760;
            final double hPad = wide ? 32.0 : 20.0;

            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1000),
                child: Column(
                  children: [
                    if (canGoBack)
                      Padding(
                        padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 0),
                        child: THeader(title: "$fName's records"),
                      ),
                    // ─── HERO ───
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        hPad,
                        canGoBack ? 16 : (wide ? 28 : 16),
                        hPad,
                        0,
                      ),
                      child: _buildHero(fName, lName, initial, passport),
                    ),
                    // ─── ACADEMICS / FINANCES ───
                    Padding(
                      padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 0),
                      child: _buildSegmentedTabs(isDark),
                    ),
                    // ─── TAB CONTENT ───
                    Expanded(
                      child: _isLoading
                          ? Center(child: TridetaLoader(color: schoolColor))
                          : TabBarView(
                              controller: _tabController,
                              children: [
                                // Pull down on either tab to refresh.
                                RefreshIndicator(
                                  onRefresh: _refresh,
                                  child: _buildAcademicTab(
                                    isDark,
                                    schoolColor,
                                    balance,
                                    wide,
                                    hPad,
                                  ),
                                ),
                                RefreshIndicator(
                                  onRefresh: _refresh,
                                  child: _buildFinanceTab(isDark, balance, wide, hPad),
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Mint card: white initials circle (or passport), name, class pill, session.
  Widget _buildHero(
    String fName,
    String lName,
    String initial,
    String passport,
  ) {
    final d = TD.dark(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: TD.mint(d),
        borderRadius: BorderRadius.circular(TD.rCard),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 38,
            backgroundColor: TD.chip(d),
            backgroundImage:
                passport.isNotEmpty ? PhotoStore.image(passport) : null,
            child: passport.isEmpty
                ? Text(
                    initial.toUpperCase(),
                    style: TD.h(d, size: 30, weight: FontWeight.w700),
                  )
                : null,
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "$fName $lName".trim(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TD.h(d, size: 22, weight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                TPill(
                  (widget.childData['class_level'] ?? 'Unassigned')
                      .toString()
                      .toUpperCase(),
                  small: true,
                ),
                const SizedBox(height: 8),
                Text(
                  "Session: ${widget.childData['schools']?['current_session'] ?? 'N/A'}",
                  style: TD.u(d, size: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Black-pill segmented toggle driving the TabController.
  Widget _buildSegmentedTabs(bool isDark) {
    return AnimatedBuilder(
      animation: _tabController,
      builder: (context, _) {
        Widget seg(int i, String label) {
          final bool on = _tabController.index == i;
          return Expanded(
            child: Material(
              color: on ? TD.ink(isDark) : Colors.transparent,
              borderRadius: BorderRadius.circular(22),
              child: InkWell(
                borderRadius: BorderRadius.circular(22),
                onTap: () => _tabController.animateTo(i),
                child: SizedBox(
                  height: 44,
                  child: Center(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: on ? TD.onInk(isDark) : TD.ink(isDark),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: TD.card(isDark),
            borderRadius: BorderRadius.circular(27),
          ),
          child: Row(children: [seg(0, "Academics"), seg(1, "Finances")]),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // ACADEMICS
  // ---------------------------------------------------------------------------
  Widget _buildAcademicTab(
    bool isDark,
    Color schoolColor,
    double balance,
    bool wide,
    double hPad,
  ) {
    final stats = IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _buildStatCard(
              "Attendance",
              _attendancePercentage,
              Icons.calendar_month_rounded,
              TD.blue(isDark),
              isDark,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _buildStatCard(
              "Average",
              _gradeAverage,
              Icons.trending_up_rounded,
              TD.purple(isDark),
              isDark,
            ),
          ),
        ],
      ),
    );

    final grades = _buildGradesSection(isDark);
    final dossier = _buildDossierSection(isDark, schoolColor, balance);

    final padding = EdgeInsets.fromLTRB(hPad, 18, hPad, 32);

    if (wide) {
      return SingleChildScrollView(
        padding: padding,
        // Short pages can still be pulled down to refresh.
        physics: const AlwaysScrollableScrollPhysics(),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 3, child: grades),
            const SizedBox(width: 24),
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [stats, const SizedBox(height: 8), dossier],
              ),
            ),
          ],
        ),
      );
    }

    return ListView(
      padding: padding,
      // Short pages can still be pulled down to refresh.
      physics: const AlwaysScrollableScrollPhysics(),
      children: [stats, const SizedBox(height: 8), grades, dossier],
    );
  }

  /// Grade colour: A green, B blue, C amber, P purple, F red.
  Color _gradeColor(String grade, bool d) {
    switch (grade) {
      case 'A':
        return TD.success(d);
      case 'B':
        return TD.info(d);
      case 'C':
        return TD.warning(d);
      case 'P':
        return const Color(0xFF9B51E0);
      case 'F':
        return TD.danger(d);
      default:
        return TD.muted(d);
    }
  }

  Widget _buildGradesSection(bool isDark) {
    Widget body;
    if (_resultsLocked) {
      body = TCard(
        color: TD.red(isDark),
        margin: EdgeInsets.zero,
        padding: const EdgeInsets.all(18),
        leading: TChip(
          icon: Icons.lock_outline_rounded,
          color: TD.danger(isDark),
        ),
        title: "Results are hidden",
        titleColor: TD.danger(isDark),
        subtitle: _lockOwed > 0
            ? "They appear as soon as the school records payment of the outstanding ₦${_lockOwed.toStringAsFixed(0)}."
            : "They appear as soon as the outstanding balance is paid.",
      );
    } else if (_subjectGrades.isEmpty) {
      body = Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
        decoration: BoxDecoration(
          color: TD.card(isDark),
          borderRadius: BorderRadius.circular(TD.rCard),
        ),
        child: Center(
          child: Text("No scores recorded yet.", style: TD.u(isDark)),
        ),
      );
    } else {
      body = Container(
        decoration: BoxDecoration(
          color: TD.card(isDark),
          borderRadius: BorderRadius.circular(TD.rCard),
        ),
        child: Column(
          children: [
            for (int i = 0; i < _subjectGrades.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  color: TD.line(isDark),
                  indent: 20,
                  endIndent: 20,
                ),
              _buildGradeRow(_subjectGrades[i], isDark),
            ],
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [const TLabel("Subject grades"), body],
    );
  }

  Widget _buildGradeRow(Map<String, dynamic> gradeData, bool isDark) {
    final Color gColor = _gradeColor(gradeData['grade'].toString(), isDark);
    final double scoreValue =
        (double.tryParse(gradeData['score'].toString()) ?? 0)
            .clamp(0, 100)
            .toDouble();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  gradeData['subject'].toString().toUpperCase(),
                  style: TD.h(isDark, size: 14, weight: FontWeight.w700)
                      .copyWith(letterSpacing: 0.2),
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: gColor.withValues(alpha: isDark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  "${gradeData['score']} (${gradeData['grade']})",
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: gColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: scoreValue / 100,
              minHeight: 6,
              backgroundColor: gColor.withValues(alpha: 0.14),
              valueColor: AlwaysStoppedAnimation<Color>(gColor),
            ),
          ),
        ],
      ),
    );
  }

  /// One report sheet per term, in the design the school uses for the class.
  List<Widget> _buildReportSheetList(bool isDark) {
    if (_resultsLocked || _reportTerms.isEmpty) return const [];
    final name =
        "${widget.childData['last_name'] ?? ''} ${widget.childData['first_name'] ?? ''}"
            .trim();
    return [
      for (final t in _reportTerms)
        TCard(
          color: TD.blue(isDark),
          leading: const TChip(icon: Icons.description_outlined),
          title: "${t['term']} · ${t['academic_session']}",
          subtitle:
              "Report sheet · ${t['class_level'] ?? widget.childData['class_level'] ?? ''}",
          trailing: Icon(
            Icons.chevron_right_rounded,
            color: TD.muted(isDark),
          ),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ReportCardPDFGenerator(
                studentId: widget.childData['id'].toString(),
                schoolId: widget.childData['school_id'].toString(),
                session: t['academic_session'].toString(),
                term: t['term'].toString(),
                className:
                    (t['class_level'] ?? widget.childData['class_level'] ?? '')
                        .toString(),
                studentName: name,
                admissionNo:
                    widget.childData['admission_no']?.toString() ?? 'N/A',
              ),
            ),
          ),
        ),
    ];
  }

  Widget _buildDossierSection(bool isDark, Color schoolColor, double balance) {
    // The server decides; the local balance is only the fallback.
    final bool isLocked = _resultsLocked || balance > 0;
    if (_lockOwed > balance) balance = _lockOwed;
    final Color accent = isLocked ? TD.danger(isDark) : TD.ink(isDark);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const TLabel("Report sheets and records"),
        ..._buildReportSheetList(isDark),
        TCard(
          color: isLocked ? TD.red(isDark) : TD.mint(isDark),
          onTap: isLocked
              ? () {
                  showAuthErrorDialog(
                    "Please clear the outstanding balance of ₦${balance.toStringAsFixed(0)} in the Finances tab to unlock this student's report sheet.",
                  );
                }
              : (_isGeneratingRecord ? null : _generateComprehensiveRecord),
          leading: TChip(
            icon: isLocked
                ? Icons.lock_outline_rounded
                : Icons.picture_as_pdf_outlined,
            color: accent,
          ),
          title: "Full academic dossier",
          titleColor: isLocked ? TD.danger(isDark) : null,
          subtitle: isLocked
              ? "Locked due to outstanding fees."
              : "Download the complete report history.",
          trailing: _isGeneratingRecord
              ? SizedBox(
                  width: 22,
                  height: 22,
                  child: TridetaLoader(color: schoolColor),
                )
              : Icon(
                  isLocked ? Icons.lock_rounded : Icons.download_rounded,
                  color: accent,
                ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // FINANCES
  // ---------------------------------------------------------------------------
  Widget _buildFinanceTab(bool isDark, double balance, bool wide, double hPad) {
    final formatCurrency = NumberFormat.currency(symbol: '₦');
    final bool owing = balance > 0;
    final Color statusColor = owing ? TD.danger(isDark) : TD.success(isDark);

    final Widget notice = !_isFinanceActivated
        ? TCard(
            color: TD.yellow(isDark),
            margin: const EdgeInsets.only(bottom: 14),
            leading: TChip(
              icon: Icons.info_outline_rounded,
              color: TD.warning(isDark),
            ),
            title: "Fees not set up yet",
            subtitle:
                "The school has not yet published its fee structures.",
          )
        : const SizedBox.shrink();

    final Widget outstanding = Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: owing ? TD.red(isDark) : TD.mint(isDark),
        borderRadius: BorderRadius.circular(TD.rCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TChip(
                icon: owing
                    ? Icons.account_balance_wallet_outlined
                    : Icons.verified_outlined,
                color: statusColor,
                size: 44,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  "CURRENT OUTSTANDING",
                  style: TD.label(isDark).copyWith(color: statusColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              formatCurrency.format(balance),
              style: TD.h(
                isDark,
                size: 38,
                weight: FontWeight.w700,
                color: statusColor,
              ),
            ),
          ),
          if (_pastArrears > 0) ...[
            const SizedBox(height: 8),
            Text(
              "Past terms ${formatCurrency.format(_pastArrears)} + this term ${formatCurrency.format(_thisTermOwed)}",
              style: TD.u(isDark, size: 12.5, color: statusColor),
            ),
          ],
        ],
      ),
    );

    final Widget history = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const TLabel("Payment history"),
        if (_receipts.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
            decoration: BoxDecoration(
              color: TD.card(isDark),
              borderRadius: BorderRadius.circular(TD.rCard),
            ),
            child: Center(
              child: Text("No payments made yet.", style: TD.u(isDark)),
            ),
          )
        else
          for (final tx in _receipts)
            _buildReceiptRow(tx, isDark, formatCurrency),
      ],
    );

    final padding = EdgeInsets.fromLTRB(hPad, 18, hPad, 32);

    if (wide) {
      return SingleChildScrollView(
        padding: padding,
        // Short pages can still be pulled down to refresh.
        physics: const AlwaysScrollableScrollPhysics(),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [notice, outstanding],
              ),
            ),
            const SizedBox(width: 24),
            Expanded(flex: 3, child: history),
          ],
        ),
      );
    }

    return ListView(
      padding: padding,
      // Short pages can still be pulled down to refresh.
      physics: const AlwaysScrollableScrollPhysics(),
      children: [notice, outstanding, const SizedBox(height: 8), history],
    );
  }

  Widget _buildReceiptRow(
    Map<String, dynamic> tx,
    bool isDark,
    NumberFormat formatCurrency,
  ) {
    String date = '';
    try {
      date = DateFormat('MMM d, yyyy').format(DateTime.parse(tx['created_at']));
    } catch (_) {}
    return TCard(
      color: TD.mint(isDark),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ReceiptDetailView(tx: tx)),
      ),
      leading: TChip(
        icon: Icons.receipt_long_outlined,
        color: TD.success(isDark),
      ),
      title: (tx['category'] ?? 'Fee payment').toString(),
      subtitle: date,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            formatCurrency.format(tx['amount'] ?? 0),
            style: TD.h(
              isDark,
              size: 15,
              weight: FontWeight.w700,
              color: TD.success(isDark),
            ),
          ),
          const SizedBox(width: 2),
          Icon(Icons.chevron_right_rounded, color: TD.muted(isDark)),
        ],
      ),
    );
  }

  /// Pastel stat card: white icon chip, label, big value, optional caption.
  Widget _buildStatCard(
    String title,
    String val,
    IconData icon,
    Color background,
    bool isDark,
  ) {
    // "92.5% (37/40 Days)" is shown as a big value with a small caption.
    String main = val;
    String? sub;
    final int cut = val.indexOf(' (');
    if (cut > 0 && val.endsWith(')')) {
      main = val.substring(0, cut);
      sub = val.substring(cut + 2, val.length - 1);
    }
    // Words ("No class records") read better smaller than a number.
    final bool isNumber = RegExp(r'^[\d.,]+%?$').hasMatch(main);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(TD.rCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TChip(icon: icon, size: 42),
          const SizedBox(height: 14),
          Text(title, style: TD.u(isDark, size: 13)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              main,
              style: TD.h(
                isDark,
                size: isNumber ? 28 : 16,
                weight: FontWeight.w700,
              ),
            ),
          ),
          if (sub != null) ...[
            const SizedBox(height: 2),
            Text(sub, style: TD.u(isDark, size: 12)),
          ],
        ],
      ),
    );
  }
}
