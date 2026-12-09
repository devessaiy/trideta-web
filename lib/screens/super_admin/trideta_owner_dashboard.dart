import 'package:trideta_v2/widgets/t_widgets.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// 🚨 MODULAR VIEW IMPORTS
import 'package:trideta_v2/screens/super_admin/owner_views/owner_metrics_view.dart';
import 'package:trideta_v2/screens/super_admin/owner_views/owner_schools_view.dart';
import 'package:trideta_v2/screens/super_admin/owner_views/owner_profiles_view.dart';
import 'package:trideta_v2/screens/super_admin/owner_views/owner_social_view.dart';
import 'package:trideta_v2/widgets/trideta_ui_kit.dart';

class TridetaOwnerDashboard extends StatefulWidget {
  const TridetaOwnerDashboard({super.key});

  @override
  State<TridetaOwnerDashboard> createState() => _TridetaOwnerDashboardState();
}

class _TridetaOwnerDashboardState extends State<TridetaOwnerDashboard> {
  late PageController _pageController;
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _selectedIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _onItemTapped(int index) {
    setState(() => _selectedIndex = index);
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  // ===========================================================================
  // 🖼️ UI ONLY — presentation below. Page switching above is unchanged.
  // ===========================================================================
  @override
  Widget build(BuildContext context) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color bgColor = PUi.bg(isDark);
    Color primaryColor = Theme.of(context).primaryColor;

    // 🚨 UI FIX: Exactly 4 modules! Settings removed.
    final List<Widget> pages = [
      OwnerMetricsView(onNavigate: _onItemTapped),
      OwnerSchoolsManagementView(),
      OwnerProfilesManagementView(),
      OwnerSocialModerationView(),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 900) {
          // Full sidebar on large desktops, slim icon rail on smaller ones.
          final bool expanded = constraints.maxWidth >= 1100;
          return Scaffold(
            backgroundColor: bgColor,
            body: Row(
              children: [
                _buildDesktopSidebar(expanded, isDark, primaryColor),
                Expanded(
                  child: PageView(
                    controller: _pageController,
                    physics: const BouncingScrollPhysics(),
                    onPageChanged: (index) =>
                        setState(() => _selectedIndex = index),
                    children: pages,
                  ),
                ),
              ],
            ),
          );
        }

        return Scaffold(
          extendBody: true,
          backgroundColor: bgColor,
          body: PageView(
            controller: _pageController,
            physics: const BouncingScrollPhysics(),
            onPageChanged: (index) => setState(() => _selectedIndex = index),
            children: pages,
          ),
          bottomNavigationBar: _buildFloatingNav(isDark, primaryColor),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // 📱 FLOATING NAVIGATION (phones and tablets)
  // ---------------------------------------------------------------------------
  Widget _buildFloatingNav(bool isDark, Color primaryColor) {
    // Exactly 4 bottom tabs, in the shared floating pill nav.
    return TFloatingNav(
      items: const [
        TFloatingNavItem(icon: Icons.dashboard_outlined, activeIcon: Icons.dashboard_rounded, label: 'Home'),
        TFloatingNavItem(icon: Icons.domain_outlined, activeIcon: Icons.domain_rounded, label: 'Schools'),
        TFloatingNavItem(icon: Icons.people_outline_rounded, activeIcon: Icons.people_alt_rounded, label: 'Users'),
        TFloatingNavItem(icon: Icons.forum_outlined, activeIcon: Icons.forum_rounded, label: 'Social'),
      ],
      index: _selectedIndex,
      onTap: (i) {
        HapticFeedback.lightImpact();
        _onItemTapped(i);
      },
    );
  }

  // ---------------------------------------------------------------------------
  // 🖥️ DESKTOP SIDEBAR
  // ---------------------------------------------------------------------------
  Widget _buildDesktopSidebar(bool expanded, bool isDark, Color primaryColor) {
    final String? email = Supabase.instance.client.auth.currentUser?.email;

    return Container(
      width: expanded ? 264 : 92,
      decoration: BoxDecoration(
        color: PUi.surface(isDark),
        border: Border(right: BorderSide(color: PUi.border(isDark))),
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
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: PUi.tint(primaryColor, isDark, 0.12),
                    ),
                    child: Icon(
                      Icons.admin_panel_settings_rounded,
                      color: primaryColor,
                      size: 26,
                    ),
                  ),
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
                              color: PUi.ink(isDark),
                            ),
                          ),
                          Text(
                            "MASTER",
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 11,
                              letterSpacing: 2,
                              color: PUi.muted(isDark),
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
                        "Overview",
                        0,
                        primaryColor,
                        isDark,
                        expanded,
                      ),
                      _buildDesktopNavItem(
                        Icons.domain_rounded,
                        "Client Schools",
                        1,
                        primaryColor,
                        isDark,
                        expanded,
                      ),
                      _buildDesktopNavItem(
                        Icons.people_alt_rounded,
                        "User Directory",
                        2,
                        primaryColor,
                        isDark,
                        expanded,
                      ),
                      _buildDesktopNavItem(
                        Icons.forum_rounded,
                        "Social Space",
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
                    color: PUi.surfaceAlt(isDark),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 19,
                        backgroundColor: PUi.tint(primaryColor, isDark, 0.14),
                        child: Icon(
                          Icons.verified_user_rounded,
                          color: primaryColor,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "Master Admin",
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: PUi.ink(isDark),
                              ),
                            ),
                            if (email != null)
                              Text(
                                email,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: PUi.muted(isDark),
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
                  backgroundColor: PUi.tint(primaryColor, isDark, 0.14),
                  child: Icon(
                    Icons.verified_user_rounded,
                    color: primaryColor,
                    size: 22,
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
    final Color fg = isSelected ? Colors.white : PUi.muted(isDark);

    if (!expanded) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Tooltip(
          message: title,
          child: Material(
            color: isSelected ? primaryColor : Colors.transparent,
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
        color: isSelected ? primaryColor : Colors.transparent,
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
}
