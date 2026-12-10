import 'dart:convert'; // 🚨 IMPORTED FOR SMART SHIELD JSON DECODING
import 'package:trideta_v2/theme/t.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/utils/student_finance.dart';
import 'package:intl/intl.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

class ParentAlertsMasterDetail extends StatefulWidget {
  const ParentAlertsMasterDetail({super.key});

  @override
  State<ParentAlertsMasterDetail> createState() =>
      _ParentAlertsMasterDetailState();

  static (IconData, Color Function(bool), TTone, String) _kind(Map<String, dynamic> alert) {
    final type = (alert['type'] ?? '').toString().toLowerCase();
    if (type.contains('urgent') || type.contains('fee') || type.contains('debtor')) {
      return (Icons.payments_rounded, TD.yellow, TTone.warning, "Fees");
    }
    if (type.contains('academic') || type.contains('result')) return (Icons.school_rounded, TD.mint, TTone.success, "Academics");
    return (Icons.campaign_rounded, TD.blue, TTone.info, "School");
  }

  /// Reading pane, shared with the mobile reading screen.
  static Widget buildDetailPane(Map<String, dynamic> alert, Color primaryColor, bool isDark) {
    final d = isDark;
    final (icon, bg, tone, label) = _kind(alert);
    final created = DateTime.tryParse(alert['created_at']?.toString() ?? '');
    final school = alert['schools'] as Map?;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
      children: [
        TMaxWidth(
          maxWidth: 760,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(color: bg(d), borderRadius: BorderRadius.circular(28)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        TTag(label, tone: tone, icon: icon),
                        const Spacer(),
                        if (created != null)
                          Flexible(
                            child: Text(
                              DateFormat('d MMM yyyy · h:mm a').format(created.toLocal()),
                              textAlign: TextAlign.right,
                              style: TextStyle(fontSize: 12, color: TD.ink(d)),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(alert['title'] ?? 'Notice', style: TD.h(d, size: 24)),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        TAvatar(imageUrl: school?['logo_url'], name: school?['name']?.toString() ?? 'School', size: 36, background: TD.card(d)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text("From", style: TextStyle(fontSize: 11.5, color: TD.ink(d).withValues(alpha: 0.7))),
                              Text(
                                school?['name']?.toString() ?? 'School administration',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: TD.ink(d)),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(color: TD.card(d), borderRadius: BorderRadius.circular(28)),
                child: SelectableText(alert['message'] ?? '', style: TextStyle(fontSize: 15.5, height: 1.7, color: TD.ink(d))),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ParentAlertsMasterDetailState extends State<ParentAlertsMasterDetail> {
  final _supabase = Supabase.instance.client;

  List<Map<String, dynamic>> _alerts = [];
  List<Map<String, dynamic>> _uniqueSchools = [];
  String? _selectedFilterSchoolId;

  Map<String, dynamic>? _selectedAlert;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchAlerts();
  }

  // ===========================================================================
  // 🚨 SMART SHIELD UTILS (Copied perfectly from the Admin Engine)
  // ===========================================================================
  bool _doesItApply(
    dynamic columnData,
    String studentData, {
    bool isCategory = false,
  }) {
    String cleanStudentData = isCategory
        ? studentData.replaceAll(' ', '').toLowerCase()
        : _standardizeClass(studentData);
    if (isCategory && cleanStudentData.isEmpty) cleanStudentData = 'regular';
    if (cleanStudentData.isEmpty) return false;
    if (columnData == null) return true;

    if (columnData is String && columnData.startsWith('[')) {
      try {
        List<dynamic> parsedList = jsonDecode(columnData);
        if (parsedList.isEmpty) return true;
        for (var item in parsedList) {
          String cleanItem = isCategory
              ? item.toString().replaceAll(' ', '').toLowerCase()
              : _standardizeClass(item.toString());
          if (cleanItem == 'all' || cleanItem == cleanStudentData) return true;
        }
        return false;
      } catch (e) {
        // Fallback
      }
    }

    String colStr = isCategory
        ? columnData.toString().replaceAll(' ', '').toLowerCase()
        : _standardizeClass(columnData.toString());
    return colStr.isEmpty ||
        colStr == 'all' ||
        colStr == '[]' ||
        colStr.contains(cleanStudentData);
  }

  String _standardizeClass(String val) {
    return val
        .replaceAll(' ', '')
        .toLowerCase()
        .replaceAll('one', '1')
        .replaceAll('two', '2')
        .replaceAll('three', '3')
        .replaceAll('four', '4')
        .replaceAll('five', '5')
        .replaceAll('six', '6');
  }

  List<Map<String, dynamic>> get _filteredAlerts {
    if (_selectedFilterSchoolId == null) return _alerts;
    return _alerts
        .where((a) => a['school_id'].toString() == _selectedFilterSchoolId)
        .toList();
  }

  Future<void> _fetchAlerts() async {
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;

      final childrenData = await _supabase
          .from('students')
          .select(
            // 🚨 FETCHED CURRENT TERM FOR THE DEBT ENGINE
            '*, schools(id, name, logo_url, brand_color, current_session, current_term)',
          )
          .eq('parent_email', user.email ?? '');

      if (childrenData.isEmpty) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }

      Map<String, Map<String, dynamic>> schoolMap = {};

      for (var child in childrenData) {
        var s = child['schools'];
        if (s != null) schoolMap[s['id'].toString()] = s;
      }

      _uniqueSchools = schoolMap.values.toList();
      List<String> schoolIds = _uniqueSchools
          .map((s) => s['id'].toString())
          .toList();

      // =======================================================================
      // 🚨 SMART DEBTOR SHIELD ENGINE
      // Runs instantly in the background to calculate if this parent is owing!
      // =======================================================================
      bool hasOutstandingDebt = false;
      try {
        // One shared calculation (the same one the student profile and the
        // receipts use): past terms (negative wallet) + this term's fees
        // still unpaid, after any credit.
        for (var child in childrenData) {
          final fin = await StudentFinanceCalculator.forStudent(
            _supabase,
            child['id'].toString(),
          );
          if (fin.totalOwed > 0) {
            hasOutstandingDebt = true;
            break;
          }
        }
      } catch (e) {
        debugPrint("Error checking debt logic: $e");
      }
      // =======================================================================

      // Normal Announcements that everyone gets to see
      List<String> allowedAlertTypes = [
        'school_website',
        'general',
        'parent_alert',
      ];

      // 🚨 SHIELD APPLIED: If the parent has no debt, the app completely ignores debtor alerts!
      if (hasOutstandingDebt) {
        allowedAlertTypes.addAll(['fee_urgent', 'fee', 'urgent', 'debtor']);
      }

      final alertsData = await _supabase
          .from('alerts')
          .select('*, schools(id, name, logo_url, brand_color)')
          .filter('school_id', 'in', schoolIds)
          .filter('type', 'in', allowedAlertTypes)
          .order('created_at', ascending: false);

      List<String> fetchedAlertIds = (alertsData as List)
          .map((a) => a['id'].toString())
          .toList();
      Set<String> readAlertIds = {};

      if (fetchedAlertIds.isNotEmpty) {
        final readsData = await _supabase
            .from('alert_reads')
            .select('alert_id')
            .eq('user_id', user.id)
            .filter('alert_id', 'in', fetchedAlertIds);

        readAlertIds = (readsData as List)
            .map((r) => r['alert_id'].toString())
            .toSet();
      }

      _alerts = List<Map<String, dynamic>>.from(alertsData).map((alert) {
        alert['is_read'] = readAlertIds.contains(alert['id'].toString());
        return alert;
      }).toList();

      if (_alerts.isNotEmpty) _selectedAlert = _alerts[0];

      if (mounted) setState(() => _isLoading = false);
    } catch (e) {
      debugPrint("Failed to load alerts: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _markAsRead(Map<String, dynamic> alert, bool isMobile) async {
    final user = _supabase.auth.currentUser;
    if (user == null) return;

    setState(() {
      _selectedAlert = alert;
      int index = _alerts.indexWhere((a) => a['id'] == alert['id']);
      if (index != -1) _alerts[index]['is_read'] = true;
    });

    try {
      await _supabase.from('alert_reads').upsert({
        'alert_id': alert['id'],
        'user_id': user.id,
      });
    } catch (e) {
      debugPrint("Background read-receipt sync failed: $e");
    }

    if (isMobile && mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => MobileAlertDetailScreen(alert: alert),
        ),
      );
    }
  }

  // ===========================================================================
  // 🖼️ UI ONLY — presentation below. Fetching, the debtor shield and the
  // read-receipt sync above are untouched.
  // ===========================================================================
  @override
  Widget build(BuildContext context) {
    final bool d = TD.dark(context);
    if (_isLoading) return const TLoading(title: "Announcements");

    return LayoutBuilder(
      builder: (context, constraints) {
        final bool isMobile = constraints.maxWidth < 900;
        final double listWidth = constraints.maxWidth >= 1250 ? 420 : 370;
        final int unread = _filteredAlerts.where((a) => !(a['is_read'] ?? false)).length;

        final Widget inboxList = SizedBox(
          width: isMobile ? double.infinity : listWidth,
          child: SafeArea(
            child: RefreshIndicator(
              color: TD.ink(d),
              onRefresh: _fetchAlerts,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 120),
                children: [
                  Text("Announcements", style: TD.h(d, size: 30)),
                  const SizedBox(height: 4),
                  Text(unread == 0 ? "You're all caught up." : "$unread unread", style: TD.u(d, size: 13.5)),
                  const SizedBox(height: 14),
                  if (_uniqueSchools.length > 1) ...[
                    TChoiceRow(
                      options: ['All', for (final s in _uniqueSchools) s['name'].toString()],
                      selected: _selectedFilterSchoolId == null
                          ? 'All'
                          : (_uniqueSchools.firstWhere((s) => s['id'].toString() == _selectedFilterSchoolId, orElse: () => {'name': 'All'})['name']).toString(),
                      onSelected: (name) {
                        final match = _uniqueSchools.where((s) => s['name'].toString() == name);
                        _selectSchool(name == 'All' || match.isEmpty ? null : match.first['id'].toString());
                      },
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_filteredAlerts.isEmpty)
                    const TEmpty(icon: Icons.mark_email_read_outlined, title: "No announcements yet", message: "News from your child's school shows here.")
                  else
                    for (final alert in _filteredAlerts) _buildAlertCard(alert, isMobile, d, TD.ink(d)),
                ],
              ),
            ),
          ),
        );

        if (isMobile) return Scaffold(body: inboxList);

        return Scaffold(
          body: Row(
            children: [
              inboxList,
              Expanded(
                child: _selectedAlert == null || _filteredAlerts.isEmpty
                    ? const TEmpty(icon: Icons.mark_email_unread_outlined, title: "Pick an announcement to read")
                    : SafeArea(child: ParentAlertsMasterDetail.buildDetailPane(_selectedAlert!, TD.ink(d), d)),
              ),
            ],
          ),
        );
      },
    );
  }

  void _selectSchool(String? schoolId) {
    setState(() {
      _selectedFilterSchoolId = schoolId;
      _selectedAlert = _filteredAlerts.isNotEmpty ? _filteredAlerts[0] : null;
    });
  }

  Widget _buildAlertCard(Map<String, dynamic> alert, bool isMobile, bool d, Color primaryColor) {
    final bool isSelected = !isMobile && _selectedAlert?['id'] == alert['id'];
    final bool isUnread = !(alert['is_read'] ?? false);
    final (icon, bg, _, _) = ParentAlertsMasterDetail._kind(alert);
    final created = DateTime.tryParse(alert['created_at']?.toString() ?? '');

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: isSelected ? TD.chip(d) : TD.card(d),
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => _markAsRead(alert, isMobile),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TChip(icon: icon, background: isUnread ? bg(d) : TD.chip(d), color: isUnread ? TD.ink(d) : TD.muted(d)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              alert['title'] ?? 'Notice',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontWeight: isUnread ? FontWeight.w800 : FontWeight.w600, fontSize: 15, color: TD.ink(d)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (created != null) Text(DateFormat('d MMM').format(created.toLocal()), style: TD.u(d, size: 11.5)),
                          if (isUnread) ...[const SizedBox(width: 6), TDot(TD.info(d))],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        alert['message'] ?? '',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, height: 1.35, color: isUnread ? TD.ink(d) : TD.muted(d)),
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

class MobileAlertDetailScreen extends StatelessWidget {
  final Map<String, dynamic> alert;
  const MobileAlertDetailScreen({super.key, required this.alert});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const Padding(padding: EdgeInsets.fromLTRB(20, 8, 20, 6), child: THeader(title: "Announcement")),
            Expanded(child: ParentAlertsMasterDetail.buildDetailPane(alert, TD.ink(d), d)),
          ],
        ),
      ),
    );
  }
}
