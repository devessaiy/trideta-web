import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';

import 'package:trideta_v2/widgets/trideta_loader.dart';
import 'package:trideta_v2/widgets/trideta_ui_kit.dart';
import 'package:trideta_v2/screens/super_admin/owner_views/owner_settings_view.dart';
import 'package:trideta_v2/screens/super_admin/owner_views/owner_notifications_view.dart';
import 'package:trideta_v2/screens/super_admin/owner_views/school_master_details_screen.dart';

// In-memory snapshot so switching tabs does not hit the backend again.
// Only pull-to-refresh (or returning from a sub-screen) fetches fresh data.
Map<String, dynamic>? _ownerMetricsCache;
String? _ownerMetricsCacheUser;

class OwnerMetricsView extends StatefulWidget {
  final Function(int) onNavigate;

  const OwnerMetricsView({super.key, required this.onNavigate});

  @override
  State<OwnerMetricsView> createState() => _OwnerMetricsViewState();
}

class _OwnerMetricsViewState extends State<OwnerMetricsView> {
  final _supabase = Supabase.instance.client;
  final currencyFormat = NumberFormat.currency(symbol: '₦', decimalDigits: 0);

  bool _isLoading = true;

  int _totalSchools = 0;
  int _activeCount = 0;
  int _pausedCount = 0;
  int _terminatedCount = 0;
  int _freeGrantedCount = 0;

  double _totalRevenue = 0;
  int _unreadNotifications = 0;
  List<Map<String, dynamic>> _expiringSoon = [];
  List<Map<String, dynamic>> _recentPayments = [];
  List<Map<String, dynamic>> _activityFeed = [];

  @override
  void initState() {
    super.initState();
    if (!_restoreFromCache()) _fetchDashboardData();
  }

  bool _restoreFromCache() {
    final c = _ownerMetricsCache;
    if (c == null ||
        _ownerMetricsCacheUser != _supabase.auth.currentUser?.id) {
      return false;
    }
    _totalSchools = c['totalSchools'];
    _activeCount = c['activeCount'];
    _pausedCount = c['pausedCount'];
    _terminatedCount = c['terminatedCount'];
    _freeGrantedCount = c['freeGrantedCount'];
    _totalRevenue = c['totalRevenue'];
    _unreadNotifications = c['unreadNotifications'];
    _expiringSoon = c['expiringSoon'];
    _recentPayments = c['recentPayments'];
    _activityFeed = c['activityFeed'];
    _isLoading = false;
    return true;
  }

  Future<void> _fetchDashboardData() async {
    if (mounted && !_isLoading) setState(() => _isLoading = true);

    try {
      // 1. Schools + subscription snapshot
      final schoolsData = await _supabase
          .from('schools')
          .select(
            'id, name, acronym, subscription_status, subscription_tier, '
            'is_free_granted, subscription_expiry_date, logo_url, created_at',
          )
          .order('created_at', ascending: false);

      final schools = List<Map<String, dynamic>>.from(schoolsData);

      int active = 0, paused = 0, terminated = 0, free = 0;
      List<Map<String, dynamic>> expiring = [];
      final now = DateTime.now();

      for (var s in schools) {
        final status = s['subscription_status'] ?? 'active';
        final isFree = s['is_free_granted'] == true;
        if (status == 'active') active++;
        if (status == 'paused_payment') paused++;
        if (status == 'terminated') terminated++;
        if (isFree) free++;

        if (status == 'active' &&
            !isFree &&
            s['subscription_tier'] != 'tier_1' &&
            s['subscription_expiry_date'] != null) {
          final expiry = DateTime.tryParse(s['subscription_expiry_date']);
          if (expiry != null) {
            final daysLeft = expiry.difference(now).inDays;
            if (daysLeft <= 14) {
              expiring.add({...s, '_daysLeft': daysLeft});
            }
          }
        }
      }
      expiring.sort((a, b) => a['_daysLeft'].compareTo(b['_daysLeft']));

      // 1b. Unread notifications badge count
      final unreadData = await _supabase.from('admin_notifications').select('id').eq('is_read', false);
      final unreadCount = unreadData.length;

      // 2. Payments - recent + total revenue
      final paymentsData = await _supabase
          .from('school_subscription_payments')
          .select('school_id, amount_paid, tier_paid_for, provider, created_at')
          .eq('status', 'success')
          .order('created_at', ascending: false)
          .limit(200);

      final payments = List<Map<String, dynamic>>.from(paymentsData);
      double revenue = 0;
      for (var p in payments) {
        revenue += (p['amount_paid'] as num?)?.toDouble() ?? 0;
      }

      final schoolNameMap = <String, String>{
        for (var s in schools) s['id'].toString(): s['name'] ?? 'Unknown School',
      };
      final recentPayments = payments.take(5).map((p) {
        return {
          ...p,
          'school_name': schoolNameMap[p['school_id']?.toString()] ?? 'Unknown School',
        };
      }).toList();

      // 3. Recent platform activity feed (schools/students/staff)
      final recentStudents = await _supabase
          .from('students')
          .select('id, first_name, last_name, school_id, created_at')
          .order('created_at', ascending: false)
          .limit(5);

      final recentProfiles = await _supabase
          .from('profiles')
          .select('id, full_name, role, school_id, created_at')
          .order('created_at', ascending: false)
          .limit(5);

      List<Map<String, dynamic>> combined = [];

      for (var s in schools.take(5)) {
        combined.add({
          'title': 'New School Registered',
          'subtitle': s['name'] ?? 'Unknown School',
          'date': DateTime.parse(s['created_at']).toLocal(),
          'icon': Icons.domain_add_rounded,
          'color': Colors.blue,
        });
      }
      for (var s in recentStudents) {
        String sName = schoolNameMap[s['school_id']?.toString()] ?? 'Unknown School';
        combined.add({
          'title': 'New Student Registered',
          'subtitle': '${s['first_name'] ?? ''} ${s['last_name'] ?? ''} joined $sName',
          'date': DateTime.parse(s['created_at']).toLocal(),
          'icon': Icons.person_add_alt_1_rounded,
          'color': Colors.green,
        });
      }
      for (var p in recentProfiles) {
        String sName = schoolNameMap[p['school_id']?.toString()] ?? 'Unknown School';
        String role = (p['role'] ?? 'User').toString().toUpperCase();
        combined.add({
          'title': 'New $role Added',
          'subtitle': '${p['full_name'] ?? 'Unknown'} joined $sName',
          'date': DateTime.parse(p['created_at']).toLocal(),
          'icon': Icons.badge_rounded,
          'color': Colors.purple,
        });
      }
      combined.sort((a, b) => b['date'].compareTo(a['date']));

      _ownerMetricsCacheUser = _supabase.auth.currentUser?.id;
      _ownerMetricsCache = {
        'totalSchools': schools.length,
        'activeCount': active,
        'pausedCount': paused,
        'terminatedCount': terminated,
        'freeGrantedCount': free,
        'totalRevenue': revenue,
        'unreadNotifications': unreadCount,
        'expiringSoon': expiring.take(5).toList(),
        'recentPayments': recentPayments,
        'activityFeed': combined.take(15).toList(),
      };

      if (mounted) {
        setState(() {
          _totalSchools = schools.length;
          _activeCount = active;
          _pausedCount = paused;
          _terminatedCount = terminated;
          _freeGrantedCount = free;
          _totalRevenue = revenue;
          _unreadNotifications = unreadCount;
          _expiringSoon = expiring.take(5).toList();
          _recentPayments = recentPayments;
          _activityFeed = combined.take(15).toList();
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("Dashboard Fetch Error: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ===========================================================================
  // 🖼️ UI ONLY — presentation below. Data loading, caching and the activity
  // feed above are unchanged.
  // ===========================================================================
  @override
  Widget build(BuildContext context) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color primaryColor = Theme.of(context).primaryColor;

    return Container(
      color: PUi.bg(isDark),
      child: PBackdrop(
        accent: primaryColor,
        child: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            onRefresh: _fetchDashboardData,
            color: primaryColor,
            child: _isLoading && _totalSchools == 0
                ? Center(child: TridetaLoader(color: primaryColor))
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final bool wide = constraints.maxWidth >= 860;

                      // The pieces, built once and arranged below
                      final header = _buildAdminHeader(
                        context,
                        isDark,
                        primaryColor,
                      );
                      final revenue = _buildRevenueCard(primaryColor);
                      final stats = _buildStatsGrid(isDark);
                      final freeBanner = _freeGrantedCount > 0
                          ? _buildFreeBanner(isDark)
                          : null;
                      final expiring = _expiringSoon.isNotEmpty
                          ? _buildExpiringSection(isDark)
                          : null;
                      final payments = _recentPayments.isNotEmpty
                          ? _buildPaymentsSection(isDark)
                          : null;
                      final activity = _buildActivitySection(isDark);

                      final Widget body = wide
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 5,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      revenue,
                                      const SizedBox(height: 20),
                                      stats,
                                      if (freeBanner != null) ...[
                                        const SizedBox(height: 14),
                                        freeBanner,
                                      ],
                                      if (expiring != null) ...[
                                        const SizedBox(height: 32),
                                        expiring,
                                      ],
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
                                      if (payments != null) ...[
                                        payments,
                                        const SizedBox(height: 32),
                                      ],
                                      activity,
                                    ],
                                  ),
                                ),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                revenue,
                                const SizedBox(height: 18),
                                stats,
                                if (freeBanner != null) ...[
                                  const SizedBox(height: 14),
                                  freeBanner,
                                ],
                                if (expiring != null) ...[
                                  const SizedBox(height: 30),
                                  expiring,
                                ],
                                if (payments != null) ...[
                                  const SizedBox(height: 30),
                                  payments,
                                ],
                                const SizedBox(height: 30),
                                activity,
                              ],
                            );

                      return SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(
                          wide ? 40 : 20,
                          wide ? 32 : 20,
                          wide ? 40 : 20,
                          120,
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1180),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                header,
                                SizedBox(height: wide ? 32 : 24),
                                body,
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildAdminHeader(
    BuildContext context,
    bool isDark,
    Color primaryColor,
  ) {
    Widget roundButton({required Widget child, required VoidCallback onTap}) {
      return GestureDetector(
        onTap: onTap,
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: PUi.surface(isDark),
            shape: BoxShape.circle,
            border: Border.all(color: PUi.border(isDark)),
          ),
          child: child,
        ),
      );
    }

    return Row(
      children: [
        Container(
          height: 58,
          width: 58,
          decoration: BoxDecoration(
            color: PUi.surface(isDark),
            shape: BoxShape.circle,
            border: Border.all(
              color: primaryColor.withValues(alpha: 0.35),
              width: 2,
            ),
          ),
          child: Icon(Icons.verified_user_rounded, color: primaryColor, size: 28),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Welcome back",
                style: TextStyle(
                  color: PUi.muted(isDark),
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                "Trideta Master Console",
                style: PUi.title(isDark, size: 24),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        roundButton(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const OwnerNotificationsView()),
            ).then((_) => _fetchDashboardData());
          },
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Icon(Icons.notifications_rounded, color: primaryColor),
              if (_unreadNotifications > 0)
                Positioned(
                  right: 6,
                  top: 6,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    constraints: const BoxConstraints(
                      minWidth: 18,
                      minHeight: 18,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.redAccent,
                      shape: BoxShape.circle,
                      border: Border.all(color: PUi.bg(isDark), width: 2),
                    ),
                    child: Text(
                      _unreadNotifications > 9
                          ? "9+"
                          : _unreadNotifications.toString(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                        height: 1,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        roundButton(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const OwnerSettingsView()),
            );
          },
          child: Icon(Icons.settings_rounded, color: primaryColor),
        ),
      ],
    );
  }

  Widget _buildRevenueCard(Color primaryColor) {
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [primaryColor.withValues(alpha: 0.88), primaryColor],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: primaryColor.withValues(alpha: 0.28),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: 6,
            right: 8,
            width: 150,
            child: IgnorePointer(
              child: AspectRatio(
                aspectRatio: 300 / 190,
                child: CustomPaint(
                  painter: PScenePainter(
                    scene: PScene.globe,
                    line: Colors.white.withValues(alpha: 0.38),
                    tint: Colors.white.withValues(alpha: 0.08),
                    paper: primaryColor,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.account_balance_wallet_rounded,
                      color: Colors.white70,
                      size: 16,
                    ),
                    SizedBox(width: 8),
                    Text(
                      "TOTAL REVENUE COLLECTED",
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.3,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    currencyFormat.format(_totalRevenue),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 36,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1,
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: _buildStatItem("Active", _activeCount.toString()),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildStatItem(
                        "Free/Granted",
                        _freeGrantedCount.toString(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildStatItem(
                        "Expiring Soon",
                        _expiringSoon.length.toString(),
                      ),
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

  Widget _buildStatItem(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              label,
              maxLines: 1,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsGrid(bool isDark) {
    return GridView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 14,
        mainAxisSpacing: 14,
        mainAxisExtent: 144,
      ),
      children: [
        _buildStatCard(
          "Total Schools",
          _totalSchools.toString(),
          Icons.domain_rounded,
          Colors.blueGrey,
          isDark,
        ),
        _buildStatCard(
          "Active & Paid",
          _activeCount.toString(),
          Icons.verified_rounded,
          Colors.green,
          isDark,
        ),
        _buildStatCard(
          "Paused (Owing)",
          _pausedCount.toString(),
          Icons.pause_circle_filled_rounded,
          Colors.orange,
          isDark,
        ),
        _buildStatCard(
          "Terminated",
          _terminatedCount.toString(),
          Icons.block_rounded,
          Colors.red,
          isDark,
        ),
      ],
    );
  }

  Widget _buildStatCard(
    String title,
    String count,
    IconData icon,
    Color color,
    bool isDark,
  ) {
    return PCard(
      radius: 26,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          PIconBadge(icon: icon, color: color, size: 40, iconSize: 20),
          const SizedBox(height: 12),
          Text(
            count,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: PUi.ink(isDark),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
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

  Widget _buildFreeBanner(bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: PUi.tint(Colors.teal, isDark, 0.1),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          const Icon(Icons.card_giftcard_rounded, color: Colors.teal, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              "$_freeGrantedCount school${_freeGrantedCount == 1 ? '' : 's'} on Free/Granted access",
              style: const TextStyle(
                color: Colors.teal,
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text, bool isDark, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 14),
      child: Text(
        text,
        style: PUi.sectionLabel(isDark).copyWith(color: color),
      ),
    );
  }

  Widget _buildExpiringSection(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle("EXPIRING SOON", isDark, color: Colors.orange.shade700),
        for (final s in _expiringSoon)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _buildExpiringTile(s, isDark),
          ),
      ],
    );
  }

  Widget _buildPaymentsSection(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle("RECENT PAYMENTS", isDark),
        PCard(
          radius: 26,
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (int i = 0; i < _recentPayments.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    color: PUi.border(isDark),
                    indent: 20,
                    endIndent: 20,
                  ),
                _buildPaymentTile(_recentPayments[i], isDark),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildActivitySection(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle("RECENT PLATFORM ACTIVITY", isDark),
        if (_activityFeed.isEmpty)
          PCard(
            radius: 26,
            padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
            child: Center(
              child: Text(
                "No recent activities found.",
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
                for (int i = 0; i < _activityFeed.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      color: PUi.border(isDark),
                      indent: 20,
                      endIndent: 20,
                    ),
                  _buildActivityTile(
                    isDark: isDark,
                    icon: _activityFeed[i]['icon'],
                    color: _activityFeed[i]['color'],
                    title: _activityFeed[i]['title'],
                    subtitle: _activityFeed[i]['subtitle'],
                    date: _activityFeed[i]['date'],
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildExpiringTile(Map<String, dynamic> school, bool isDark) {
    final daysLeft = school['_daysLeft'] as int;
    final label = daysLeft < 0
        ? "Expired ${-daysLeft}d ago"
        : daysLeft == 0
        ? "Expires today"
        : "$daysLeft day${daysLeft == 1 ? '' : 's'} left";

    return PCard(
      radius: 24,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      borderColor: Colors.orange.withValues(alpha: 0.3),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => SchoolMasterDetailsScreen(school: school),
          ),
        ).then((_) => _fetchDashboardData());
      },
      child: Row(
        children: [
          const PIconBadge(
            icon: Icons.timer_rounded,
            color: Colors.orange,
            size: 46,
            iconSize: 22,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  school['name'] ?? 'Unknown School',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: PUi.ink(isDark),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  (school['subscription_tier'] ?? '').toString().toUpperCase(),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: PUi.muted(isDark),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          PPill(text: label, color: Colors.orange),
        ],
      ),
    );
  }

  Widget _buildPaymentTile(Map<String, dynamic> payment, bool isDark) {
    DateTime date = DateTime.parse(payment['created_at']).toLocal();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        children: [
          const PIconBadge(
            icon: Icons.arrow_downward_rounded,
            color: Colors.green,
            size: 44,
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
                  "${payment['school_name']} • ${(payment['tier_paid_for'] ?? '').toString().toUpperCase()}",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: PUi.muted(isDark)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            DateFormat('MMM dd').format(date),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: PUi.muted(isDark),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActivityTile({
    required bool isDark,
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required DateTime date,
  }) {
    String timeAgo = _getTimeAgo(date);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PIconBadge(icon: icon, color: color, size: 44, iconSize: 20),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: PUi.ink(isDark),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 13,
                    color: PUi.muted(isDark),
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  timeAgo,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: PUi.muted(isDark).withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _getTimeAgo(DateTime date) {
    Duration diff = DateTime.now().difference(date);
    if (diff.inDays > 7) return DateFormat('MMM dd, yyyy').format(date);
    if (diff.inDays > 0) return "${diff.inDays} days ago";
    if (diff.inHours > 0) return "${diff.inHours} hours ago";
    if (diff.inMinutes > 0) return "${diff.inMinutes} minutes ago";
    return "Just now";
  }
}
