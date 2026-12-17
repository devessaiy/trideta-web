import 'dart:convert'; // 🚨 IMPORTED: For the Smart Shield JSON decoding
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/utils/student_finance.dart';
import 'package:trideta_v2/services/offline_queue.dart';
import 'package:trideta_v2/services/lookup_cache.dart';
import 'package:trideta_v2/widgets/lazy_indexed_stack.dart';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';

import 'package:trideta_v2/screens/parent/tabs/parent_home_tab.dart';
import 'package:trideta_v2/screens/parent/tabs/parent_wards_tab.dart';
import 'package:trideta_v2/screens/parent/tabs/parent_profile_tab.dart';
import 'package:trideta_v2/screens/parent/parent_alerts_master_detail.dart';
import 'package:trideta_v2/screens/parent/quiz/child_quiz_screens.dart';

class ParentDashboardScreen extends StatefulWidget {
  const ParentDashboardScreen({super.key});

  @override
  State<ParentDashboardScreen> createState() => _ParentDashboardScreenState();
}

class _ParentDashboardScreenState extends State<ParentDashboardScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  int _currentIndex = 0;
  bool _isLoading = true;

  String _parentName = "Parent";
  String _parentEmail = "";
  String _primarySession = "N/A";
  List<Map<String, dynamic>> _myChildren = [];
  List<Map<String, dynamic>> _alerts = [];
  bool _showAlertBrief = true;

  @override
  void initState() {
    super.initState();
    FinanceSignal.changes.addListener(_onFinanceChanged);
    _fetchParentData();
  }

  @override
  void dispose() {
    FinanceSignal.changes.removeListener(_onFinanceChanged);
    super.dispose();
  }

  /// A payment or fee changed (or the app came back on screen): reload
  /// quietly, so the new balance shows without a spinner.
  void _onFinanceChanged() {
    if (mounted) _fetchParentData(silent: true);
  }

  /// Pull-to-refresh: fresh lookups, then a quiet reload.
  Future<void> _refresh() {
    LookupCache.clear();
    return _fetchParentData(silent: true);
  }

  bool _fetching = false;
  bool _fetchAgain = false;

  // ===========================================================================
  // 🚨 SMART SHIELD UTILS (Identical to Master Detail)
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

  Future<void> _fetchParentData({bool silent = false}) async {
    // One load at a time; a change during a load runs one more (quiet) after.
    if (_fetching) {
      _fetchAgain = true;
      return;
    }
    _fetching = true;
    try {
      await _loadParentData(silent: silent);
    } finally {
      _fetching = false;
      if (_fetchAgain && mounted) {
        _fetchAgain = false;
        _fetchParentData(silent: true);
      }
    }
  }

  Future<void> _loadParentData({bool silent = false}) async {
    final cacheKey = 'dash:parent:${_supabase.auth.currentUser?.id}';
    // Show the last saved copy at once, then refresh quietly from the server.
    bool shownFromCache = silent;
    if (!silent) {
      final cached = await LocalCache.get(cacheKey);
      if (cached is Map && mounted) {
        setState(() {
          _parentName = (cached['parentName'] ?? "Parent").toString();
          _primarySession = (cached['primarySession'] ?? "N/A").toString();
          _myChildren = [
            for (final c in (cached['children'] as List? ?? const []))
              Map<String, dynamic>.from(c as Map),
          ];
          _alerts = [
            for (final a in (cached['alerts'] as List? ?? const []))
              Map<String, dynamic>.from(a as Map),
          ];
          _isLoading = false;
        });
        shownFromCache = true;
      } else {
        setState(() => _isLoading = true);
      }
    }
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;
      _parentEmail = user.email ?? "";

      final profile = await _supabase
          .from('profiles')
          .select('full_name')
          .eq('id', user.id)
          .maybeSingle();
      if (profile != null) _parentName = profile['full_name'] ?? "Parent";

      final childrenData = await _supabase
          .from('students')
          .select(
            // 🚨 FETCHED CURRENT TERM FOR THE DEBT ENGINE
            '*, schools(id, name, logo_url, brand_color, current_session, current_term, ai_quiz_enabled)',
          )
          .eq('parent_email', _parentEmail);
      _myChildren = List<Map<String, dynamic>>.from(childrenData);
      // Which children take quizzes (their class may be switched off).
      await markQuizChildren(_myChildren);

      if (_myChildren.isNotEmpty) {
        _primarySession =
            _myChildren[0]['schools']?['current_session'] ?? "N/A";
        if (_myChildren[0]['parent_name'] != null &&
            _myChildren[0]['parent_name'].toString().isNotEmpty) {
          _parentName = _myChildren[0]['parent_name'];
        }
      }

      if (_myChildren.isNotEmpty) {
        List<String> schoolIds = _myChildren
            .map((c) => c['school_id'].toString())
            .toSet()
            .toList();

        // =======================================================================
        // 🚨 SMART DEBTOR SHIELD ENGINE (Root Dashboard Version)
        // Calculates debt to ensure Home Page Previews and Notification Counters
        // DO NOT show debtor alerts to non-debtors!
        // =======================================================================
        bool hasOutstandingDebt = false;
        try {
          // One shared calculation (the same one the student profile and the
          // receipts use): past terms (negative wallet) + this term's fees
          // still unpaid, after any credit.
          // ⚡ All children are checked at the same time.
          final owed = await Future.wait([
            for (var child in _myChildren)
              StudentFinanceCalculator.forStudent(
                _supabase,
                child['id'].toString(),
              ).then((fin) => fin.totalOwed, onError: (Object e) {
                debugPrint("Error checking debt logic: $e");
                return 0.0;
              }),
          ]);
          hasOutstandingDebt = owed.any((o) => o > 0);
        } catch (e) {
          debugPrint("Error checking debt logic: $e");
        }
        // =======================================================================

        List<String> allowedAlertTypes = [
          'school_website',
          'general',
          'parent_alert',
        ];

        // 🚨 SHIELD APPLIED: Only allows debtor alerts through if they owe money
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
      }

      if (mounted) setState(() => _isLoading = false);
      await LocalCache.put(cacheKey, {
        'parentName': _parentName,
        'primarySession': _primarySession,
        'children': _myChildren,
        'alerts': _alerts,
      });
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        // Already showing the saved copy: stay quiet.
        if (shownFromCache) return;
        showAuthErrorDialog(
          "Failed to load dashboard data. Check your internet connection.",
        );
      }
    }
  }

  // ===========================================================================
  // 🖼️ UI ONLY — everything below is presentation. The data/debt/alert logic
  // above is untouched.
  // ===========================================================================
  @override
  Widget build(BuildContext context) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color bgColor = TD.bg(isDark);
    Color navBarColor = TD.card(isDark);
    Color primaryColor = Theme.of(context).primaryColor;

    final List<Widget> mobilePages = [
      ParentHomeTab(
        parentName: _parentName,
        parentEmail: _parentEmail,
        primarySession: _primarySession,
        myChildren: _myChildren,
        alerts: _alerts,
        showAlertBrief: _showAlertBrief,
        onRefresh: _refresh,
        onNavigate: (i) => setState(() => _currentIndex = i),
        onDismissAlert: () => setState(() => _showAlertBrief = false),
      ),
      ParentWardsTab(myChildren: _myChildren, onRefresh: _refresh),
      const ParentAlertsMasterDetail(),
      ParentProfileTab(parentName: _parentName),
    ];

    final List<Widget> desktopPages = [
      ParentHomeTab(
        parentName: _parentName,
        parentEmail: _parentEmail,
        primarySession: _primarySession,
        myChildren: _myChildren,
        alerts: _alerts,
        showAlertBrief: _showAlertBrief,
        onRefresh: _refresh,
        onNavigate: (i) => setState(() => _currentIndex = i),
        onDismissAlert: () => setState(() => _showAlertBrief = false),
      ),
      ParentWardsTab(myChildren: _myChildren, onRefresh: _refresh),
      const ParentAlertsMasterDetail(),
      ParentProfileTab(parentName: _parentName),
    ];

    if (_isLoading) {
      return Scaffold(
        backgroundColor: bgColor,
        body: Center(child: TridetaLoader(color: primaryColor)),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 900) {
          // Full sidebar on large desktops, slim icon rail on smaller ones.
          final bool expanded = constraints.maxWidth >= 1100;
          return Scaffold(
            backgroundColor: bgColor,
            body: Row(
              children: [
                _buildDesktopSidebar(
                  expanded,
                  isDark,
                  primaryColor,
                  navBarColor,
                ),
                Expanded(child: desktopPages[_currentIndex]),
              ],
            ),
          );
        }

        return Scaffold(
          backgroundColor: bgColor,
          // ⚡ A tab is built (and loads its data) the first time it is opened.
          body: LazyIndexedStack(index: _currentIndex, children: mobilePages),
          bottomNavigationBar: TFloatingNav(
            items: const [
              TFloatingNavItem(icon: Icons.home_outlined, activeIcon: Icons.home_rounded, label: 'Home'),
              TFloatingNavItem(icon: Icons.family_restroom_outlined, activeIcon: Icons.family_restroom, label: 'Wards'),
              TFloatingNavItem(icon: Icons.notifications_none_rounded, activeIcon: Icons.notifications_active_rounded, label: 'Alerts'),
              TFloatingNavItem(icon: Icons.person_outline, activeIcon: Icons.person, label: 'Profile'),
            ],
            index: _currentIndex,
            onTap: (i) {
                  setState(() => _currentIndex = i);
                },
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // 🖥️ DESKTOP SIDEBAR
  // ---------------------------------------------------------------------------
  Widget _buildDesktopSidebar(
    bool expanded,
    bool isDark,
    Color primaryColor,
    Color navBarColor,
  ) {
    final initial = _parentName.isNotEmpty ? _parentName[0].toUpperCase() : 'P';

    return Container(
      width: expanded ? 264 : 92,
      decoration: BoxDecoration(
        color: navBarColor,
        border: Border(right: BorderSide(color: TD.line(isDark))),
      ),
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            expanded ? 20 : 14,
            28,
            expanded ? 20 : 14,
            20,
          ),
          child: Column(
            crossAxisAlignment: expanded
                ? CrossAxisAlignment.stretch
                : CrossAxisAlignment.center,
            children: [
              // Logo
              Row(
                mainAxisAlignment: expanded
                    ? MainAxisAlignment.start
                    : MainAxisAlignment.center,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: TD.mint(isDark),
                    ),
                    child: Icon(
                      Icons.school_rounded,
                      color: TD.ink(isDark),
                      size: 24,
                    ),
                  ),
                  if (expanded) ...[
                    const SizedBox(width: 12),
                    Text(
                      "TRIDETA",
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 19,
                        letterSpacing: 2,
                        color: TD.ink(isDark),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 36),

              // Navigation
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      _buildDesktopNavItem(
                        Icons.home_rounded,
                        "Home",
                        0,
                        primaryColor,
                        isDark,
                        expanded,
                      ),
                      _buildDesktopNavItem(
                        Icons.family_restroom,
                        "Wards",
                        1,
                        primaryColor,
                        isDark,
                        expanded,
                      ),
                      _buildDesktopNavItem(
                        Icons.notifications_active_rounded,
                        "Alerts",
                        2,
                        primaryColor,
                        isDark,
                        expanded,
                      ),
                      _buildDesktopNavItem(
                        Icons.person,
                        "Profile",
                        3,
                        primaryColor,
                        isDark,
                        expanded,
                      ),
                    ],
                  ),
                ),
              ),

              // Signed-in parent
              if (expanded)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: TD.chip(isDark),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 19,
                        backgroundColor: TD.mint(isDark),
                        child: Text(
                          initial,
                          style: TextStyle(
                            color: TD.ink(isDark),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _parentName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: TD.ink(isDark),
                              ),
                            ),
                            if (_parentEmail.isNotEmpty)
                              Text(
                                _parentEmail,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: TD.muted(isDark),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              else
                CircleAvatar(
                  radius: 21,
                  backgroundColor: TD.mint(isDark),
                  child: Text(
                    initial,
                    style: TextStyle(
                      color: TD.ink(isDark),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopNavItem(
    IconData icon,
    String title,
    int index,
    Color primaryColor,
    bool isDark,
    bool expanded,
  ) {
    final bool isSelected = _currentIndex == index;
    final Color fg = isSelected ? TD.onInk(isDark) : TD.muted(isDark);

    void select() {
      setState(() => _currentIndex = index);
    }

    if (!expanded) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Tooltip(
          message: title,
          child: Material(
            color: isSelected ? TD.ink(isDark) : Colors.transparent,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: select,
              child: SizedBox(
                width: 54,
                height: 54,
                child: Icon(icon, color: fg, size: 24),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: isSelected ? TD.ink(isDark) : Colors.transparent,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: select,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(
              children: [
                Icon(icon, color: fg, size: 22),
                const SizedBox(width: 14),
                Text(
                  title,
                  style: TextStyle(
                    color: fg,
                    fontSize: 15,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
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
