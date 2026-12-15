import 'package:trideta_v2/utils/term_balances.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/services/read_through.dart';
import 'package:trideta_v2/services/offline_queue.dart';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/screens/admin/admin_social_tab.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';

import 'package:trideta_v2/utils/subscription_guard.dart';
import 'package:trideta_v2/services/app_activity_logger.dart'; // 🚨 INJECTED LOGGER

class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen>
    with SingleTickerProviderStateMixin, AuthErrorHandler {
  late TabController _tabController;
  final _supabase = Supabase.instance.client;

  String? _schoolId;
  String _currentSession = "";
  String _currentTerm = "1st Term";
  bool _isLoading = true;

  // Financial Health Variables
  double _collectionPercentage = 0.0;
  double _totalExpectedFees = 0.0;
  bool _isSendingDebtorAlert = false;

  // WhatsApp-style Selection Engine Variables
  bool _isSelecting = false;
  final Set<String> _selectedAlertKeys = {};
  final List<Map<String, dynamic>> _selectedAlertsData = [];

  // 🚨 ENGINE SWAP: State variables for Alerts (No Streams)
  List<Map<String, dynamic>> _alerts = [];
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (_tabController.index != 0 && _isSelecting) {
        setState(() {
          _isSelecting = false;
          _selectedAlertKeys.clear();
          _selectedAlertsData.clear();
        });
      }
      setState(() {});
    });
    _initData();
  }

  Future<void> _handleRefresh() async {
    await _initData();
    if (mounted) {
      showSuccessDialog("Sync Complete", "Data synchronized successfully!");
    }
  }

  // ===========================================================================
  // 🚨 LOGIC ENGINE: STRICTLY UNTOUCHED
  // ===========================================================================
  /// Shows the alerts saved on the phone at once, before the server answers.
  Future<void> _showSavedAlerts() async {
    try {
      final uid = _supabase.auth.currentUser?.id;
      final p = await LocalCache.get('rt:a851cdd3|profiles|$uid');
      final sid = p is Map && p['data'] is Map ? p['data']['school_id'] : null;
      if (sid == null) return;
      final a = await LocalCache.get('rt:a067b476|alerts|$sid');
      if (a is! Map || a['data'] is! List || !mounted || _alerts.isNotEmpty) return;
      final saved = [for (final x in a['data'] as List) Map<String, dynamic>.from(x as Map)];
      if (saved.isEmpty) return;
      setState(() {
        _schoolId ??= sid.toString();
        _alerts = _uniqueAlerts(saved);
        _isLoading = false;
      });
    } catch (_) {}
  }

  List<Map<String, dynamic>> _uniqueAlerts(List rawAlerts) {
    final List<Map<String, dynamic>> unique = [];
    final Set<String> seen = {};
    for (var a in rawAlerts) {
      final key = _getAlertKey(a);
      if (seen.add(key)) unique.add(a);
    }
    return unique;
  }

  Future<void> _initData() async {
    if (_alerts.isEmpty) await _showSavedAlerts();
    if (_alerts.isEmpty && mounted) setState(() => _isLoading = true);

    try {
      final user = _supabase.auth.currentUser;
      if (user != null) {
        final profile = await readThrough(
          'a851cdd3|profiles|${user.id}',
          () async => await _supabase
              .from('profiles')
              .select('school_id')
              .eq('id', user.id)
              .single(),
          fresh: const Duration(minutes: 10),
        );
        _schoolId = profile['school_id'];

        final school = await readThrough(
          'b6eeb681|schools|${_schoolId!}',
          () async => await _supabase
              .from('schools')
              .select('current_session, current_term')
              .eq('id', _schoolId!)
              .single(),
        );

        _currentSession = school['current_session'] ?? "";
        _currentTerm = school['current_term'] ?? "1st Term";

        await _checkFinancialHealth();
        await _fetchAlerts();
      }
    } catch (e) {
      debugPrint("Init Error: $e");
      if (mounted) setState(() => _hasError = true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _fetchAlerts() async {
    if (_schoolId == null) return;
    try {
      final rawAlerts = await readThrough(
        'a067b476|alerts|${_schoolId!}',
        () async => await _supabase
            .from('alerts')
            .select()
            .eq('school_id', _schoolId!)
            .order('created_at', ascending: false),
      );

      final uniqueAlerts = _uniqueAlerts(rawAlerts);

      if (mounted) {
        setState(() {
          _alerts = uniqueAlerts;
          _hasError = false;
        });
      }
    } catch (e) {
      debugPrint("Alerts Fetch Error: $e");
      if (mounted) setState(() => _hasError = true);
    }
  }

  Future<void> _checkFinancialHealth() async {
    if (_schoolId == null || _currentSession.isEmpty) return;
    try {
      // This term's fees and what has been paid on them, worked out by the
      // database with the same rule as End of Term.
      final balances = await TermBalances.forSchool(
        _supabase,
        schoolId: _schoolId!,
        session: _currentSession,
        term: _currentTerm,
      );
      double totalExpected = 0.0;
      double totalCollected = 0.0;
      for (final b in balances.values) {
        totalExpected += b.feesDue;
        totalCollected += b.feesPaid;
      }

      if (mounted) {
        setState(() {
          _totalExpectedFees = totalExpected;
          if (totalExpected > 0) {
            _collectionPercentage = (totalCollected / totalExpected) * 100;
          } else {
            _collectionPercentage = 0.0;
          }
        });
      }
    } catch (e) {
      debugPrint("Health Check Error: $e");
    }
  }

  String _getAlertKey(Map<String, dynamic> a) =>
      '${a['title']}_${a['message']}_${a['type']}';

  void _toggleSelection(Map<String, dynamic> alert) {
    String key = _getAlertKey(alert);
    setState(() {
      if (_selectedAlertKeys.contains(key)) {
        _selectedAlertKeys.remove(key);
        _selectedAlertsData.removeWhere((a) => _getAlertKey(a) == key);
      } else {
        _selectedAlertKeys.add(key);
        _selectedAlertsData.add(alert);
      }
      _isSelecting = _selectedAlertKeys.isNotEmpty;
    });
  }

  Future<void> _deleteSelectedAlerts() async {
    final bool confirm = await showTConfirm(
      context,
      icon: Icons.delete_outline_rounded,
      title: "Delete alerts?",
      message: "This permanently deletes ${_selectedAlertKeys.length} selected alert${_selectedAlertKeys.length == 1 ? '' : 's'}.",
      confirmLabel: "Delete",
      danger: true,
    );

    if (confirm == true) {
      try {
        for (var alert in _selectedAlertsData) {
          await _supabase
              .from('alerts')
              .delete()
              .eq('school_id', _schoolId!)
              .eq('title', alert['title'])
              .eq('message', alert['message']);
        }

        if (mounted) {
          showSuccessDialog("Deleted", "Selected alerts deleted successfully.");
          setState(() {
            _isSelecting = false;
            _selectedAlertKeys.clear();
            _selectedAlertsData.clear();
          });
          _fetchAlerts();
        }
      } catch (e) {
        if (mounted) showAuthErrorDialog("Error deleting alert: $e");
      }
    }
  }

  Future<void> _showDebtorOptions() async {
    final ok = await showTConfirm(
      context,
      icon: Icons.notifications_active_rounded,
      title: "Remind parents who owe",
      message:
          "Trideta works out every student's balance. Only parents with an outstanding balance for $_currentTerm, $_currentSession get this alert, in the app and as a phone notification.",
      confirmLabel: "Send reminder",
    );
    if (ok) _executeDebtorAlert();
  }

  Future<void> _executeDebtorAlert() async {
    final subGuard = SubscriptionGuard();
    bool canProceed = await subGuard.canPerformAction(context);
    if (!canProceed) return;

    setState(() => _isSendingDebtorAlert = true);
    try {
      // Who owes, worked out by the database (past arrears + this term,
      // after any credit). The database also sends the push only to these
      // students' parents.
      final balances = await TermBalances.forSchool(
        _supabase,
        schoolId: _schoolId!,
        session: _currentSession,
        term: _currentTerm,
      );
      final List<String> debtorIds = balances.values
          .where((b) => b.totalOwed > 0)
          .map((b) => b.studentId)
          .toList();

      if (debtorIds.isEmpty) {
        if (mounted) {
          showSuccessDialog(
            "No Debtors",
            "There are currently no students with outstanding balances for this term.",
          );
        }
        setState(() => _isSendingDebtorAlert = false);
        return;
      }

      await _supabase.from('alerts').insert({
        'school_id': _schoolId,
        'title': 'FEE REMINDER: $_currentSession ($_currentTerm)',
        'message':
            'Dear Parent, our records show an outstanding balance for the $_currentTerm of the $_currentSession academic session. Kindly arrange for payment to avoid administrative interruptions.',
        'type': 'fee_urgent',
      });

      // 🚨 INJECTED LOGGER
      if (_schoolId != null) {
        AppActivityLogger.log(
          schoolId: _schoolId!,
          module: 'finance',
          action: 'broadcast_debtor_alert',
        );
      }

      if (mounted) {
        showSuccessDialog(
          "Alerts Dispatched",
          "The fee reminder was sent only to the parents of the ${debtorIds.length} ${debtorIds.length == 1 ? 'student' : 'students'} who owe. Parents who have paid in full don't receive it.",
        );
        _handleRefresh();
      }
    } catch (e) {
      if (mounted) showAuthErrorDialog("Error sending alerts: $e");
    } finally {
      if (mounted) setState(() => _isSendingDebtorAlert = false);
    }
  }

  void _showCreateAlertDialog() {
    String selectedAudience = 'general';
    final titleCtrl = TextEditingController();
    final msgCtrl = TextEditingController();
    bool isSubmitting = false;
    // Alerts stay inside the app. Website posts are made from Social
    // ("Also post to website"); old website alerts still show in the list.
    const audiences = {
      'general': "General (everyone in the app)",
      'parent_alert': "Parents only",
      'teacher_alert': "Teachers only",
    };

    showTSheet(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final d = TD.dark(context);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text("New alert", style: TD.h(d, size: 22)),
              const SizedBox(height: 6),
              Text("Alerts show only inside the Trideta app. To post on your school website, use Social and switch on \"Also post to website\".", style: TD.u(d, size: 13)),
              const SizedBox(height: 16),
              TDropdown<String>(
                label: "Who gets it",
                icon: Icons.group_rounded,
                items: audiences.keys.toList(),
                itemLabel: (k) => audiences[k]!,
                value: selectedAudience,
                onChanged: (val) => setModalState(() => selectedAudience = val ?? selectedAudience),
              ),
              TextField(
                controller: titleCtrl,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: "Title", fillColor: TD.bg(d)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: msgCtrl,
                textCapitalization: TextCapitalization.sentences,
                maxLines: 4,
                decoration: InputDecoration(labelText: "Message", alignLabelWithHint: true, fillColor: TD.bg(d)),
              ),
              const SizedBox(height: 18),
              TButton(
                isSubmitting ? "Posting…" : "Post alert",
                icon: Icons.send_rounded,
                loading: isSubmitting,
                onPressed: isSubmitting
                    ? null
                    : () async {
                        if (titleCtrl.text.isEmpty || msgCtrl.text.isEmpty) {
                          showAuthErrorDialog("Title and message are required.");
                          return;
                        }
                        final subGuard = SubscriptionGuard();
                        bool canProceed = await subGuard.canPerformAction(context);
                        if (!canProceed) return;

                        setModalState(() => isSubmitting = true);
                        try {
                          await _supabase.from('alerts').insert({
                            'school_id': _schoolId,
                            'title': titleCtrl.text.trim(),
                            'message': msgCtrl.text.trim(),
                            'type': selectedAudience,
                          });
                          if (_schoolId != null) {
                            AppActivityLogger.log(schoolId: _schoolId!, module: 'communication', action: 'create_alert');
                          }
                          if (context.mounted) {
                            Navigator.pop(context);
                            showSuccessDialog("Alert posted", "Your alert has been sent.");
                            _handleRefresh();
                          }
                        } catch (e) {
                          if (context.mounted) showAuthErrorDialog("Failed to post alert: $e");
                        } finally {
                          if (context.mounted) setModalState(() => isSubmitting = false);
                        }
                      },
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    if (_isLoading) return const TLoading(title: "Alerts");
    final int tab = _tabController.index;

    return Scaffold(
      body: SafeArea(
        child: TMaxWidth(
          maxWidth: 860,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _isSelecting ? "${_selectedAlertKeys.length} selected" : "Alerts",
                        style: TD.h(d, size: 30),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (_isSelecting) ...[
                      TRoundButton(
                        icon: Icons.delete_outline_rounded,
                        tooltip: "Delete",
                        background: TD.red(d),
                        color: TD.danger(d),
                        onTap: _deleteSelectedAlerts,
                      ),
                      const SizedBox(width: 8),
                      TRoundButton(
                        icon: Icons.close_rounded,
                        tooltip: "Cancel",
                        onTap: () => setState(() {
                          _selectedAlertKeys.clear();
                          _selectedAlertsData.clear();
                          _isSelecting = false;
                        }),
                      ),
                    ] else if (tab == 0)
                      TRoundButton(
                        icon: Icons.add_rounded,
                        tooltip: "New alert",
                        background: TD.ink(d),
                        color: TD.onInk(d),
                        onTap: _showCreateAlertDialog,
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
                child: TSegmented(
                  labels: const ["Alerts", "Social"],
                  index: tab,
                  onChanged: (i) => setState(() => _tabController.index = i),
                ),
              ),
              Expanded(child: tab == 0 ? _buildAlertsTab(d) : const AdminSocialTab()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHealthCard(bool d) {
    if (_totalExpectedFees == 0) {
      return Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 12),
        child: TNotice("Waiting for fee data for $_currentTerm, $_currentSession.", tone: TTone.info, icon: Icons.info_outline_rounded),
      );
    }

    final pct = _collectionPercentage;
    final (Color bg, TTone tone, IconData icon, String title, String sub) = pct < 50
        ? (TD.red(d), TTone.danger, Icons.warning_amber_rounded, "Low collection", "Only ${pct.toStringAsFixed(1)}% of fees collected. Aim for 50% or more.")
        : pct < 60
        ? (TD.yellow(d), TTone.warning, Icons.health_and_safety_outlined, "Steady", "${pct.toStringAsFixed(1)}% collected. The minimum is met.")
        : pct < 70
        ? (TD.blue(d), TTone.info, Icons.trending_up_rounded, "Healthy", "${pct.toStringAsFixed(1)}% collected. Looking good.")
        : (TD.mint(d), TTone.success, Icons.verified_user_rounded, "Excellent", "${pct.toStringAsFixed(1)}% collected. Finances are very stable.");

    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(28)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SizedBox(
                width: 64,
                height: 64,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CircularProgressIndicator(
                      value: (pct / 100).clamp(0.0, 1.0),
                      strokeWidth: 6,
                      backgroundColor: TD.card(d),
                      valueColor: AlwaysStoppedAnimation<Color>(TD.toneFg(tone, d)),
                      strokeCap: StrokeCap.round,
                    ),
                    Center(child: Icon(icon, color: TD.ink(d), size: 26)),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("Fee collection · $_currentTerm", style: TextStyle(fontSize: 12.5, color: TD.ink(d).withValues(alpha: 0.75), fontWeight: FontWeight.w600)),
                    Text(title, style: TD.h(d, size: 20)),
                    const SizedBox(height: 4),
                    Text(sub, style: TextStyle(fontSize: 13, color: TD.ink(d), height: 1.4)),
                  ],
                ),
              ),
            ],
          ),
          if (pct < 50) ...[
            const SizedBox(height: 16),
            TButton(
              _isSendingDebtorAlert ? "Sending…" : "Remind parents who owe",
              icon: Icons.notifications_active_rounded,
              loading: _isSendingDebtorAlert,
              onPressed: _isSendingDebtorAlert ? null : _showDebtorOptions,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAlertsTab(bool d) {
    return RefreshIndicator(
      onRefresh: _handleRefresh,
      color: TD.ink(d),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
        children: [
          _buildHealthCard(d),
          if (_hasError && _alerts.isEmpty)
            const TEmpty(icon: Icons.cloud_off_rounded, title: "Could not load alerts", message: "Pull down to try again.")
          else if (_alerts.isEmpty)
            const TEmpty(icon: Icons.campaign_outlined, title: "No alerts yet", message: "Alerts you post will show here.")
          else ...[
            if (!_isSelecting) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text("Hold an alert to select it.", style: TD.u(d, size: 12))),
            for (final alert in _alerts)
              _CollapsibleAlertCard(
                alert: alert,
                isDark: d,
                isSelected: _selectedAlertKeys.contains(_getAlertKey(alert)),
                isSelecting: _isSelecting,
                onToggleSelection: _toggleSelection,
              ),
          ],
        ],
      ),
    );
  }

}

class _CollapsibleAlertCard extends StatefulWidget {
  final Map<String, dynamic> alert;
  final bool isDark;
  final bool isSelected;
  final bool isSelecting;
  final Function(Map<String, dynamic>) onToggleSelection;

  const _CollapsibleAlertCard({
    required this.alert,
    required this.isDark,
    required this.isSelected,
    required this.isSelecting,
    required this.onToggleSelection,
  });

  @override
  State<_CollapsibleAlertCard> createState() => _CollapsibleAlertCardState();
}

class _CollapsibleAlertCardState extends State<_CollapsibleAlertCard> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final d = widget.isDark;
    final type = widget.alert['type'] ?? '';
    final (IconData icon, String badge, TTone tone, Color chipBg) = switch (type) {
      'parent_alert' => (Icons.family_restroom_rounded, "Parents", TTone.info, TD.blue(d)),
      'teacher_alert' => (Icons.school_rounded, "Teachers", TTone.purple, TD.purple(d)),
      'fee_urgent' => (Icons.warning_rounded, "Debtors", TTone.danger, TD.red(d)),
      'school_website' => (Icons.public_rounded, "Website", TTone.success, TD.mint(d)),
      _ => (Icons.notifications_rounded, "Everyone", TTone.neutral, TD.yellow(d)),
    };
    final created = DateTime.tryParse(widget.alert['created_at']?.toString() ?? '')?.toLocal();

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: widget.isSelected ? TD.chip(d) : TD.card(d),
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onLongPress: () => widget.onToggleSelection(widget.alert),
          onTap: () {
            if (widget.isSelecting) {
              widget.onToggleSelection(widget.alert);
            } else {
              setState(() => _isExpanded = !_isExpanded);
            }
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                widget.isSelecting
                    ? TChip(
                        icon: widget.isSelected ? Icons.check_rounded : Icons.circle_outlined,
                        background: widget.isSelected ? TD.ink(d) : TD.chip(d),
                        color: widget.isSelected ? TD.onInk(d) : TD.muted(d),
                      )
                    : TChip(icon: icon, background: chipBg),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          TTag(badge, tone: tone),
                          const Spacer(),
                          if (created != null) Text(DateFormat('d MMM, h:mm a').format(created), style: TD.u(d, size: 11.5)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: Text(widget.alert['title'] ?? 'Notice', style: TD.t(d).copyWith(fontSize: 15.5))),
                          Icon(_isExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded, color: TD.muted(d)),
                        ],
                      ),
                      AnimatedCrossFade(
                        duration: const Duration(milliseconds: 250),
                        crossFadeState: _isExpanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
                        firstChild: const SizedBox(width: double.infinity, height: 0),
                        secondChild: Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(widget.alert['message'] ?? '', style: TextStyle(color: TD.ink(d), height: 1.5, fontSize: 13.5)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
