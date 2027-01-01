import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/utils/input_kind.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';
import 'package:trideta_v2/widgets/trideta_ui_kit.dart';

class SchoolMasterDetailsScreen extends StatefulWidget {
  final Map<String, dynamic> school;

  const SchoolMasterDetailsScreen({super.key, required this.school});

  @override
  State<SchoolMasterDetailsScreen> createState() => _SchoolMasterDetailsScreenState();
}

class _SchoolMasterDetailsScreenState extends State<SchoolMasterDetailsScreen> {
  final _supabase = Supabase.instance.client;
  final currencyFormat = NumberFormat.currency(symbol: '₦', decimalDigits: 0);

  bool _isLoading = true;
  bool _isActionInProgress = false;

  late Map<String, dynamic> _school;
  int _studentCount = 0;
  int _staffCount = 0;
  List<Map<String, dynamic>> _paymentHistory = [];
  List<Map<String, dynamic>> _auditLog = [];
  Map<String, Map<String, dynamic>> _tierInfo = {};
  List<int> _weeklyUsage = [0, 0, 0, 0, 0, 0, 0];

  @override
  void initState() {
    super.initState();
    _school = Map<String, dynamic>.from(widget.school);
    _fetchAll();
  }

  Future<void> _fetchAll() async {
    setState(() => _isLoading = true);
    try {
      final String sId = _school['id'].toString();

      final freshSchool = await _supabase.from('schools').select().eq('id', sId).single();

      final stdData = await _supabase.from('students').select('id').eq('school_id', sId);
      final staffData = await _supabase
          .from('profiles')
          .select('id')
          .eq('school_id', sId)
          .inFilter('role', ['teacher', 'bursar']);

      final payData = await _supabase
          .from('school_subscription_payments')
          .select()
          .eq('school_id', sId)
          .order('created_at', ascending: false);

      final auditData = await _supabase
          .from('subscription_audit_log')
          .select()
          .eq('school_id', sId)
          .order('created_at', ascending: false)
          .limit(50);

      final auditRows = List<Map<String, dynamic>>.from(auditData);
      final adminIds = auditRows.map((a) => a['admin_id']).whereType<String>().toSet().toList();
      Map<String, String> adminNames = {};
      if (adminIds.isNotEmpty) {
        final adminsData = await _supabase.from('profiles').select('id, full_name').inFilter('id', adminIds);
        for (var a in adminsData) {
          adminNames[a['id'].toString()] = a['full_name'] ?? 'Admin';
        }
      }
      final auditWithNames = auditRows.map((a) {
        final adminId = a['admin_id']?.toString();
        return {...a, '_admin_name': adminId == null ? 'System (Automated)' : (adminNames[adminId] ?? 'Admin')};
      }).toList();

      final tiersData = await _supabase.from('subscription_tiers').select();
      final tierMap = <String, Map<String, dynamic>>{
        for (var t in tiersData) t['tier'].toString(): Map<String, dynamic>.from(t),
      };

      final sevenDaysAgo = DateTime.now().subtract(const Duration(days: 7)).toIso8601String();
      final logsData = await _supabase
          .from('activity_logs')
          .select('created_at')
          .eq('school_id', sId)
          .gte('created_at', sevenDaysAgo);

      List<int> dailyCounts = [0, 0, 0, 0, 0, 0, 0];
      for (var row in logsData) {
        DateTime date = DateTime.parse(row['created_at']).toLocal();
        int dayIndex = (date.weekday - 1) % 7;
        dailyCounts[dayIndex]++;
      }

      if (mounted) {
        setState(() {
          _school = Map<String, dynamic>.from(freshSchool);
          _studentCount = stdData.length;
          _staffCount = staffData.length;
          _paymentHistory = List<Map<String, dynamic>>.from(payData);
          _auditLog = auditWithNames;
          _tierInfo = tierMap;
          _weeklyUsage = dailyCounts;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("School Details Fetch Error: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ── STATUS ACTIONS ──────────────────────────────────────────────

  Future<void> _confirmAndSetStatus(String newStatus, {required bool destructive}) async {
    final reasonController = TextEditingController();
    final label = {'active': 'Reactivate', 'paused_payment': 'Pause', 'terminated': 'Terminate'}[newStatus] ?? newStatus;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("$label ${_school['name']}?"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (destructive)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  "This will immediately block the school from using protected modules. Their data is preserved.",
                  style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
            TextField(
              controller: reasonController,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: "Reason (optional)", border: OutlineInputBorder()),
              maxLines: 2,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: destructive ? Colors.red : Theme.of(context).primaryColor),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(label),
          ),
        ],),
    );

    if (confirmed != true) return;

    setState(() => _isActionInProgress = true);
    try {
      await _supabase.rpc('set_school_status', params: {
        'p_school_id': _school['id'].toString(),
        'p_new_status': newStatus,
        'p_reason': reasonController.text.trim().isEmpty ? null : reasonController.text.trim(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("School status updated to ${newStatus.toUpperCase()}")),
        );
      }
      await _fetchAll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Failed: $e"), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isActionInProgress = false);
    }
  }

  Future<void> _confirmAndSetFreeGranted(bool newValue) async {
    final reasonController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(newValue ? "Grant Free Access?" : "Revoke Free Access?"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              newValue
                  ? "This school will use the app without payment, regardless of tier or expiry, until you revoke it."
                  : "This school will go back to needing an active paid subscription based on its tier and expiry date.",
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: "Reason (optional)", border: OutlineInputBorder()),
              maxLines: 2,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text("Confirm")),
        ],),
    );

    if (confirmed != true) return;

    setState(() => _isActionInProgress = true);
    try {
      await _supabase.rpc('set_free_granted', params: {
        'p_school_id': _school['id'].toString(),
        'p_is_free_granted': newValue,
        'p_reason': reasonController.text.trim().isEmpty ? null : reasonController.text.trim(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(newValue ? "Free access granted" : "Free access revoked")),
        );
      }
      await _fetchAll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Failed: $e"), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _isActionInProgress = false);
    }
  }

  // ── PLANS ───────────────────────────────────────────────────────
  // Plans from the subscription_tiers table, in their own order.
  List<Map<String, dynamic>> _sortedTiers() {
    final tiers = _tierInfo.values.toList()
      ..sort((a, b) => ((a['sort_order'] as num?) ?? 0).compareTo((b['sort_order'] as num?) ?? 0));
    return tiers;
  }

  String _tierLabel(Map<String, dynamic> t) {
    final price = (t['price_per_term'] as num?) ?? 0;
    final label = (t['label'] ?? t['tier']).toString();
    return price <= 0 ? label : "$label · ${currencyFormat.format(price)}/term";
  }

  // Paid plans for the Record payment form. Falls back to the old list if
  // the plans could not be loaded.
  List<DropdownMenuItem<String>> _paidTierItems() {
    final paid = _sortedTiers().where((t) => ((t['price_per_term'] as num?) ?? 0) > 0).toList();
    if (paid.isEmpty) {
      return const [
        DropdownMenuItem(value: 'tier_2', child: Text("Tier 2")),
        DropdownMenuItem(value: 'tier_3', child: Text("Tier 3")),
        DropdownMenuItem(value: 'tier_4', child: Text("Tier 4")),
      ];
    }
    return [
      for (final t in paid)
        DropdownMenuItem(value: t['tier'].toString(), child: Text(_tierLabel(t), overflow: TextOverflow.ellipsis)),
    ];
  }

  Future<void> _showChangePlanDialog(String currentTier) async {
    final tiers = _sortedTiers();
    if (tiers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Plans could not be loaded. Pull to refresh and try again.")),
      );
      return;
    }
    String chosen = tiers.any((t) => t['tier'] == currentTier) ? currentTier : tiers.first['tier'].toString();
    final reasonController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text("Change plan"),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "Moves this school to another plan now, with no payment recorded. The expiry date stays as it is.",
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: chosen,
                isExpanded: true,
                decoration: const InputDecoration(labelText: "New plan", border: OutlineInputBorder()),
                items: [
                  for (final t in tiers)
                    DropdownMenuItem(value: t['tier'].toString(), child: Text(_tierLabel(t), overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setDialogState(() => chosen = v ?? chosen),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: "Reason (required)", border: OutlineInputBorder()),
                maxLines: 2,
                onChanged: (_) => setDialogState(() {}),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
            FilledButton(
              onPressed: reasonController.text.trim().isEmpty || chosen == currentTier
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text("Change plan"),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true) return;

    setState(() => _isActionInProgress = true);
    try {
      await _supabase.rpc('set_school_tier', params: {
        'p_school_id': _school['id'].toString(),
        'p_tier': chosen,
        'p_reason': reasonController.text.trim(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Plan changed")));
      }
      await _fetchAll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Failed: $e"), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _isActionInProgress = false);
    }
  }

  Future<void> _confirmAndSetStaffAttendance(bool activate) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(activate ? "Activate Staff Attendance?" : "Deactivate Staff Attendance?"),
        content: Text(
          activate
              ? "Staff of ${_school['name']} will see Check in / Check out, and the admin gets the staff register. It works only while the school is on Premium or Enterprise."
              : "Check-in stops for ${_school['name']}. Records already made are kept.",
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(activate ? "Activate" : "Deactivate")),
        ],),
    );
    if (confirmed != true) return;

    setState(() => _isActionInProgress = true);
    try {
      await _supabase
          .from('schools')
          .update({'staff_attendance_enabled': activate})
          .eq('id', _school['id'].toString());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(activate ? "Staff attendance activated" : "Staff attendance deactivated"),),
        );
      }
      await _fetchAll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Failed: $e"), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _isActionInProgress = false);
    }
  }

  Future<void> _confirmAndSetSocial(bool activate) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(activate ? "Switch on Social Space?" : "Switch off Social Space?"),
        content: Text(
          activate
              ? "Parents, students and staff of ${_school['name']} get the school feed with photos and likes. It works only while the school's subscription is paid and active."
              : "The school feed disappears for ${_school['name']}. Posts and likes are kept.",
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(activate ? "Switch on" : "Switch off")),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _isActionInProgress = true);
    try {
      await _supabase.from('schools').update({'social_enabled': activate}).eq('id', _school['id'].toString());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(activate ? "Social Space switched on" : "Social Space switched off")),
        );
      }
      await _fetchAll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Failed: $e"), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _isActionInProgress = false);
    }
  }

  // ── PAYMENT SHEET ───────────────────────────────────────────────

  void _showPaymentBottomSheet(Color primaryColor, bool isDark) {
    Color sheetColor = TD.card(isDark);
    Color textColor = TD.ink(isDark);

    final amountController = TextEditingController();
    final referenceController = TextEditingController();
    final notesController = TextEditingController();
    String selectedCycle = 'termly';
    String selectedTier = 'tier_2';
    String selectedMethod = 'bank_transfer';
    bool isSaving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) {
          return Container(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              left: 24,
              right: 24,
              top: 20,
            ),
            decoration: BoxDecoration(color: sheetColor, borderRadius: const BorderRadius.vertical(top: Radius.circular(30))),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 5,
                      decoration: BoxDecoration(color: TD.line(isDark), borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text("Record Payment", style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: textColor)),
                  const SizedBox(height: 8),
                  Text(
                    "Logs the transaction, activates the school, and updates the subscription expiry date. If the school's current period is still running, the new period starts when it ends, so no paid days are lost.",
                    style: TextStyle(fontSize: 13, color: TD.muted(isDark), height: 1.4),
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: amountController,
                    keyboardType: InputKind.money,
                    inputFormatters: InputKind.amount,
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: primaryColor),
                    decoration: InputDecoration(
                      labelText: "Amount Received",
                      prefixText: "₦ ",
                      prefixStyle: TextStyle(color: primaryColor, fontWeight: FontWeight.bold, fontSize: 20),
                      filled: true,
                      fillColor: primaryColor.withValues(alpha: 0.05),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 20),
                  TFieldPair(
                    minFieldWidth: 120,
                    gap: 15,
                    first: DropdownButtonFormField<String>(
                          initialValue: selectedCycle,
                          dropdownColor: sheetColor,
                          decoration: _sheetFieldDecoration("Cycle", isDark),
                          items: const [
                            DropdownMenuItem(value: 'termly', child: Text("Termly")),
                            DropdownMenuItem(value: 'monthly', child: Text("Monthly")),
                            DropdownMenuItem(value: 'yearly', child: Text("Yearly")),
                          ],
                          onChanged: (val) => setSheetState(() => selectedCycle = val!),
                        ),
                    second: DropdownButtonFormField<String>(
                          initialValue: selectedTier,
                          dropdownColor: sheetColor,
                          decoration: _sheetFieldDecoration("Plan", isDark),
                          isExpanded: true,
                          items: _paidTierItems(),
                          onChanged: (val) => setSheetState(() => selectedTier = val!),
                        ),
                  ),
                  const SizedBox(height: 15),
                  DropdownButtonFormField<String>(
                    initialValue: selectedMethod,
                    dropdownColor: sheetColor,
                    decoration: _sheetFieldDecoration("Payment Method", isDark),
                    items: const [
                      DropdownMenuItem(value: 'bank_transfer', child: Text("Bank Transfer")),
                      DropdownMenuItem(value: 'cash', child: Text("Cash")),
                      DropdownMenuItem(value: 'pos', child: Text("POS")),
                      DropdownMenuItem(value: 'cheque', child: Text("Cheque")),
                      DropdownMenuItem(value: 'other', child: Text("Other")),
                    ],
                    onChanged: (val) => setSheetState(() => selectedMethod = val!),
                  ),
                  const SizedBox(height: 15),
                  TextField(
                    controller: referenceController,
                    decoration: _sheetFieldDecoration("Reference / Receipt No. (optional)", isDark),
                  ),
                  const SizedBox(height: 15),
                  TextField(
                    controller: notesController,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: _sheetFieldDecoration("Notes (optional)", isDark),
                    maxLines: 2,
                  ),
                  const SizedBox(height: 35),
                  SizedBox(
                    width: double.infinity,
                    height: 55,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(),
                      onPressed: isSaving
                          ? null
                          : () async {
                              final rawAmt = amountController.text.replaceAll(',', '').replaceAll(' ', '');
                              final amt = double.tryParse(rawAmt);
                              if (amt == null || amt <= 0) return;

                              setSheetState(() => isSaving = true);
                              try {
                                final sId = _school['id'].toString();
                                final now = DateTime.now();
                                final periodEnd = selectedCycle == 'yearly'
                                    ? now.add(const Duration(days: 365))
                                    : selectedCycle == 'monthly'
                                        ? DateTime(now.year, now.month + 1, now.day)
                                        : now.add(const Duration(days: 90));

                                // One atomic server-side call: records the payment,
                                // activates the school, sets the new expiry date,
                                // and writes the audit log entry.
                                await _supabase.rpc('record_manual_payment', params: {
                                  'p_school_id': sId,
                                  'p_amount': amt,
                                  'p_tier': selectedTier,
                                  'p_payment_cycle': selectedCycle,
                                  'p_period_start': now.toIso8601String().split('T')[0],
                                  'p_period_end': periodEnd.toIso8601String().split('T')[0],
                                  'p_payment_method': selectedMethod,
                                  'p_reference': referenceController.text.trim().isEmpty ? null : referenceController.text.trim(),
                                  'p_notes': notesController.text.trim().isEmpty ? null : notesController.text.trim(),
                                });

                                if (context.mounted) {
                                  Navigator.pop(ctx);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text("Payment securely recorded & school activated!"),),
                                  );
                                  _fetchAll();
                                }
                              } catch (e) {
                                setSheetState(() => isSaving = false);
                                debugPrint(e.toString());
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context)
                                      .showSnackBar(SnackBar(content: Text("Failed: $e"), backgroundColor: Colors.red));
                                }
                              }
                            },
                      icon: isSaving ? const SizedBox.shrink() : const Icon(Icons.check_circle_rounded),
                      label: isSaving
                          ? const TridetaLoader()
                          : const Text("AUTHORIZE PAYMENT", style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.0)),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  InputDecoration _sheetFieldDecoration(String label, bool isDark) {
    return InputDecoration(
      labelText: label,
      filled: true,
      fillColor: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.grey.shade100,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide.none),
    );
  }

  // ── BUILD ────────────────────────────────────────────────────────

  // ===========================================================================
  // 🖼️ UI ONLY — presentation below. Data loading, status changes, free-access
  // toggle and the payment sheet above are unchanged.
  // ===========================================================================
  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color primaryColor = Theme.of(context).primaryColor;

    final String status = _school['subscription_status']?.toString() ?? 'active';
    final bool isActive = status == 'active';
    final bool isPaused = status == 'paused_payment';
    final bool isTerminated = status == 'terminated';
    final bool isFreeGranted = _school['is_free_granted'] == true;
    final String tier = (_school['subscription_tier'] ?? 'tier_1').toString();
    final tierMeta = _tierInfo[tier];

    Color statusColor = isActive
        ? Colors.green
        : (isPaused ? TD.warning(false) : Colors.red);
    String displayStatus = isActive
        ? 'ACTIVE'
        : (isPaused ? 'PAUSED (OWING)' : 'TERMINATED');

    String? expiryText;
    if (!isFreeGranted &&
        tier != 'tier_1' &&
        _school['subscription_expiry_date'] != null) {
      final expiry = DateTime.tryParse(_school['subscription_expiry_date']);
      if (expiry != null) {
        final daysLeft = expiry.difference(DateTime.now()).inDays;
        expiryText = daysLeft < 0
            ? "Expired ${-daysLeft} day${-daysLeft == 1 ? '' : 's'} ago"
            : daysLeft == 0
            ? "Expires today"
            : "$daysLeft day${daysLeft == 1 ? '' : 's'} remaining";
      }
    }

    final header = _buildSchoolHeader(isDark, primaryColor);
    final statusCard = _buildStatusCard(
      isDark: isDark,
      statusColor: statusColor,
      displayStatus: displayStatus,
      isActive: isActive,
      isTerminated: isTerminated,
      isFreeGranted: isFreeGranted,
      tier: tier,
      tierMeta: tierMeta,
      expiryText: expiryText,
    );
    final metrics = Row(
      children: [
        Expanded(
          child: _buildMetricCard(
            "Students",
            _studentCount.toString(),
            Icons.groups_rounded,
            Colors.blue,
            isDark,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: _buildMetricCard(
            "Active Staff",
            _staffCount.toString(),
            Icons.badge_rounded,
            Colors.purple,
            isDark,
          ),
        ),
      ],
    );
    final chart = _buildUsageChart(isDark, primaryColor);
    final ledger = _buildLedger(isDark);
    final audit = _buildAudit(isDark);

    return Scaffold(
      backgroundColor: PUi.bg(isDark),
      body: PBackdrop(
        accent: primaryColor,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // ─── TOP BAR ───
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 20, 0),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.maybePop(context),
                      style: IconButton.styleFrom(
                        backgroundColor: PUi.surface(isDark),
                        side: BorderSide(color: PUi.border(isDark)),
                        minimumSize: const Size(44, 44),
                      ),
                      icon: Icon(
                        Icons.arrow_back_rounded,
                        color: PUi.ink(isDark),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      "Intelligence Hub",
                      style: PUi.title(isDark, size: 22),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _isLoading
                    ? Center(child: TridetaLoader(color: primaryColor))
                    : AbsorbPointer(
                        absorbing: _isActionInProgress,
                        child: Stack(
                          children: [
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final bool wide = constraints.maxWidth >= 900;
                                final Widget body = wide
                                    ? Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            flex: 5,
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                header,
                                                const SizedBox(height: 22),
                                                statusCard,
                                                const SizedBox(height: 22),
                                                metrics,
                                                const SizedBox(height: 22),
                                                chart,
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 32),
                                          Expanded(
                                            flex: 6,
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                ledger,
                                                const SizedBox(height: 32),
                                                audit,
                                              ],
                                            ),
                                          ),
                                        ],
                                      )
                                    : Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          header,
                                          const SizedBox(height: 20),
                                          statusCard,
                                          const SizedBox(height: 20),
                                          metrics,
                                          const SizedBox(height: 20),
                                          chart,
                                          const SizedBox(height: 30),
                                          ledger,
                                          const SizedBox(height: 30),
                                          audit,
                                        ],
                                      );

                                return SingleChildScrollView(
                                  physics: const BouncingScrollPhysics(),
                                  padding: EdgeInsets.fromLTRB(
                                    wide ? 40 : 20,
                                    wide ? 28 : 16,
                                    wide ? 40 : 20,
                                    120,
                                  ),
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 1180,
                                      ),
                                      child: body,
                                    ),
                                  ),
                                );
                              },
                            ),
                            if (_isActionInProgress)
                              Container(
                                color: Colors.black.withValues(alpha: 0.2),
                                child: Center(
                                  child: TridetaLoader(color: primaryColor),
                                ),
                              ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: TD.ink(isDark),
        foregroundColor: TD.onInk(isDark),
        onPressed: () => _showPaymentBottomSheet(primaryColor, isDark),
        icon: const Icon(Icons.add_card_rounded),
        label: const Text("Record payment", style: TextStyle(fontWeight: FontWeight.w700)),
      ),
    );
  }

  // ─── HEADER ───
  Widget _buildSchoolHeader(bool isDark, Color primaryColor) {
    return PCard(
      radius: 30,
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 24),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: primaryColor.withValues(alpha: 0.4),
                  width: 2,
                ),
              ),
              child: CircleAvatar(
                radius: 46,
                backgroundColor: PUi.tint(primaryColor, isDark, 0.12),
                backgroundImage: _school['logo_url'] != null
                    ? PhotoStore.image(_school['logo_url'])
                    : null,
                child: _school['logo_url'] == null
                    ? Icon(Icons.domain_rounded, size: 40, color: primaryColor)
                    : null,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              _school['name'] ?? 'Unnamed School',
              textAlign: TextAlign.center,
              style: PUi.title(isDark, size: 24),
            ),
            const SizedBox(height: 6),
            Text(
              _school['acronym'] ?? '',
              style: TextStyle(
                color: PUi.muted(isDark),
                fontWeight: FontWeight.w700,
                letterSpacing: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── SUBSCRIPTION STATUS ───
  Widget _buildStatusCard({
    required bool isDark,
    required Color statusColor,
    required String displayStatus,
    required bool isActive,
    required bool isTerminated,
    required bool isFreeGranted,
    required String tier,
    required Map<String, dynamic>? tierMeta,
    required String? expiryText,
  }) {
    return PCard(
      radius: 30,
      padding: const EdgeInsets.all(22),
      borderColor: statusColor.withValues(alpha: 0.35),
      borderWidth: 1.5,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              PPill(text: displayStatus, color: statusColor),
              if (isFreeGranted)
                const PPill(text: "FREE/GRANTED", color: Colors.teal),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            tierMeta != null
                ? "${tierMeta['label']} (${tier.toUpperCase()}) • ${currencyFormat.format(tierMeta['price_per_term'] ?? 0)}/term"
                : tier.toUpperCase(),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 15.5,
              height: 1.35,
              color: PUi.ink(isDark),
            ),
          ),
          if (isFreeGranted) ...[
            const SizedBox(height: 6),
            Text(
              "Free access: gets every feature and limit of the Enterprise plan",
              style: TextStyle(color: PUi.muted(isDark), fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _isActionInProgress ? null : () => _showChangePlanDialog(tier),
              icon: const Icon(Icons.swap_vert_rounded, size: 18),
              label: const Text("Change plan", style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
          if (expiryText != null) ...[
            const SizedBox(height: 6),
            Text(
              expiryText,
              style: TextStyle(
                color: expiryText.contains('Expired')
                    ? Colors.red
                    : PUi.muted(isDark),
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Divider(height: 1, color: PUi.border(isDark)),
          ),

          // Free/Granted toggle
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  "Free / Granted Access",
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: PUi.ink(isDark),
                    fontSize: 14,
                  ),
                ),
              ),
              Switch(
                value: isFreeGranted,
                activeThumbColor: Colors.teal,
                onChanged: (v) => _confirmAndSetFreeGranted(v),
              ),
            ],
          ),

          // Staff attendance: built switched off; Trideta activates it per school.
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Staff Attendance",
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: PUi.ink(isDark),
                        fontSize: 14,
                      ),
                    ),
                    Text(
                      (_school['is_free_granted'] == true ||
                              ['tier_3', 'tier_4'].contains(_school['subscription_tier']))
                          ? "Premium feature · daily staff check-in"
                          : "Needs the Premium or Enterprise plan to work",
                      style: TextStyle(color: PUi.muted(isDark), fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              Switch(
                value: _school['staff_attendance_enabled'] == true,
                activeThumbColor: Colors.indigo,
                onChanged: _isActionInProgress
                    ? null
                    : (v) => _confirmAndSetStaffAttendance(v),
              ),
            ],
          ),

          // Social Space: built switched off; Trideta switches it on per school.
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Social Space",
                      style: TextStyle(fontWeight: FontWeight.w700, color: PUi.ink(isDark), fontSize: 14),
                    ),
                    Text(
                      "School feed with photos and likes · paid schools only",
                      style: TextStyle(color: PUi.muted(isDark), fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              Switch(
                value: _school['social_enabled'] == true,
                activeThumbColor: Colors.indigo,
                onChanged: _isActionInProgress ? null : (v) => _confirmAndSetSocial(v),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Status action buttons
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (!isActive)
                _statusButton(
                  "Reactivate",
                  Colors.green,
                  Icons.check_circle_outline_rounded,
                  () => _confirmAndSetStatus('active', destructive: false),
                ),
              if (isActive)
                _statusButton(
                  "Pause",
                  TD.warning(false),
                  Icons.pause_circle_outline_rounded,
                  () => _confirmAndSetStatus('paused_payment', destructive: false),
                ),
              if (!isTerminated)
                _statusButton(
                  "Terminate",
                  Colors.red,
                  Icons.block_rounded,
                  () => _confirmAndSetStatus('terminated', destructive: true),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ─── WEEKLY ACTIVITY ───
  Widget _buildUsageChart(bool isDark, Color primaryColor) {
    return PCard(
      radius: 30,
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PIconBadge(
                icon: Icons.insights_rounded,
                color: TD.warning(false),
                size: 38,
                iconSize: 18,
              ),
              const SizedBox(width: 12),
              Text("WEEKLY ACTIVITY", style: PUi.sectionLabel(isDark)),
            ],
          ),
          const SizedBox(height: 26),
          SizedBox(
            height: 110,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: List.generate(7, (index) {
                int maxUsage = _weeklyUsage.reduce(
                  (curr, next) => curr > next ? curr : next,
                );
                if (maxUsage == 0) maxUsage = 1;
                double heightFactor = (_weeklyUsage[index] / maxUsage).clamp(
                  0.1,
                  1.0,
                );
                return Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Container(
                      width: 20,
                      height: 80 * heightFactor,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: primaryColor,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      ["M", "T", "W", "T", "F", "S", "S"][index],
                      style: TextStyle(
                        fontSize: 11,
                        color: PUi.muted(isDark),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(String text, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 14),
      child: Text(text, style: PUi.sectionLabel(isDark)),
    );
  }

  // ─── PAYMENT HISTORY ───
  Widget _buildLedger(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionLabel("FINANCIAL LEDGER", isDark),
        if (_paymentHistory.isEmpty)
          PCard(
            radius: 26,
            padding: const EdgeInsets.all(28),
            child: Center(
              child: Text(
                "No payment records found.",
                style: TextStyle(color: PUi.muted(isDark)),
              ),
            ),
          )
        else
          PCard(
            radius: 26,
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (int index = 0; index < _paymentHistory.length; index++) ...[
                  if (index > 0)
                    Divider(
                      height: 1,
                      color: PUi.border(isDark),
                      indent: 20,
                      endIndent: 20,
                    ),
                  _buildPaymentRow(_paymentHistory[index], isDark),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildPaymentRow(Map<String, dynamic> payment, bool isDark) {
    DateTime date = DateTime.parse(payment['created_at']).toLocal();
    final isPending = payment['status'] == 'pending';
    final isFailed = payment['status'] == 'failed';
    final provider = (payment['provider'] ?? 'manual').toString();
    final Color c = isFailed
        ? Colors.red
        : (isPending ? TD.warning(false) : Colors.green);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        children: [
          PIconBadge(
            icon: isFailed
                ? Icons.close_rounded
                : (isPending
                      ? Icons.hourglass_top_rounded
                      : Icons.arrow_downward_rounded),
            color: c,
            size: 46,
            iconSize: 20,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  currencyFormat.format(payment['amount_paid'] ?? 0),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: PUi.ink(isDark),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  "${(payment['tier_paid_for'] ?? '').toString().toUpperCase()} • ${payment['payment_cycle']} • ${provider.toUpperCase()}",
                  style: TextStyle(
                    fontSize: 12,
                    color: PUi.muted(isDark),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            DateFormat('MMM dd, yyyy').format(date),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: PUi.muted(isDark),
            ),
          ),
        ],
      ),
    );
  }

  // ─── AUDIT / STATUS HISTORY ───
  Widget _buildAudit(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionLabel("STATUS & AUDIT HISTORY", isDark),
        if (_auditLog.isEmpty)
          PCard(
            radius: 26,
            padding: const EdgeInsets.all(28),
            child: Center(
              child: Text(
                "No audit history yet.",
                style: TextStyle(color: PUi.muted(isDark)),
              ),
            ),
          )
        else
          PCard(
            radius: 26,
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (int index = 0; index < _auditLog.length; index++) ...[
                  if (index > 0)
                    Divider(
                      height: 1,
                      color: PUi.border(isDark),
                      indent: 20,
                      endIndent: 20,
                    ),
                  _buildAuditRow(_auditLog[index], isDark),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildAuditRow(Map<String, dynamic> entry, bool isDark) {
    DateTime date = DateTime.parse(entry['created_at']).toLocal();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PIconBadge(
            icon: _iconForAction(entry['action']),
            color: PUi.muted(isDark),
            size: 42,
            iconSize: 19,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _formatAction(entry['action']),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: PUi.ink(isDark),
                  ),
                ),
                const SizedBox(height: 4),
                if (entry['previous_value'] != null ||
                    entry['new_value'] != null)
                  Text(
                    "${entry['previous_value'] ?? '—'} → ${entry['new_value'] ?? '—'}",
                    style: TextStyle(fontSize: 12, color: PUi.muted(isDark)),
                  ),
                if (entry['reason'] != null &&
                    entry['reason'].toString().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '"${entry['reason']}"',
                      style: TextStyle(
                        fontSize: 12,
                        color: PUi.muted(isDark),
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
                const SizedBox(height: 4),
                Text(
                  "by ${entry['_admin_name']} • ${DateFormat('MMM dd, yyyy • hh:mm a').format(date)}",
                  style: TextStyle(
                    fontSize: 11,
                    color: PUi.muted(isDark).withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusButton(
    String label,
    Color color,
    IconData icon,
    VoidCallback onPressed,
  ) {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color.withValues(alpha: 0.5), width: 1.2),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      ),
      onPressed: onPressed,
      icon: Icon(icon, size: 17),
      label: Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
      ),
    );
  }

  IconData _iconForAction(String? action) {
    switch (action) {
      case 'status_change':
        return Icons.sync_alt_rounded;
      case 'manual_payment':
        return Icons.payments_rounded;
      case 'paystack_payment_verified':
        return Icons.verified_rounded;
      case 'free_grant':
        return Icons.card_giftcard_rounded;
      case 'free_revoke':
        return Icons.remove_circle_outline_rounded;
      case 'auto_pause_cap_exceeded':
        return Icons.groups_rounded;
      case 'auto_pause_expired':
        return Icons.timer_off_rounded;
      default:
        return Icons.history_rounded;
    }
  }

  String _formatAction(String? action) {
    switch (action) {
      case 'status_change':
        return 'Status Changed';
      case 'manual_payment':
        return 'Manual Payment Recorded';
      case 'paystack_payment_verified':
        return 'Paystack Payment Verified';
      case 'free_grant':
        return 'Free Access Granted';
      case 'free_revoke':
        return 'Free Access Revoked';
      case 'auto_pause_cap_exceeded':
        return 'Auto-Paused: Student Cap Exceeded';
      case 'auto_pause_expired':
        return 'Auto-Paused: Subscription Expired';
      default:
        return (action ?? 'Unknown Action').replaceAll('_', ' ').toUpperCase();
    }
  }

  Widget _buildMetricCard(
    String title,
    String count,
    IconData icon,
    Color color,
    bool isDark,
  ) {
    return PCard(
      radius: 26,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PIconBadge(icon: icon, color: color, size: 42, iconSize: 20),
          const SizedBox(height: 16),
          Text(
            count,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              color: PUi.ink(isDark),
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            title,
            style: TextStyle(
              fontSize: 12.5,
              color: PUi.muted(isDark),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
