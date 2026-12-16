import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'receipt_view_screen.dart';
import 'package:trideta_v2/services/lookup_cache.dart';
import 'package:trideta_v2/services/offline_queue.dart';

class ReceiptHistoryScreen extends StatefulWidget {
  /// True when shown as a tab (no back button).
  final bool embedded;
  const ReceiptHistoryScreen({super.key, this.embedded = false});

  @override
  State<ReceiptHistoryScreen> createState() => _ReceiptHistoryScreenState();
}

class _ReceiptHistoryScreenState extends State<ReceiptHistoryScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  String? _schoolId;

  // 🚨 ENGINE SWAP: Replaced Stream with stable State Variables
  List<Map<String, dynamic>> _transactions = [];
  bool _isLoading = true;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    FinanceSignal.changes.addListener(_onFinanceChanged);
    _initData();
  }

  @override
  void dispose() {
    FinanceSignal.changes.removeListener(_onFinanceChanged);
    super.dispose();
  }

  /// A payment or fee changed: reload quietly (the list stays on screen).
  void _onFinanceChanged() {
    if (mounted && _schoolId != null) _fetchTransactions();
  }

  String get _cacheKey => 'receipts:${_supabase.auth.currentUser?.id}';

  /// Shows the last saved receipts at once (no spinner).
  Future<void> _showSaved() async {
    final c = await LocalCache.get(_cacheKey);
    if (c is! List || !mounted || _transactions.isNotEmpty) return;
    setState(() {
      _transactions = [for (final x in c) Map<String, dynamic>.from(x as Map)];
      _isLoading = false;
    });
  }

  // ===========================================================================
  // 🚨 STABLE FETCH ENGINE (Pull-to-Refresh instead of WebSockets)
  // ===========================================================================
  Future<void> _initData() async {
    await _showSaved();
    await _fetchSchoolId();
    await _fetchTransactions();
  }

  Future<void> _fetchSchoolId() async {
    try {
      final user = _supabase.auth.currentUser;
      if (user != null) {
        _schoolId = await LookupCache.mySchoolId(_supabase);
      }
    } catch (e) {
      debugPrint("School ID Fetch Error: $e");
    }
  }

  Future<void> _fetchTransactions() async {
    if (_schoolId == null) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _hasError = true;
        });
      }
      return;
    }

    // With receipts already on screen, reload quietly (no spinner).
    if (mounted) {
      setState(() {
        _isLoading = _transactions.isEmpty;
        _hasError = false;
      });
    }

    try {
      final data = await _supabase
          .from('transactions')
          .select()
          .eq('school_id', _schoolId!)
          .order('created_at', ascending: false)
          .limit(100);

      if (mounted) {
        setState(() {
          _transactions = List<Map<String, dynamic>>.from(data);
          _isLoading = false;
        });
      }
      await LocalCache.put(_cacheKey, data);
    } catch (e) {
      debugPrint("Transaction Fetch Error: $e");
      if (mounted) {
        setState(() {
          _isLoading = false;
          _hasError = true;
        });
      }
    }
  }

  String _query = "";

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    if (_isLoading && _transactions.isEmpty) return const TLoading(title: "Receipts");
    final f = NumberFormat.currency(symbol: '₦', decimalDigits: 0);

    final q = _query.trim().toLowerCase();
    final shown = q.isEmpty
        ? _transactions
        : _transactions.where((tx) {
            final name = (tx['student_name'] ?? '').toString().toLowerCase();
            final no = (tx['receipt_no'] ?? '').toString().toLowerCase();
            final cat = (tx['category'] ?? '').toString().toLowerCase();
            return name.contains(q) || no.contains(q) || cat.contains(q);
          }).toList();
    final double total = shown.fold(0.0, (s, tx) => s + ((tx['amount'] ?? 0) as num).toDouble());

    // Group by month, newest first (list is already newest first).
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final tx in shown) {
      String key = "Earlier";
      try {
        key = DateFormat('MMMM yyyy').format(DateTime.parse(tx['created_at']).toLocal());
      } catch (_) {}
      groups.putIfAbsent(key, () => []).add(Map<String, dynamic>.from(tx));
    }

    return TPage(
      title: "Receipts",
      showBack: !widget.embedded,
      onRefresh: _fetchTransactions,
      children: [
        TMaxWidth(
          child: _hasError && _transactions.isEmpty
              ? const TEmpty(
                  icon: Icons.cloud_off_rounded,
                  title: "Could not load receipts",
                  message: "Check your connection and pull down to try again.",
                )
              : _transactions.isEmpty
              ? const TEmpty(
                  icon: Icons.receipt_long_rounded,
                  title: "No payments yet",
                  message: "Receipts appear here once payments are recorded.",
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    THero(
                      color: TD.blue(d),
                      label: q.isEmpty ? (_transactions.length >= 100 ? "Latest 100 payments" : "Recorded") : "Matching",
                      value: f.format(total),
                      caption: "${shown.length} payment${shown.length == 1 ? '' : 's'}",
                      trailing: TChip(icon: Icons.receipt_long_rounded, size: 44),
                    ),
                    const SizedBox(height: 4),
                    TSearchField(
                      hint: "Student, receipt no. or fee",
                      onChanged: (v) => setState(() => _query = v),
                    ),
                    if (shown.isEmpty)
                      const TEmpty(icon: Icons.search_off_rounded, title: "No match"),
                    for (final g in groups.entries) ...[
                      TLabel(g.key),
                      TGroup(children: [for (final tx in g.value) _buildTransactionCard(tx, d, f)]),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildTransactionCard(Map<String, dynamic> tx, bool d, NumberFormat f) {
    String dateFormatted = "";
    if (tx['created_at'] != null) {
      try {
        dateFormatted = DateFormat('d MMM, h:mm a').format(DateTime.parse(tx['created_at']).toLocal());
      } catch (_) {}
    }

    IconData catIcon = Icons.payments_rounded;
    final String category = (tx['category'] ?? '').toString().toLowerCase();
    if (category.contains('fee') || category.contains('tuition')) {
      catIcon = Icons.school_rounded;
    } else if (category.contains('uniform')) {
      catIcon = Icons.checkroom_rounded;
    } else if (category.contains('pta')) {
      catIcon = Icons.groups_rounded;
    } else if (category.contains('arrears')) {
      catIcon = Icons.history_rounded;
    }

    return TRow(
      leading: TChip(icon: catIcon, size: 44, background: TD.chip(d)),
      title: tx['student_name'] ?? 'Unknown student',
      subtitle: [
        "${tx['category'] ?? 'Fee'} · ${tx['payment_method'] ?? ''}",
        if (dateFormatted.isNotEmpty) dateFormatted,
      ].join('\n'),
      trailing: Text(
        f.format(tx['amount'] ?? 0),
        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: TD.success(d)),
      ),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ReceiptViewScreen(transactionData: tx)),
      ),
    );
  }
}
