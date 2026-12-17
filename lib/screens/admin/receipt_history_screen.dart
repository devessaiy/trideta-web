import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'receipt_view_screen.dart';
import 'package:trideta_v2/services/lookup_cache.dart';
import 'package:trideta_v2/services/offline_queue.dart';
import 'package:trideta_v2/utils/fetch_all.dart';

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

  /// "All" loads this many payments at a time, newest first, as you scroll.
  static const _pageSize = 50;
  static const _all = "All";

  List<Map<String, dynamic>> _transactions = [];
  bool _isLoading = true;
  bool _hasError = false;

  /// The chip that is picked: [_all] or a month label such as "Dec 2026".
  String _filter = _all;

  /// Months from this one back to the school's first payment.
  List<DateTime> _months = [];

  /// "All" only: more older payments to load, and a page on its way.
  bool _hasMore = false;
  bool _loadingMore = false;

  /// Bumped on every new load, so an answer for a chip that is no longer
  /// picked is dropped instead of replacing what is on screen.
  int _gen = 0;

  static final _chipFormat = DateFormat('MMM yyyy');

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

  String get _uid => '${_supabase.auth.currentUser?.id}';

  /// "All" keeps the key it always had; each month has its own saved copy.
  String get _cacheKey {
    final m = _monthOf(_filter);
    return m == null
        ? 'receipts:$_uid'
        : 'receipts:$_uid:${DateFormat('yyyy-MM').format(m)}';
  }

  DateTime? _monthOf(String label) {
    if (label == _all) return null;
    for (final m in _months) {
      if (_chipFormat.format(m) == label) return m;
    }
    return null;
  }

  /// Shows the last saved receipts for the picked chip at once (no spinner).
  Future<void> _showSaved() async {
    final gen = _gen;
    final c = await LocalCache.get(_cacheKey);
    if (c is! List || !mounted || gen != _gen || _transactions.isNotEmpty) return;
    setState(() {
      _transactions = [for (final x in c) Map<String, dynamic>.from(x as Map)];
      _isLoading = false;
    });
  }

  // ===========================================================================
  // 🚨 STABLE FETCH ENGINE (Pull-to-Refresh instead of WebSockets)
  // ===========================================================================
  Future<void> _initData() async {
    _months = _monthsBack(DateTime.now()); // until the first payment is known
    await _showSaved();
    await _fetchSchoolId();
    _loadMonths();
    await _fetchTransactions();
  }

  static List<DateTime> _monthsBack(DateTime oldest, [int atLeast = 1]) {
    final now = DateTime.now();
    final out = <DateTime>[];
    var m = DateTime(now.year, now.month);
    final stop = DateTime(oldest.year, oldest.month);
    while (!m.isBefore(stop) || out.length < atLeast) {
      out.add(m);
      m = DateTime(m.year, m.month - 1);
    }
    return out;
  }

  /// One tiny read: the date of the school's first payment, to list the months.
  Future<void> _loadMonths() async {
    if (_schoolId == null) return;
    try {
      final first = await _supabase
          .from('transactions')
          .select('created_at')
          .eq('school_id', _schoolId!)
          .order('created_at', ascending: true)
          .limit(1)
          .maybeSingle();
      final at = DateTime.tryParse('${first?['created_at']}')?.toLocal();
      if (mounted) setState(() => _months = _monthsBack(at ?? DateTime.now()));
    } catch (e) {
      debugPrint("Receipt months error: $e");
    }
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

  /// Pull-to-refresh: the picked chip again, from the server.
  Future<void> _refresh() async {
    if (_schoolId == null) await _fetchSchoolId();
    _loadMonths();
    await _fetchTransactions();
  }

  /// Picks a chip: shows its saved copy at once, then the server's.
  Future<void> _pick(String label) async {
    if (label == _filter) return;
    setState(() {
      _filter = label;
      _gen++;
      _transactions = [];
      _hasMore = false;
      _loadingMore = false;
      _isLoading = true;
      _hasError = false;
    });
    await _showSaved();
    await _fetchTransactions();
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

    final gen = ++_gen;
    // With receipts already on screen, reload quietly (no spinner).
    if (mounted) {
      setState(() {
        _isLoading = _transactions.isEmpty;
        _hasError = false;
      });
    }

    try {
      final month = _monthOf(_filter);
      final List<Map<String, dynamic>> data;
      bool more = false;
      if (month == null) {
        // All: as many as are already showing (at least one page), so a quiet
        // reload never shortens the list someone has scrolled down.
        final n = _transactions.length > _pageSize ? _transactions.length : _pageSize;
        final rows = await _allPage(0, n);
        more = rows.length == n;
        data = rows;
      } else {
        // One month: every payment in it and nothing else.
        final next = DateTime(month.year, month.month + 1);
        data = await fetchAllRows(
          () => _supabase
              .from('transactions')
              .select()
              .eq('school_id', _schoolId!)
              .gte('created_at', month.toUtc().toIso8601String())
              .lt('created_at', next.toUtc().toIso8601String()),
        );
        data.sort((a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
      }
      if (!mounted || gen != _gen) return;
      setState(() {
        _transactions = data;
        _hasMore = more;
        _isLoading = false;
      });
      // Saved copy: the first page for All, the whole month for a month.
      await LocalCache.put(
        _cacheKey,
        month == null && data.length > _pageSize ? data.sublist(0, _pageSize) : data,
      );
    } catch (e) {
      debugPrint("Transaction Fetch Error: $e");
      if (mounted && gen == _gen) {
        setState(() {
          _isLoading = false;
          _hasError = true;
        });
      }
    }
  }

  /// Payments [from] onwards for All, newest first ([count] of them).
  Future<List<Map<String, dynamic>>> _allPage(int from, int count) async {
    final rows = await _supabase
        .from('transactions')
        .select()
        .eq('school_id', _schoolId!)
        .order('created_at', ascending: false)
        .order('id', ascending: false)
        .range(from, from + count - 1);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// All: the next page of older payments, when the list is scrolled near its end.
  Future<void> _loadMore() async {
    if (_filter != _all || !_hasMore || _loadingMore || _isLoading || _schoolId == null) return;
    final gen = _gen;
    setState(() => _loadingMore = true);
    try {
      final rows = await _allPage(_transactions.length, _pageSize);
      if (!mounted || gen != _gen) return;
      final seen = {for (final t in _transactions) '${t['id']}'};
      setState(() {
        _transactions = [
          ..._transactions,
          for (final r in rows)
            if (!seen.contains('${r['id']}')) r,
        ];
        _hasMore = rows.length == _pageSize;
        _loadingMore = false;
      });
    } catch (e) {
      debugPrint("More receipts error: $e");
      // Stops for now; the next scroll (or pull-to-refresh) tries again.
      if (mounted && gen == _gen) setState(() => _loadingMore = false);
    }
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis == Axis.vertical &&
        n.metrics.pixels >= n.metrics.maxScrollExtent - 600) {
      _loadMore();
    }
    return false;
  }

  String _query = "";

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    if (_isLoading && _transactions.isEmpty && _filter == _all) {
      return const TLoading(title: "Receipts");
    }
    final f = NumberFormat.currency(symbol: '₦', decimalDigits: 0);
    final month = _monthOf(_filter);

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

    final String heroLabel = q.isNotEmpty
        ? "Matching"
        : month != null
            ? DateFormat('MMMM yyyy').format(month)
            : (_hasMore ? "Shown so far" : "All payments");

    final chips = TChoiceRow(
      options: [_all, for (final m in _months) _chipFormat.format(m)],
      selected: _filter,
      onSelected: _pick,
    );

    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: TPage(
        title: "Receipts",
        showBack: !widget.embedded,
        onRefresh: _refresh,
        children: [
          TMaxWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                chips,
                const SizedBox(height: 12),
                if (_isLoading && _transactions.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_hasError && _transactions.isEmpty)
                  const TEmpty(
                    icon: Icons.cloud_off_rounded,
                    title: "Could not load receipts",
                    message: "Check your connection and pull down to try again.",
                  )
                else if (_transactions.isEmpty)
                  TEmpty(
                    icon: Icons.receipt_long_rounded,
                    title: month == null ? "No payments yet" : "No payments in ${DateFormat('MMMM yyyy').format(month)}",
                    message: month == null
                        ? "Receipts appear here once payments are recorded."
                        : "Pick another month, or All.",
                  )
                else ...[
                  THero(
                    color: TD.blue(d),
                    label: heroLabel,
                    value: f.format(total),
                    caption: "${shown.length} payment${shown.length == 1 ? '' : 's'}",
                    trailing: TChip(icon: Icons.receipt_long_rounded, size: 44),
                  ),
                  const SizedBox(height: 4),
                  TSearchField(
                    hint: "Student, receipt no. or fee",
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  if (q.isNotEmpty && _hasMore)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 2),
                      child: Text(
                        "Searching the payments loaded so far. Pick a month to search all of it.",
                        style: TD.u(d),
                      ),
                    ),
                  if (shown.isEmpty)
                    const TEmpty(icon: Icons.search_off_rounded, title: "No match"),
                  for (final g in groups.entries) ...[
                    TLabel(g.key),
                    TGroup(children: [for (final tx in g.value) _buildTransactionCard(tx, d, f)]),
                  ],
                  if (_loadingMore)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5))),
                    )
                  else if (_hasMore && q.isEmpty)
                    Center(
                      child: TextButton(onPressed: _loadMore, child: const Text("Load older payments")),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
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
