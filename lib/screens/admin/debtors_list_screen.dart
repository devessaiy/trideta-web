import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/utils/fetch_all.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:flutter/services.dart';
import 'package:trideta_v2/screens/admin/record_payment_screen.dart';
import 'package:trideta_v2/utils/term_balances.dart';
import 'package:trideta_v2/services/lookup_cache.dart';
import 'package:trideta_v2/services/offline_queue.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

class DebtorsListScreen extends StatefulWidget {
  const DebtorsListScreen({super.key});

  @override
  State<DebtorsListScreen> createState() => _DebtorsListScreenState();
}

class _DebtorsListScreenState extends State<DebtorsListScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  bool _isLoading = true;
  List<Map<String, dynamic>> _debtors = [];

  bool _isFeesActivated = false;
  String _activeSessionLabel = "CURRENT TERM";
  String _classFilter = "All";

  @override
  void initState() {
    super.initState();
    FinanceSignal.changes.addListener(_onFinanceChanged);
    _fetchDebtors();
  }

  @override
  void dispose() {
    FinanceSignal.changes.removeListener(_onFinanceChanged);
    super.dispose();
  }

  /// A payment or fee changed: reload quietly (the list stays on screen).
  void _onFinanceChanged() {
    if (mounted) _fetchDebtors();
  }

  /// Pull-to-refresh: fresh lookups, then a quiet reload.
  Future<void> _refresh() {
    LookupCache.clear();
    return _fetchDebtors();
  }

  String get _cacheKey => 'debtors:${_supabase.auth.currentUser?.id}';

  bool _fetching = false;
  bool _fetchAgain = false;

  // ===========================================================================
  // 🚨 LOGIC ENGINE: UPGRADED & BULLETPROOFED (CURRENT TERM ONLY)
  Future<void> _fetchDebtors() async {
    // One load at a time; a change during a load runs one more after it.
    if (_fetching) {
      _fetchAgain = true;
      return;
    }
    _fetching = true;
    try {
      await _loadDebtors();
    } finally {
      _fetching = false;
      if (_fetchAgain && mounted) {
        _fetchAgain = false;
        _fetchDebtors();
      }
    }
  }

  /// Shows the last saved list at once (no spinner), then the fresh one.
  Future<bool> _showSaved() async {
    final c = await LocalCache.get(_cacheKey);
    if (c is! Map || !mounted) return false;
    setState(() {
      _debtors = [
        for (final x in (c['debtors'] as List? ?? const []))
          {
            ...Map<String, dynamic>.from(x as Map),
            'debt': ((x)['debt'] as num?)?.toDouble() ?? 0.0,
            'arrears': (x['arrears'] as num?)?.toDouble() ?? 0.0,
            'current': (x['current'] as num?)?.toDouble() ?? 0.0,
          },
      ];
      _isFeesActivated = c['feesOn'] == true;
      _activeSessionLabel = (c['label'] ?? "CURRENT TERM").toString();
      _isLoading = false;
    });
    return true;
  }

  Future<void> _loadDebtors() async {
    final showing = !_isLoading || await _showSaved();
    if (!showing && mounted) setState(() => _isLoading = true);
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;

      final schoolId = await LookupCache.mySchoolId(_supabase);
      if (schoolId == null) throw StateError('No school on this profile');

      // 1. FETCH ACTIVE SESSION & TERM
      final schoolData = await LookupCache.schoolTerm(_supabase, schoolId);

      String currentSession = schoolData['current_session'] ?? "";
      String currentTerm = schoolData['current_term'] ?? "";
      String sessionLabel = "CURRENT TERM";

      if (currentSession.isNotEmpty) {
        sessionLabel = "$currentSession • $currentTerm".toUpperCase();
      } else {
        if (mounted) setState(() => _isLoading = false);
        return;
      }

      // ⚡ 2-4 are independent, so they are read at the same time.
      final balancesFuture = TermBalances.forSchool(
        _supabase,
        schoolId: schoolId,
        session: currentSession,
        term: currentTerm,
      );
      final studentsFuture = fetchAllRows(
        () => _supabase
          .from('students')
          .select('id, first_name, last_name, admission_no, class_level, parent_phone')
          .eq('school_id', schoolId)
          .eq('is_active', true),
      );
      balancesFuture.ignore();
      studentsFuture.ignore();

      // 2. Get Fee Structure (STRICTLY FILTERED BY ACTIVE TIMELINE)
      final rawFeeData = await LookupCache.feeStructures(_supabase, schoolId);

      List<Map<String, dynamic>> feeData = [];
      for (var fee in rawFeeData) {
        String feeSession = (fee['academic_session'] ?? '').toString();
        String feeTerm = (fee['academic_term'] ?? 'All Terms').toString();

        // "All Terms" fees are charged once, in 1st Term; any balance moves to
        // Past Arrears at the end of 1st Term, so later terms do not list them again.
        if ((feeSession == currentSession || feeSession.isEmpty) &&
            (feeTerm == currentTerm ||
                (feeTerm == 'All Terms' && currentTerm == '1st Term'))) {
          feeData.add(fee);
        }
      }

      // 3. What each student owes, worked out by the database with the same
      // rule End of Term uses (past arrears + this term, after any credit).
      final balances = await balancesFuture;

      // 4. Names and phone numbers of active students
      final studentsData = await studentsFuture;

      List<Map<String, dynamic>> tempDebtors = [];

      for (var student in studentsData) {
        final String sId = student['id'].toString();
        final b = balances[sId];
        if (b == null || b.totalOwed <= 0) continue;
        tempDebtors.add({
          'id': sId,
          'name': '${student['first_name'] ?? ''} ${student['last_name'] ?? ''}'
              .trim(),
          'class': (student['class_level'] ?? '').toString(),
          'first_name': (student['first_name'] ?? '').toString(),
          'last_name': (student['last_name'] ?? '').toString(),
          'admission_no': student['admission_no'],
          'phone': student['parent_phone'] ?? 'No Phone Provided',
          'debt': b.totalOwed,
          'arrears': b.pastArrears,
          'current': b.termOwed,
        });
      }

      tempDebtors.sort((a, b) => b['debt'].compareTo(a['debt']));

      if (mounted) {
        setState(() {
          _debtors = tempDebtors;
          _isFeesActivated = feeData.isNotEmpty;
          _activeSessionLabel = sessionLabel;
          _isLoading = false;
        });
      }
      await LocalCache.put(_cacheKey, {
        'debtors': tempDebtors,
        'feesOn': feeData.isNotEmpty,
        'label': sessionLabel,
      });
    } catch (e) {
      debugPrint("Debtors Fetch Error: $e");
      if (mounted) {
        setState(() => _isLoading = false);
        if (showing) return; // the saved list stays on screen, quietly
        showAuthErrorDialog(
          "Failed to load debtors. Please check your internet connection.",
        );
      }
    }
  }

  Future<void> _makePhoneCall(String phoneNumber) async {
    final cleanNumber = phoneNumber.replaceAll(RegExp(r'[^\d+]'), '');
    final Uri launchUri = Uri(scheme: 'tel', path: cleanNumber);
    try {
      if (await canLaunchUrl(launchUri)) {
        await launchUrl(launchUri);
      } else {
        if (mounted) {
          showAuthErrorDialog(
            "Could not launch phone dialer. Your device might not support direct calling.",
          );
        }
      }
    } catch (e) {
      if (mounted) {
        showAuthErrorDialog("Invalid phone number format.");
      }
    }
  }

  // ===========================================================================
  // 🚨 PREMIUM UI (REFINED & STICKY)
  // ===========================================================================

  void _showContactPopup(Map<String, dynamic> debtor, NumberFormat f) {
    final String phone = (debtor['phone'] ?? '').toString();
    final bool hasPhone = phone.isNotEmpty && phone != 'No Phone Provided';
    showTSheet(
      context,
      builder: (ctx) {
        final d = TD.dark(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                TAvatar(name: debtor['name'].toString(), size: 56, background: TD.red(d)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(debtor['name'], style: TD.h(d, size: 20), maxLines: 2, overflow: TextOverflow.ellipsis),
                      Text(debtor['class'].toString(), style: TD.u(d)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            THero(
              color: TD.red(d),
              label: "Owes",
              value: f.format(debtor['debt']),
              caption: (debtor['arrears'] as double) > 0
                  ? "Includes ${f.format(debtor['arrears'])} from past terms"
                  : "For this term",
            ),
            TGroup(
              children: [
                TRow(
                  icon: Icons.phone_rounded,
                  title: hasPhone ? phone : "No phone number",
                  subtitle: "Parent contact",
                  trailing: hasPhone
                      ? TRoundButton(
                          icon: Icons.copy_rounded,
                          tooltip: "Copy",
                          background: TD.chip(d),
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: phone));
                            showTSnack(ctx, "Number copied");
                          },
                        )
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TButton(
                    "Call",
                    icon: Icons.call_rounded,
                    secondary: true,
                    onPressed: hasPhone
                        ? () {
                            Navigator.pop(ctx);
                            _makePhoneCall(phone);
                          }
                        : null,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TButton(
                    "Record fee",
                    icon: Icons.payments_rounded,
                    onPressed: () {
                      Navigator.pop(ctx);
                      _recordFor(debtor);
                    },
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Future<void> _recordFor(Map<String, dynamic> debtor) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RecordPaymentScreen(
          initialStudent: {
            'id': debtor['id'],
            'first_name': debtor['first_name'],
            'last_name': debtor['last_name'],
            'admission_no': debtor['admission_no'],
            'class_level': debtor['class'],
          },
        ),
      ),
    );
    if (mounted) _fetchDebtors();
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final f = NumberFormat.currency(symbol: '₦', decimalDigits: 0);
    if (_isLoading) return const TLoading(title: "Debtors");

    final classes = <String>{for (final x in _debtors) x['class'].toString()}.toList()..sort();
    final shown = _classFilter == 'All'
        ? _debtors
        : _debtors.where((x) => x['class'] == _classFilter).toList();
    final double total = shown.fold(0.0, (s, x) => s + (x['debt'] as double));

    return TPage(
      title: "Debtors",
      onRefresh: _refresh,
      children: [
        TMaxWidth(
          child: _debtors.isEmpty
              ? _buildEmptyState(d)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    THero(
                      color: TD.red(d),
                      label: "Outstanding",
                      value: f.format(total),
                      caption: _activeSessionLabel,
                      trailing: TPill("${shown.length} students", small: true),
                    ),
                    if (classes.length > 1) ...[
                      const SizedBox(height: 8),
                      TChoiceRow(
                        options: ['All', ...classes],
                        selected: _classFilter,
                        onSelected: (v) => setState(() => _classFilter = v),
                      ),
                    ],
                    const TLabel("Owing most first"),
                    TGroup(
                      children: [for (final x in shown) _buildDebtorRow(x, d, f)],
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildDebtorRow(Map<String, dynamic> debtor, bool d, NumberFormat f) {
    return TRow(
      leading: TAvatar(name: debtor['name'].toString(), size: 44),
      title: debtor['name'],
      subtitle: (debtor['arrears'] as double) > 0
          ? "${debtor['class']} · incl. ${f.format(debtor['arrears'])} past"
          : debtor['class'].toString(),
      trailing: Text(
        f.format(debtor['debt']),
        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: TD.danger(d)),
      ),
      onTap: () => _showContactPopup(debtor, f),
    );
  }

  Widget _buildEmptyState(bool d) {
    return TEmpty(
      icon: _isFeesActivated ? Icons.check_circle_rounded : Icons.info_outline_rounded,
      title: _isFeesActivated ? "No debtors" : "Set up fees first",
      message: _isFeesActivated
          ? "No student owes fees for this term or any past term."
          : "Add a fee structure for this term to see who owes.",
    );
  }
}
