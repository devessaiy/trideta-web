import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/utils/fetch_all.dart';
import 'package:trideta_v2/utils/term_balances.dart';
import 'package:trideta_v2/services/lookup_cache.dart';
import 'package:trideta_v2/services/offline_queue.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';

import 'fee_structure_screen.dart';
import 'receipt_history_screen.dart';
import 'record_payment_screen.dart';
import 'debtors_list_screen.dart';
import 'session_archive_screen.dart' show SessionArchiveScreen;

class FinanceCentreScreen extends StatefulWidget {
  const FinanceCentreScreen({super.key});

  @override
  State<FinanceCentreScreen> createState() => _FinanceCentreScreenState();
}

class _FinanceCentreScreenState extends State<FinanceCentreScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  bool _isFeesActivated = false;
  bool _isLoading = true;

  double _rawCollected = 0.0;
  double _rawDebt = 0.0;
  int _invoiceCount = 0;
  String _activeSessionLabel = "CURRENT TERM";

  String _currentSession = "";
  String _currentTerm = "1st Term";

  @override
  void initState() {
    super.initState();
    FinanceSignal.changes.addListener(_onFinanceChanged);
    _fetchFinanceData();
  }

  @override
  void dispose() {
    FinanceSignal.changes.removeListener(_onFinanceChanged);
    super.dispose();
  }

  /// A payment or fee changed: reload quietly (the totals stay on screen).
  void _onFinanceChanged() {
    if (mounted) _fetchFinanceData();
  }

  /// Pull-to-refresh: fresh lookups, then a quiet reload.
  Future<void> _refresh() {
    LookupCache.clear();
    return _fetchFinanceData();
  }

  String get _cacheKey => 'finance:centre:${_supabase.auth.currentUser?.id}';

  bool _fetching = false;
  bool _fetchAgain = false;

  Future<void> _fetchFinanceData() async {
    // One load at a time; a change during a load runs one more after it.
    if (_fetching) {
      _fetchAgain = true;
      return;
    }
    _fetching = true;
    try {
      await _loadFinanceData();
    } finally {
      _fetching = false;
      if (_fetchAgain && mounted) {
        _fetchAgain = false;
        _fetchFinanceData();
      }
    }
  }

  /// Shows the last saved totals at once (no spinner), then the fresh ones.
  Future<bool> _showSaved() async {
    final c = await LocalCache.get(_cacheKey);
    if (c is! Map || !mounted) return false;
    setState(() {
      _isFeesActivated = c['feesOn'] == true;
      _rawCollected = (c['collected'] as num?)?.toDouble() ?? 0.0;
      _rawDebt = (c['debt'] as num?)?.toDouble() ?? 0.0;
      _invoiceCount = (c['count'] as num?)?.toInt() ?? 0;
      _activeSessionLabel = (c['label'] ?? "CURRENT TERM").toString();
      _currentSession = (c['session'] ?? "").toString();
      _currentTerm = (c['term'] ?? "1st Term").toString();
      _isLoading = false;
    });
    return true;
  }

  // ===========================================================================
  // 🚨 STRICT GLOBAL LOGIC ENGINE (CURRENT TERM ONLY)
  // ===========================================================================
  Future<void> _loadFinanceData() async {
    final showing = !_isLoading || await _showSaved();
    if (!showing && mounted) setState(() => _isLoading = true);
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;

      final schoolId = await LookupCache.mySchoolId(_supabase);
      if (schoolId == null) throw StateError('No school on this profile');

      // 1. FETCH GLOBAL ACTIVE SESSION AND TERM
      final schoolData = await LookupCache.schoolTerm(_supabase, schoolId);

      _currentSession = schoolData['current_session'] ?? "";
      _currentTerm = schoolData['current_term'] ?? "1st Term";

      // 2. FEES THAT APPLY THIS TERM. "All Terms" fees are charged once, in
      // 1st Term (their unpaid part then moves to past arrears), so they are
      // not expected again in 2nd and 3rd Term.
      // ⚡ What is owed (step 4) does not depend on steps 2-3: start it now.
      final balancesFuture = TermBalances.forSchool(
        _supabase,
        schoolId: schoolId,
        session: _currentSession,
        term: _currentTerm,
      );
      final studentsFuture = fetchAllRows(
        () => _supabase
          .from('students')
          .select('id')
          .eq('school_id', schoolId)
          .eq('is_active', true),
      );
      balancesFuture.ignore();
      studentsFuture.ignore();

      final rawFeeData = await LookupCache.feeStructures(_supabase, schoolId);

      List<Map<String, dynamic>> feeData = [];
      for (var fee in rawFeeData) {
        String feeSession = (fee['academic_session'] ?? '').toString();
        String feeTerm = (fee['academic_term'] ?? 'All Terms').toString();

        if ((feeSession == _currentSession || feeSession.isEmpty) &&
            (feeTerm == _currentTerm ||
                (feeTerm == 'All Terms' && _currentTerm == '1st Term'))) {
          feeData.add(fee);
        }
      }

      if (feeData.isNotEmpty) {
        _activeSessionLabel = "$_currentSession • $_currentTerm".toUpperCase();
      }

      // 3. MONEY RECEIVED THIS TERM (every payment stamped with this term,
      // arrears payments included), read page by page: one request returns
      // at most 1,000 rows.
      double totalCollected = 0.0;
      int validInvoiceCount = 0;
      const int pageSize = 1000;
      int from = 0;
      while (true) {
        final page = await _supabase
            .from('transactions')
            .select('amount, academic_session, academic_term')
            .eq('school_id', schoolId)
            .order('id', ascending: true)
            .range(from, from + pageSize - 1);
        for (var tx in page) {
          String txSession = (tx['academic_session'] ?? '').toString();
          String txTerm = (tx['academic_term'] ?? 'All Terms').toString();
          if ((txSession == _currentSession || txSession.isEmpty) &&
              (txTerm == _currentTerm || txTerm == 'All Terms')) {
            totalCollected += (tx['amount'] ?? 0).toDouble();
            validInvoiceCount++;
          }
        }
        if (page.length < pageSize) break;
        from += pageSize;
      }

      // 4. STILL OWED ON THIS TERM'S FEES (after any credit), worked out by
      // the database with the same rule End of Term uses. Past arrears are
      // shown on the debtors list.
      final balances = await balancesFuture;
      final studentsData = await studentsFuture;
      double totalDebt = 0.0;
      for (var student in studentsData) {
        totalDebt += balances[student['id'].toString()]?.termOwed ?? 0.0;
      }

      if (mounted) {
        setState(() {
          _isFeesActivated = feeData.isNotEmpty;
          _rawCollected = totalCollected;
          _rawDebt = totalDebt;
          _invoiceCount = validInvoiceCount;
          _isLoading = false;
        });
      }
      await LocalCache.put(_cacheKey, {
        'feesOn': feeData.isNotEmpty,
        'collected': totalCollected,
        'debt': totalDebt,
        'count': validInvoiceCount,
        'label': _activeSessionLabel,
        'session': _currentSession,
        'term': _currentTerm,
      });
    } catch (e) {
      debugPrint("Finance Fetch Error: $e");
      if (mounted) {
        setState(() => _isLoading = false);
        if (showing) return; // the saved totals stay on screen, quietly
        showAuthErrorDialog(
          "We couldn't sync your financial data. Please check your connection.",
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final f = NumberFormat.currency(symbol: '₦', decimalDigits: 0);
    if (_isLoading) return const TLoading(title: "Finance Centre");

    final actions = <({IconData icon, String title, String sub, bool locked, VoidCallback onTap})>[
      (
        icon: Icons.account_balance_wallet_rounded,
        title: "Record fee",
        sub: _isFeesActivated ? "Post a payment and print a receipt" : "Add a fee structure first",
        locked: !_isFeesActivated,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const RecordPaymentScreen()),
        ).then((_) => _fetchFinanceData()),
      ),
      (
        icon: Icons.person_search_rounded,
        title: "Debtors",
        sub: "Who still owes, by class",
        locked: false,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const DebtorsListScreen()),
        ),
      ),
      (
        icon: Icons.receipt_long_rounded,
        title: "Receipts",
        sub: "Every payment recorded",
        locked: false,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const ReceiptHistoryScreen()),
        ),
      ),
      (
        icon: Icons.tune_rounded,
        title: "Fee structure",
        sub: "Fees per class and term",
        locked: false,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const FeeStructureScreen()),
        ).then((_) => _fetchFinanceData()),
      ),
      (
        icon: Icons.archive_rounded,
        title: "Financial archive",
        sub: "Past sessions and downloads",
        locked: false,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const SessionArchiveScreen()),
        ).then((_) => _fetchFinanceData()),
      ),
    ];

    return TPage(
      title: "Finance Centre",
      onRefresh: _refresh,
      children: [
        TMaxWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              THero(
                label: "Collected · $_activeSessionLabel",
                value: f.format(_rawCollected),
                trailing: TChip(icon: Icons.account_balance_rounded, size: 44),
                children: [
                  Row(
                    children: [
                      Expanded(child: TMiniStat(label: "Outstanding", value: f.format(_rawDebt))),
                      const SizedBox(width: 10),
                      Expanded(child: TMiniStat(label: "Payments", value: "$_invoiceCount")),
                    ],
                  ),
                ],
              ),
              if (!_isFeesActivated)
                const TNotice(
                  "Add items to the fee structure to start recording payments.",
                  title: "Set up fees first",
                  tone: TTone.warning,
                ),
              const TLabel("Manage"),
              for (var i = 0; i < actions.length; i++)
                TCard(
                  color: actions[i].locked ? TD.card(d) : TD.pastel(i, d),
                  icon: actions[i].locked ? Icons.lock_outline_rounded : actions[i].icon,
                  title: actions[i].title,
                  subtitle: actions[i].sub,
                  trailing: TPill(actions[i].locked ? "Locked" : "Open"),
                  onTap: actions[i].locked ? null : actions[i].onTap,
                ),
            ],
          ),
        ),
      ],
    );
  }
}
