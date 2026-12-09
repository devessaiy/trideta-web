import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/utils/fetch_all.dart';
import 'package:trideta_v2/utils/term_balances.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';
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
    _fetchFinanceData();
  }

  // ===========================================================================
  // 🚨 STRICT GLOBAL LOGIC ENGINE (CURRENT TERM ONLY)
  // ===========================================================================
  Future<void> _fetchFinanceData() async {
    setState(() => _isLoading = true);
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;

      final profile = await _supabase
          .from('profiles')
          .select('school_id')
          .eq('id', user.id)
          .single();
      final schoolId = profile['school_id'];

      // 1. FETCH GLOBAL ACTIVE SESSION AND TERM
      final schoolData = await _supabase
          .from('schools')
          .select('current_session, current_term')
          .eq('id', schoolId)
          .single();

      _currentSession = schoolData['current_session'] ?? "";
      _currentTerm = schoolData['current_term'] ?? "1st Term";

      // 2. FEES THAT APPLY THIS TERM. "All Terms" fees are charged once, in
      // 1st Term (their unpaid part then moves to past arrears), so they are
      // not expected again in 2nd and 3rd Term.
      final rawFeeData = await _supabase
          .from('fee_structures')
          .select('id, academic_session, academic_term')
          .eq('school_id', schoolId);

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
      final balances = await TermBalances.forSchool(
        _supabase,
        schoolId: schoolId.toString(),
        session: _currentSession,
        term: _currentTerm,
      );
      final studentsData = await fetchAllRows(
        () => _supabase
          .from('students')
          .select('id')
          .eq('school_id', schoolId)
          .eq('is_active', true),
      );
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
    } catch (e) {
      debugPrint("Finance Fetch Error: $e");
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog(
          "We couldn't sync your financial data. Please check your connection.",
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color bgColor = isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC);
    Color textColor = isDark ? Colors.white : const Color(0xFF1A1A2E);
    final currencyFormat = NumberFormat.currency(symbol: '₦', decimalDigits: 2);

    Color primaryColor = Theme.of(context).primaryColor;

    Widget mainContent = RefreshIndicator(
      onRefresh: _fetchFinanceData,
      color: primaryColor,
      child: _isLoading
          ? Center(child: TridetaLoader(color: primaryColor))
          : SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: _buildFinanceSnapshot(
                      isDark,
                      currencyFormat,
                      primaryColor,
                    ),
                  ),
                  const SizedBox(height: 30),

                  if (!_isFeesActivated) _buildSetupWarning(isDark),

                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      "FINANCIAL OPERATIONS",
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: Colors.grey.shade500,
                        fontSize: 12,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ),
                  const SizedBox(height: 15),

                  Column(
                    children: [
                      _buildActionTile(
                        context,
                        title: "Record Fee",
                        subtitle: _isFeesActivated
                            ? "Post payments"
                            : "Setup needed",
                        icon: Icons.account_balance_wallet_rounded,
                        color: Colors.green.shade600,
                        isLocked: !_isFeesActivated,
                        isDark: isDark,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const RecordPaymentScreen(),
                          ),
                        ).then((_) => _fetchFinanceData()),
                      ),
                      _buildActionTile(
                        context,
                        title: "Fee Structure",
                        subtitle: "Manage pricing",
                        icon: Icons.settings_applications_rounded,
                        color: Colors.orange.shade600,
                        isDark: isDark,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const FeeStructureScreen(),
                          ),
                        ).then((_) => _fetchFinanceData()),
                      ),
                      _buildActionTile(
                        context,
                        title: "History",
                        subtitle: "Receipt logs",
                        icon: Icons.receipt_long_rounded,
                        color: Colors.blue.shade600,
                        isDark: isDark,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const ReceiptHistoryScreen(),
                          ),
                        ),
                      ),
                      _buildActionTile(
                        context,
                        title: "Debtors List",
                        subtitle: "Track balances",
                        icon: Icons.person_search_rounded,
                        color: Colors.redAccent,
                        isDark: isDark,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const DebtorsListScreen(),
                          ),
                        ),
                      ),
                      _buildActionTile(
                        context,
                        title: "Financial Archive",
                        subtitle: "Download financial records",
                        icon: Icons.archive_rounded,
                        color: Colors.deepPurple,
                        isDark: isDark,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const SessionArchiveScreen(),
                          ),
                        ).then((_) => _fetchFinanceData()),
                      ),
                    ],
                  ),
                ],
              ),
            ),
    );

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: const Text(
          "Finance Centre",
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
                    border: Border(
                      left: BorderSide(
                        color: isDark ? Colors.white10 : Colors.grey.shade200,
                        width: 1,
                      ),
                      right: BorderSide(
                        color: isDark ? Colors.white10 : Colors.grey.shade200,
                        width: 1,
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
    );
  }

  Widget _buildFinanceSnapshot(
    bool isDark,
    NumberFormat f,
    Color primaryColor,
  ) {
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [primaryColor.withValues(alpha: 0.85), primaryColor],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -30,
            top: -30,
            child: CircleAvatar(
              radius: 70,
              backgroundColor: Colors.white.withValues(alpha: 0.1),
            ),
          ),
          Positioned(
            left: -20,
            bottom: -40,
            child: CircleAvatar(
              radius: 60,
              backgroundColor: Colors.white.withValues(alpha: 0.05),
            ),
          ),

          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      "TOTAL COLLECTED ($_activeSessionLabel)",
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const Icon(
                      Icons.account_balance_rounded,
                      color: Colors.white54,
                      size: 18,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                FittedBox(
                  child: Text(
                    f.format(_rawCollected),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 36,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.5,
                    ),
                  ),
                ),
                const SizedBox(height: 25),
                Row(
                  children: [
                    _snapshotMiniItem(
                      "Outstanding",
                      f.format(_rawDebt),
                      Icons.arrow_downward_rounded,
                    ),
                    const SizedBox(width: 30),
                    _snapshotMiniItem(
                      "Transactions",
                      _invoiceCount.toString(),
                      Icons.receipt_long_rounded,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _snapshotMiniItem(String label, String val, IconData icon) {
    return Expanded(
      child: Row(
        children: [
          Icon(icon, color: Colors.white54, size: 16),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white60,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  val,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionTile(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
    bool isLocked = false,
    required bool isDark,
  }) {
    Color textColor = isDark ? Colors.white : const Color(0xFF1A1A2E);

    return InkWell(
      onTap: isLocked ? null : onTap,
      child: Column(
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 24,
              vertical: 8,
            ),
            leading: CircleAvatar(
              radius: 24,
              backgroundColor: isLocked
                  ? Colors.grey.withValues(alpha: 0.1)
                  : color.withValues(alpha: 0.12),
              child: Icon(
                isLocked ? Icons.lock_outline_rounded : icon,
                color: isLocked ? Colors.grey : color,
                size: 24,
              ),
            ),
            title: Text(
              title,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: textColor,
              ),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                subtitle,
                style: TextStyle(
                  color: isDark ? Colors.white70 : Colors.grey.shade500,
                  fontSize: 13,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              size: 24,
              color: Colors.grey.shade400,
            ),
          ),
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
  }

  Widget _buildSetupWarning(bool isDark) {
    return Column(
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 8,
          ),
          leading: CircleAvatar(
            radius: 24,
            backgroundColor: Colors.orange.withValues(alpha: 0.1),
            child: const Icon(
              Icons.info_outline_rounded,
              color: Colors.orange,
              size: 24,
            ),
          ),
          title: const Text(
            "Setup Required",
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              "Bursary inactive. Add items to the Fee Structure to begin receiving payments.",
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.white70 : Colors.grey.shade600,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 88, right: 24),
          child: Divider(
            height: 1,
            color: isDark ? Colors.white10 : Colors.grey.shade200,
          ),
        ),
        const SizedBox(height: 15),
      ],
    );
  }
}
