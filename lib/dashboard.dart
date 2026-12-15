import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/utils/lock_gate.dart';
import 'package:trideta_v2/services/offline_queue.dart';
import 'package:trideta_v2/screens/admin/curriculum_docs_screen.dart';
import 'package:trideta_v2/screens/admin/lesson_note_review_screen.dart';
import 'package:trideta_v2/widgets/sync_status_banner.dart';
import 'package:trideta_v2/utils/resilient_request.dart';

// MODULAR UI IMPORTS
import 'package:trideta_v2/widgets/admin_bottom_nav_bar.dart';
import 'package:trideta_v2/screens/admin/admin_dashboard_carousel.dart';
import 'package:trideta_v2/screens/admin/admin_promo_carousel.dart';

// SCREEN IMPORTS
import 'package:trideta_v2/screens/admin/profile_menu_screen.dart';
import 'package:trideta_v2/screens/admin/school_profile_screen.dart';
import 'package:trideta_v2/screens/admin/alerts_screen.dart';
import 'package:trideta_v2/screens/admin/student_management_screen.dart';
import 'package:trideta_v2/screens/admin/finance_centre_screen.dart';
import 'package:trideta_v2/screens/admin/staff_directory_screen.dart';

// RESULT ENGINE IMPORTS
import 'package:trideta_v2/screens/admin/result_computation_screen.dart';
import 'package:trideta_v2/screens/admin/affective_domain_screen.dart';
import 'package:trideta_v2/screens/admin/master_broadsheet_screen.dart';
import 'package:trideta_v2/screens/admin/report_card_screen.dart';

class DashboardScreen extends StatefulWidget {
  final String userRole;
  const DashboardScreen({super.key, required this.userRole});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _supabase = Supabase.instance.client;

  late PageController _pageController;

  int _selectedIndex = 0;
  // ignore: unused_field
  bool _isLoading = true;

  // --- SCHOOL DATA STATE ---
  String _schoolName = "Loading School...";
  String? _schoolLogoUrl;
  String _currentSession = "Loading...";

  // --- ADMIN DATA STATE ---
  // ignore: unused_field
  String _adminName = "Loading...";
  Map<String, dynamic>? _latestAlert;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _selectedIndex);
    OfflineQueue.instance.start();
    _fetchSchoolData();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  // Lock-screen gate: true only if the user really unlocked their phone.
  Future<bool> _authenticateAdmin(String reason) =>
      requireDeviceLock(context, reason);

  Future<void> _fetchSchoolData() async {
    final cacheKey = 'dash:admin:${_supabase.auth.currentUser?.id}';

    // Show the last saved copy at once, then refresh from the server below.
    final cached = await LocalCache.get(cacheKey);
    if (cached is Map && mounted) {
      setState(() {
        _adminName = (cached['adminName'] ?? "Admin").toString();
        _schoolName = (cached['schoolName'] ?? "My School").toString();
        _schoolLogoUrl = cached['schoolLogoUrl']?.toString();
        _currentSession = (cached['currentSession'] ?? "Not Set").toString();
        final la = cached['latestAlert'];
        _latestAlert = la is Map ? Map<String, dynamic>.from(la) : null;
        _isLoading = false;
      });
    } else {
      setState(() => _isLoading = true);
    }

    try {
      final user = _supabase.auth.currentUser;
      if (user == null) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }

      final profile = await retryRead(
        () async => await _supabase
            .from('profiles')
            .select('full_name, school_id')
            .eq('id', user.id)
            .single(),
      );

      final schoolId = profile['school_id'];

      if (mounted) {
        setState(() {
          _adminName = profile['full_name'] ?? "Admin";
        });
      }

      // Load the school and the latest alert at the same time.
      final schoolFuture = retryRead(
        () async => await _supabase
            .from('schools')
            .select('name, logo_url, current_session')
            .eq('id', schoolId)
            .single(),
      );

      bool alertLoaded = false;
      Map<String, dynamic>? alertRes;
      final alertFuture = () async {
        try {
          alertRes = await retryRead(
            () async => await _supabase
                .from('alerts')
                .select()
                .eq('school_id', schoolId)
                .order('created_at', ascending: false)
                .limit(1)
                .maybeSingle(),
          );
          alertLoaded = true;
        } catch (_) {}
      }();

      final school = await schoolFuture;
      await alertFuture;
      if (mounted && alertLoaded) _latestAlert = alertRes;

      if (mounted) {
        setState(() {
          _schoolName = school['name'] ?? "My School";
          // The logo address changes whenever a new logo is uploaded, so it
          // can be cached safely (no need to re-download on every refresh).
          _schoolLogoUrl = school['logo_url'];
          _currentSession = school['current_session'] ?? "Not Set";
          _isLoading = false;
        });

        // Keep a saved copy for the next start (works with no internet).
        await LocalCache.put(cacheKey, {
          'adminName': _adminName,
          'schoolName': _schoolName,
          'schoolLogoUrl': _schoolLogoUrl,
          'currentSession': _currentSession,
          'latestAlert': _latestAlert,
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _onItemTapped(int index) {
    setState(() => _selectedIndex = index);
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
    if (index == 0) _fetchSchoolData();
  }

  void _onPageChanged(int index) {
    setState(() => _selectedIndex = index);
    if (index == 0) _fetchSchoolData();
  }

  // ===========================================================================
  // 🖼️ UI ONLY — presentation below. School data loading/caching, page
  // switching and the lock-screen gates above are unchanged.
  // ===========================================================================
  @override
  Widget build(BuildContext context) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color bgColor = TD.bg(isDark);
    Color navBarColor = TD.card(isDark);
    Color primaryColor = Theme.of(context).primaryColor;

    final List<Widget> pages = [
      _buildHomeContent(isDark, primaryColor),
      const StudentManagementScreen(),
      const AlertsScreen(),
      const ProfileMenuScreen(),
    ];

    // 🚨 UI FIX: Removed the massive full-screen _isLoading blocker right here!
    // The screen will now instantly render with "Loading..." text and smoothly snap the data into place.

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
                Expanded(
                  child: PageView(
                    controller: _pageController,
                    physics: const BouncingScrollPhysics(),
                    onPageChanged: _onPageChanged,
                    children: pages,
                  ),
                ),
              ],
            ),
          );
        }

        return Scaffold(
          backgroundColor: bgColor,
          extendBody: true,
          body: PageView(
            controller: _pageController,
            physics: const BouncingScrollPhysics(),
            onPageChanged: _onPageChanged,
            children: pages,
          ),
          bottomNavigationBar: AdminBottomNavBar(
            selectedIndex: _selectedIndex,
            onItemSelected: _onItemTapped,
            primaryColor: primaryColor,
            navBarColor: navBarColor,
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
    final Widget logo = Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: TD.mint(isDark),
        image: _schoolLogoUrl != null
            ? DecorationImage(
                image: PhotoStore.image(_schoolLogoUrl!),
                fit: BoxFit.cover,
              )
            : null,
      ),
      child: _schoolLogoUrl == null
          ? Icon(Icons.school_rounded, color: primaryColor, size: 25)
          : null,
    );

    final String initial = _adminName.isNotEmpty && _adminName != "Loading..."
        ? _adminName[0].toUpperCase()
        : 'A';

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
              Row(
                mainAxisAlignment: expanded
                    ? MainAxisAlignment.start
                    : MainAxisAlignment.center,
                children: [
                  logo,
                  if (expanded) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "TRIDETA",
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 18,
                              letterSpacing: 2,
                              color: TD.ink(isDark),
                            ),
                          ),
                          Text(
                            "ADMIN",
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 11,
                              letterSpacing: 2,
                              color: TD.muted(isDark),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 36),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      _buildDesktopNavItem(
                        Icons.dashboard_rounded,
                        "Dashboard",
                        0,
                        primaryColor,
                        isDark,
                        expanded,
                      ),
                      _buildDesktopNavItem(
                        Icons.people_alt_rounded,
                        "Students",
                        1,
                        primaryColor,
                        isDark,
                        expanded,
                      ),
                      _buildDesktopNavItem(
                        Icons.campaign_rounded,
                        "Action Center",
                        2,
                        primaryColor,
                        isDark,
                        expanded,
                      ),
                      _buildDesktopNavItem(
                        Icons.settings_rounded,
                        "Settings",
                        3,
                        primaryColor,
                        isDark,
                        expanded,
                      ),
                    ],
                  ),
                ),
              ),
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
                              _adminName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: TD.ink(isDark),
                              ),
                            ),
                            Text(
                              _schoolName,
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
    final bool isSelected = _selectedIndex == index;
    final Color fg = isSelected ? TD.onInk(isDark) : TD.muted(isDark);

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
              onTap: () => _onItemTapped(index),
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
          onTap: () => _onItemTapped(index),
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

  // ===========================================================================
  // HOME TAB
  // ===========================================================================
  Widget _buildHomeContent(bool isDark, Color primaryColor) {
    return Container(
      color: TD.bg(isDark),
      child: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _fetchSchoolData,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final bool wide = constraints.maxWidth >= 820;
              _tileIndex = 0;

              final header = _buildAdminHeader(isDark, primaryColor);
              final session = _buildSessionCard(primaryColor);
              final carousel = AdminDashboardCarousel(
                latestAlert: _latestAlert,
                primaryColor: primaryColor,
                isDark: isDark,
              );
              // School admins only (this screen is the admin dashboard).
              const promo = AdminPromoCarousel();
              final modules = _buildModules(isDark, primaryColor);

              final Widget body = wide
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        header,
                        const SizedBox(height: 24),
                        if (_schoolLogoUrl == null)
                          _buildLogoWarning(isDark, primaryColor),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 5,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [session, const SizedBox(height: 16), promo, const SizedBox(height: 16), carousel],
                              ),
                            ),
                            const SizedBox(width: 24),
                            Expanded(flex: 6, child: modules),
                          ],
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        header,
                        const SizedBox(height: 22),
                        if (_schoolLogoUrl == null)
                          _buildLogoWarning(isDark, primaryColor),
                        session,
                        const SizedBox(height: 12),
                        promo,
                        const SizedBox(height: 10),
                        carousel,
                        modules,
                      ],
                    );

              return SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.symmetric(
                  horizontal: wide ? 40 : 20,
                  vertical: wide ? 32 : 14,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1100),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [const SyncStatusBanner(), body],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// Pastel order for the module cards, so the list alternates like the design.
  int _tileIndex = 0;

  Widget _buildModules(bool isDark, Color primaryColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TLabel("ADMINISTRATIVE & FINANCE"),

        _buildModuleTile(
          isDark: isDark,
          icon: Icons.account_balance_wallet_rounded,
          color: Colors.green.shade600,
          title: "Finance Centre",
          subtitle: "Manage School Finance here!",
          onTap: () async {
            bool auth = await _authenticateAdmin(
              'Authenticate to access the Finance Centre.',
            );
            if (auth && mounted) {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const FinanceCentreScreen()),
              );
            }
          },
        ),
        _buildModuleTile(
          isDark: isDark,
          icon: Icons.badge_rounded,
          color: Colors.orange.shade600,
          title: "Staff Directory",
          subtitle: "Manage teachers & other staff",
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const StaffDirectoryScreen()),
          ),
        ),
        TLabel("ACADEMIC & RESULTS"),

        _buildModuleTile(
          isDark: isDark,
          icon: Icons.edit_document,
          color: primaryColor,
          title: "Enter Subject Scores",
          subtitle: "Input CA and Exam scores here",
          onTap: () async {
            bool auth = await _authenticateAdmin(
              'Authenticate to modify student examination scores.',
            );
            if (auth && mounted) {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const ResultComputationScreen(),
                ),
              );
            }
          },
        ),
        _buildModuleTile(
          isDark: isDark,
          icon: Icons.psychology_alt_rounded,
          color: Colors.purple.shade500,
          title: "Performance overview",
          subtitle: "Add behavior & Form Master comments",
          onTap: () async {
            bool auth = await _authenticateAdmin(
              'Authenticate to enter affective domains and remarks.',
            );
            if (auth && mounted) {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AffectiveDomainScreen()),
              );
            }
          },
        ),
        _buildModuleTile(
          isDark: isDark,
          icon: Icons.table_chart_rounded,
          color: Colors.teal.shade500,
          title: "Master Broadsheet",
          subtitle: "Compute and publish term results",
          onTap: () async {
            bool auth = await _authenticateAdmin(
              'Authenticate to compute and publish results.',
            );
            if (auth && mounted) {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const MasterBroadsheetScreen(),
                ),
              );
            }
          },
        ),
        _buildModuleTile(
          isDark: isDark,
          icon: Icons.folder_copy_rounded,
          color: Colors.indigo.shade500,
          title: "Curriculum Documents",
          subtitle: "Send syllabus & scheme of work to teachers",
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const CurriculumDocsScreen()),
          ),
        ),
        _buildModuleTile(
          isDark: isDark,
          icon: Icons.fact_check_rounded,
          color: Colors.green.shade600,
          title: "Lesson Note Approvals",
          subtitle: "Review lesson notes sent by teachers",
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const LessonNoteReviewScreen()),
          ),
        ),
        _buildModuleTile(
          isDark: isDark,
          icon: Icons.print_rounded,
          color: Colors.redAccent,
          title: "Report Cards",
          subtitle: "Generate & Print Report Cards.",
          onTap: () async {
            bool auth = await _authenticateAdmin(
              'Authenticate to view and print Report Cards.',
            );
            if (auth && mounted) {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ReportCardScreen()),
              );
            }
          },
        ),
        const SizedBox(height: 110),
      ],
    );
  }

  Widget _buildAdminHeader(bool isDark, Color primaryColor) {
    return Row(
      children: [
        TChip(
          size: 48,
          round: true,
          background: TD.mint(isDark),
          letter: _schoolName,
          child: _schoolLogoUrl != null
              ? Image(image: PhotoStore.image(_schoolLogoUrl!), fit: BoxFit.cover, width: 48, height: 48)
              : null,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("System Administrator", style: TD.u(isDark)),
              Text(
                _schoolName,
                style: TD.h(isDark, size: 20),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSessionCard(Color primaryColor) {
    final isDark = TD.dark(context);
    return TCard(
      color: TD.mint(isDark),
      radius: 32,
      padding: const EdgeInsets.all(20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("CURRENT SESSION", style: TD.label(isDark).copyWith(color: TD.ink(isDark))),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(_currentSession, style: TD.h(isDark, size: 34)),
                ),
              ],
            ),
          ),
          const TPill("Operational", leading: TDot(TD.accent)),
        ],
      ),
    );
  }

  Widget _buildModuleTile({
    required bool isDark,
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final bg = TD.pastel(_tileIndex++, isDark);
    return TCard(
      color: bg,
      icon: icon,
      title: title,
      subtitle: subtitle,
      onTap: onTap,
      trailing: const TPill("Open"),
    );
  }

  Widget _buildLogoWarning(bool isDark, Color primaryColor) {
    return TCard(
      color: TD.yellow(isDark),
      icon: Icons.add_photo_alternate_outlined,
      title: "Add school logo",
      subtitle: "Your logo appears on ID cards, report cards and receipts.",
      margin: const EdgeInsets.only(bottom: 10),
      trailing: TPill(
        "Add",
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const SchoolProfileScreen()),
        ).then((_) => _fetchSchoolData()),
      ),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const SchoolProfileScreen()),
      ).then((_) => _fetchSchoolData()),
    );
  }
}
