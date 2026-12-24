import 'package:trideta_v2/screens/staff_attendance/staff_checkin_card.dart';
import 'package:trideta_v2/widgets/trideta_notice_card.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/services/notification_service.dart';
import 'package:trideta_v2/utils/resilient_request.dart';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:trideta_v2/utils/photo_crop.dart';
import 'package:trideta_v2/screens/social/school_feed_screen.dart';

// 🚨 NEW: Local Authentication for Security Gates
import 'package:trideta_v2/utils/lock_gate.dart';
import 'package:trideta_v2/screens/shared/about_trideta_screen.dart';
import 'package:trideta_v2/screens/shared/tutorials_screen.dart';
import 'package:trideta_v2/services/offline_queue.dart';
import 'package:trideta_v2/screens/teacher/teacher_documents_screen.dart';
import 'package:trideta_v2/widgets/sync_status_banner.dart';

import 'package:trideta_v2/main.dart';
import 'package:trideta_v2/widgets/teacher_dashboard_carousel.dart';
import 'package:trideta_v2/screens/teacher/teacher_alerts_screen.dart';
import 'package:trideta_v2/screens/teacher/teacher_student_roster_screen.dart';
import 'package:trideta_v2/screens/admin/result_computation_screen.dart';
import 'package:trideta_v2/screens/admin/affective_domain_screen.dart';
import 'package:trideta_v2/screens/auth/login_screen.dart';

// 🚨 NEW: Import the smart password module (Ensure this path is correct!)
import 'package:trideta_v2/screens/auth/widgets/smart_change_password_dialog.dart';

class TeacherDashboardScreen extends StatefulWidget {
  final String userRole;
  const TeacherDashboardScreen({super.key, required this.userRole});

  @override
  State<TeacherDashboardScreen> createState() => _TeacherDashboardScreenState();
}

class _TeacherDashboardScreenState extends State<TeacherDashboardScreen>
    with AuthErrorHandler {
  int _selectedIndex = 0;
  bool _isLoading = true;

  // --- TEACHER & SCHOOL DATA STATE ---
  String _teacherName = "Loading...";
  String? _teacherAvatar;
  String _schoolName = "Loading School...";
  String? _schoolLogoUrl;
  String _currentSession = "Loading...";
  String _currentTerm = "";
  Map<String, dynamic>? _latestAlert;
  int _unreadAlertsCount = 0;

  // Profile Picture Upload State
  Uint8List? _newAvatarBytes;
  String _newAvatarExtension = 'jpg';
  bool _isUploadingAvatar = false;
  late String _selectedTheme;

  // Local Auth Instance

  @override
  void initState() {
    super.initState();
    OfflineQueue.instance.start();
    _fetchDashboardData();

    if (themeNotifier.value == ThemeMode.light) {
      _selectedTheme = 'Light';
    } else if (themeNotifier.value == ThemeMode.dark) {
      _selectedTheme = 'Dark';
    } else {
      _selectedTheme = 'System';
    }
  }

  // Lock-screen gate: true only if the user really unlocked their phone.
  Future<bool> _authenticateUser(String reason) =>
      requireDeviceLock(context, reason);

  Future<void> _fetchDashboardData() async {
    final client = Supabase.instance.client;
    final cacheKey = 'dash:teacher:${client.auth.currentUser?.id}';

    // Show the last saved copy at once, then refresh from the server below.
    bool shownFromCache = false;
    final cached = await LocalCache.get(cacheKey);
    if (cached is Map && mounted) {
      setState(() {
        _teacherName = (cached['teacherName'] ?? "Teacher").toString();
        _teacherAvatar = cached['teacherAvatar']?.toString();
        _schoolName = (cached['schoolName'] ?? "My School").toString();
        _schoolLogoUrl = cached['schoolLogoUrl']?.toString();
        _currentSession = (cached['currentSession'] ?? "Not Set").toString();
        _currentTerm = (cached['currentTerm'] ?? "").toString();
        _unreadAlertsCount = (cached['unread'] as num?)?.toInt() ?? 0;
        final la = cached['latestAlert'];
        _latestAlert = la is Map ? Map<String, dynamic>.from(la) : null;
        _isLoading = false;
      });
      shownFromCache = true;
    } else {
      setState(() => _isLoading = true);
    }

    try {
      final user = client.auth.currentUser;
      if (user == null) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }

      final profile = await retryRead(
        () async => await client
            .from('profiles')
            .select('full_name, school_id, passport_url')
            .eq('id', user.id)
            .single(),
      );

      final schoolId = profile['school_id'];

      if (mounted) {
        setState(() {
          _teacherName = profile['full_name'] ?? "Teacher";
          _teacherAvatar = profile['passport_url'];
        });
      }

      final allowedAlertTypes = ['school_website', 'general', 'teacher_alert'];

      // Load the school, the latest alert and the unread count at the same
      // time instead of one after another.
      final schoolFuture = retryRead(
        () async => await client
            .from('schools')
            .select('name, logo_url, current_session, current_term')
            .eq('id', schoolId)
            .single(),
      );

      bool latestLoaded = false;
      Map<String, dynamic>? latestAlert;
      final latestFuture = () async {
        try {
          latestAlert = await retryRead(
            () async => await client
                .from('alerts')
                .select()
                .eq('school_id', schoolId)
                .filter('type', 'in', allowedAlertTypes)
                .order('created_at', ascending: false)
                .limit(1)
                .maybeSingle(),
          );
          latestLoaded = true;
        } catch (_) {}
      }();

      int? unread;
      final unreadFuture = () async {
        try {
          final allAlertsForBadge = await retryRead(
            () async => await client
                .from('alerts')
                .select('id')
                .eq('school_id', schoolId)
                .filter('type', 'in', allowedAlertTypes),
          );

          if (allAlertsForBadge.isNotEmpty) {
            final alertIds = (allAlertsForBadge as List)
                .map((a) => a['id'].toString())
                .toList();
            final readsData = await retryRead(
              () async => await client
                  .from('alert_reads')
                  .select('alert_id')
                  .eq('user_id', user.id)
                  .filter('alert_id', 'in', alertIds),
            );

            final readIds = (readsData as List)
                .map((r) => r['alert_id'].toString())
                .toSet();
            final count = allAlertsForBadge.length - readIds.length;
            unread = count > 0 ? count : 0;
          } else {
            unread = 0;
          }
        } catch (_) {}
      }();

      final school = await schoolFuture;
      await latestFuture;
      await unreadFuture;

      if (mounted) {
        setState(() {
          if (latestLoaded) _latestAlert = latestAlert;
          final unreadNow = unread;
          if (unreadNow != null) _unreadAlertsCount = unreadNow;

          _schoolName = school['name'] ?? "My School";
          // The logo address changes whenever a new logo is uploaded, so it
          // can be cached safely (no need to re-download on every refresh).
          _schoolLogoUrl = school['logo_url'];

          _currentSession = school['current_session'] ?? "Not Set";
          _currentTerm = school['current_term'] ?? "";
          _isLoading = false;
        });

        // Keep a saved copy for the next start (works with no internet).
        await LocalCache.put(cacheKey, {
          'teacherName': _teacherName,
          'teacherAvatar': _teacherAvatar,
          'schoolName': _schoolName,
          'schoolLogoUrl': _schoolLogoUrl,
          'currentSession': _currentSession,
          'currentTerm': _currentTerm,
          'unread': _unreadAlertsCount,
          'latestAlert': _latestAlert,
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        if (!shownFromCache) {
          showAuthErrorDialog(
            "We couldn't load your dashboard completely. Please check your internet connection and pull down to refresh.",
          );
        }
      }
    }
  }

  void _onItemTapped(int index) {
    setState(() => _selectedIndex = index);
    if (index == 0) _fetchDashboardData();
  }

  /// Picks a new profile picture, then opens the cropper (the same one the
  /// staff and student passport photos use), so the teacher can frame it.
  Future<void> _pickAvatar() async {
    isInteractingWithSystem = true;
    try {
      final image = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 1600, maxHeight: 1600);
      if (image == null || !mounted) return;
      final bytes = await image.readAsBytes();
      if (!mounted) return;
      final cropped = await cropPhoto(context, bytes);
      if (cropped == null || !mounted) return;
      setState(() {
        _newAvatarBytes = cropped;
        _newAvatarExtension = 'jpg';
      });
    } catch (e) {
      debugPrint("Profile picture pick error: $e");
    } finally {
      isInteractingWithSystem = false;
    }
  }

  Future<void> _uploadAvatar() async {
    if (_newAvatarBytes == null) return;
    setState(() => _isUploadingAvatar = true);
    try {
      final user = Supabase.instance.client.auth.currentUser;
      final fileName =
          'staff_${user!.id}_${DateTime.now().millisecondsSinceEpoch}.$_newAvatarExtension';

      final me = await Supabase.instance.client
          .from('profiles')
          .select('school_id')
          .eq('id', user.id)
          .single();
      final newUrl = await PhotoStore.upload(
        bytes: _newAvatarBytes!,
        kind: PhotoStore.kindStaff,
        schoolId: me['school_id'].toString(),
        legacyPath: fileName,
      );

      await Supabase.instance.client
          .from('profiles')
          .update({'passport_url': newUrl})
          .eq('id', user.id);

      setState(() {
        _teacherAvatar = newUrl;
        _newAvatarBytes = null;
        _isUploadingAvatar = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Profile picture updated!"),),
        );
      }
    } catch (e) {
      setState(() => _isUploadingAvatar = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Upload failed: $e"),
            backgroundColor: TD.danger(false),
          ),
        );
      }
    }
  }

  // ===========================================================================
  // 🖼️ UI ONLY — presentation below. Data loading, caching, avatar upload,
  // lock-screen gates and sign-out logic are unchanged.
  // ===========================================================================
  @override
  Widget build(BuildContext context) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color bgColor = TD.bg(isDark);
    Color navBarColor = TD.card(isDark);
    Color primaryColor = Theme.of(context).primaryColor;

    final List<Widget> pages = [
      _buildHomeContent(isDark, primaryColor),
      const TeacherAlertsScreen(),
      _buildProfileTab(isDark, primaryColor),
    ];

    if (_isLoading) {
      return const TLoading(title: "Loading");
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
                Expanded(child: pages[_selectedIndex]),
              ],
            ),
          );
        }

        return Scaffold(
          backgroundColor: bgColor,
          body: IndexedStack(index: _selectedIndex, children: pages),
          bottomNavigationBar: TFloatingNav(
            items: [
              TFloatingNavItem(icon: Icons.dashboard_outlined, activeIcon: Icons.dashboard_rounded, label: 'Home'),
              TFloatingNavItem(icon: Icons.notifications_none_rounded, activeIcon: Icons.notifications_active_rounded, label: 'Alerts', badge: _unreadAlertsCount),
              TFloatingNavItem(icon: Icons.person_outline, activeIcon: Icons.person, label: 'Profile'),
            ],
            index: _selectedIndex,
            onTap: _onItemTapped,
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
    final String initial = _teacherName.isNotEmpty
        ? _teacherName[0].toUpperCase()
        : 'T';

    Widget avatar(double radius) => CircleAvatar(
      radius: radius,
      backgroundColor: TD.mint(isDark),
      backgroundImage: _teacherAvatar != null
          ? PhotoStore.image(_teacherAvatar!)
          : null,
      child: _teacherAvatar == null
          ? Text(
              initial,
              style: TextStyle(
                color: TD.ink(isDark),
                fontWeight: FontWeight.w800,
              ),
            )
          : null,
    );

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
                        Icons.notifications_active_rounded,
                        "Alerts",
                        1,
                        primaryColor,
                        isDark,
                        expanded,
                        badgeCount: _unreadAlertsCount,
                      ),
                      _buildDesktopNavItem(
                        Icons.person,
                        "Profile",
                        2,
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
                      avatar(19),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _teacherName,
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
                avatar(21),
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
    bool expanded, {
    int badgeCount = 0,
  }) {
    final bool isSelected = _selectedIndex == index;
    final Color fg = isSelected ? TD.onInk(isDark) : TD.muted(isDark);

    final Widget iconWidget = Badge(
      isLabelVisible: badgeCount > 0,
      label: Text(badgeCount.toString()),
      backgroundColor: TD.danger(isDark),
      child: Icon(icon, color: fg, size: expanded ? 22 : 24),
    );

    void select() => setState(() => _selectedIndex = index);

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
              child: SizedBox(width: 54, height: 54, child: Center(child: iconWidget)),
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
                iconWidget,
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
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: _fetchDashboardData,
        color: TD.ink(isDark),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final bool wide = constraints.maxWidth >= 820;
            final header = _buildTeacherHeader(isDark, primaryColor);
            final session = _buildSessionCard(primaryColor);
            final carousel = TeacherDashboardCarousel(latestAlert: _latestAlert, primaryColor: primaryColor, isDark: isDark);
            final modules = _buildModules(isDark, primaryColor);

            final Widget body = wide
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      header,
                      const SizedBox(height: 24),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 5,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [const TridetaNoticeBanner(), session, const SizedBox(height: 16), carousel]),
                          ),
                          const SizedBox(width: 24),
                          Expanded(flex: 6, child: modules),
                        ],
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [header, const SizedBox(height: 18), const TridetaNoticeBanner(), session, const SizedBox(height: 14), carousel, const SizedBox(height: 8), modules],
                  );

            return SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(wide ? 40 : 20, wide ? 28 : 12, wide ? 40 : 20, 120),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const SyncStatusBanner(), body]),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _openGuarded(String reason, Widget page) async {
    final bool authorized = await _authenticateUser(reason);
    if (authorized && mounted) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    }
  }

  Widget _buildModules(bool isDark, Color primaryColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Shows only when staff attendance is active for the school.
        StaffCheckinCard(isDark: isDark),
        // Shows only when Social Space is on for the school.
        const StaffSchoolFeedCard(),
        const TLabel("Classroom"),
        TCard(
          color: TD.yellow(isDark),
          icon: Icons.people_alt_rounded,
          title: "My students and attendance",
          subtitle: "Class list and daily attendance",
          onTap: () => _openGuarded('Authenticate to view student roster and attendance.', const TeacherStudentRosterScreen()),
        ),
        const TLabel("Results and lessons"),
        TCard(
          color: TD.blue(isDark),
          icon: Icons.edit_document,
          title: "Enter scores",
          subtitle: "CA and exam marks",
          onTap: () => _openGuarded('Authenticate to modify student examination scores.', const ResultComputationScreen()),
        ),
        TCard(
          color: TD.purple(isDark),
          icon: Icons.psychology_alt_rounded,
          title: "Behaviour and remarks",
          subtitle: "Rate behaviour and add class teacher comments",
          onTap: () => _openGuarded('Authenticate to enter affective domains and remarks.', const AffectiveDomainScreen()),
        ),
        TCard(
          color: TD.mint(isDark),
          icon: Icons.menu_book_rounded,
          title: "Lesson notes",
          subtitle: "Syllabus downloads and your lesson notes",
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TeacherDocumentsScreen())),
        ),
      ],
    );
  }

  Widget _buildTeacherHeader(bool isDark, Color primaryColor) {
    return Row(
      children: [
        TAvatar(imageUrl: _schoolLogoUrl, name: _schoolName, size: 52),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_schoolName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TD.u(isDark, size: 13)),
              Text("Hello, ${_teacherName.split(' ').first}", maxLines: 1, overflow: TextOverflow.ellipsis, style: TD.h(isDark, size: 26)),
            ],
          ),
        ),
        TRoundButton(
          icon: Icons.notifications_none_rounded,
          tooltip: "Announcements",
          onTap: () => _onItemTapped(1),
        ),
      ],
    );
  }

  Widget _buildSessionCard(Color primaryColor) {
    final d = TD.dark(context);
    return THero(
      color: TD.mint(d),
      label: "This term",
      value: _currentSession,
      caption: _currentTerm,
      trailing: const TChip(icon: Icons.calendar_month_rounded, size: 48),
    );
  }

  // ===========================================================================
  // PROFILE TAB
  // ===========================================================================
  Widget _buildProfileTab(bool isDark, Color primaryColor) {
    final String email = Supabase.instance.client.auth.currentUser?.email ?? "No email";
    final d = isDark;

    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 120),
            children: [
              Text("Profile", style: TD.h(d, size: 30)),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(color: TD.mint(d), borderRadius: BorderRadius.circular(32)),
                child: Column(
                  children: [
                    Stack(
                      children: [
                        TAvatar(
                          image: _newAvatarBytes != null ? MemoryImage(_newAvatarBytes!) : null,
                          imageUrl: _teacherAvatar,
                          name: _teacherName.isEmpty ? 'T' : _teacherName,
                          size: 96,
                          background: TD.card(d),
                        ),
                        Positioned(
                          bottom: 0,
                          right: 0,
                          child: TRoundButton(
                            icon: Icons.camera_alt_rounded,
                            size: 36,
                            tooltip: "Change picture",
                            background: TD.ink(d),
                            color: TD.onInk(d),
                            onTap: _pickAvatar,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(_teacherName, textAlign: TextAlign.center, style: TD.h(d, size: 22)),
                    const SizedBox(height: 4),
                    Text(email, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: TD.ink(d))),
                    if (_newAvatarBytes != null) ...[
                      const SizedBox(height: 14),
                      TButton(
                        _isUploadingAvatar ? "Saving…" : "Save picture",
                        icon: Icons.check_rounded,
                        expand: false,
                        loading: _isUploadingAvatar,
                        onPressed: _isUploadingAvatar ? null : _uploadAvatar,
                      ),
                    ],
                  ],
                ),
              ),
              const TLabel("Appearance"),
              TSegmented(
                labels: const ['Light', 'System', 'Dark'],
                index: ['Light', 'System', 'Dark'].indexOf(_selectedTheme).clamp(0, 2),
                onChanged: (i) {
                  final mode = ['Light', 'System', 'Dark'][i];
                  setState(() => _selectedTheme = mode);
                  themeNotifier.value = mode == 'Light' ? ThemeMode.light : (mode == 'Dark' ? ThemeMode.dark : ThemeMode.system);
                },
              ),
              const TLabel("Account"),
              TGroup(
                children: [
                  TRow(
                    icon: Icons.lock_outline_rounded,
                    title: "Change password",
                    onTap: () async {
                      final bool authorized = await _authenticateUser('Authenticate to change your password.');
                      if (authorized && context.mounted) {
                        showDialog(context: context, builder: (_) => const SmartChangePasswordDialog());
                      }
                    },
                  ),
                  TRow(
                    icon: Icons.play_circle_outline_rounded,
                    title: "Tutorials",
                    subtitle: "Short videos on using Trideta",
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TutorialsScreen(roles: ['teacher']))),
                  ),
                  TRow(
                    icon: Icons.info_outline_rounded,
                    title: "About Trideta",
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AboutTridetaScreen())),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              TButton(
                "Log out",
                icon: Icons.logout_rounded,
                secondary: true,
                danger: true,
                onPressed: () async {
                  final bool confirm = await showTConfirm(
                    context,
                    icon: Icons.logout_rounded,
                    title: "Log out?",
                    message: "You will need your password to sign in again.",
                    confirmLabel: "Log out",
                    danger: true,
                  );
                  if (!confirm) return;
                  await NotificationService.removeThisDeviceToken();
                  await Supabase.instance.client.auth.signOut();
                  if (context.mounted) {
                    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
                      MaterialPageRoute(builder: (context) => const LoginScreen()),
                      (route) => false,
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
