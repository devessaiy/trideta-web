import 'dart:ui' show ImageFilter;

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
    // 🚨 UI FIX: Exactly 4 bottom tabs.
    const items = [
      [Icons.dashboard_rounded, Icons.dashboard_outlined, 'Home'],
      [Icons.domain_rounded, Icons.domain_outlined, 'Schools'],
      [Icons.people_alt_rounded, Icons.people_outline_rounded, 'Users'],
      [Icons.forum_rounded, Icons.forum_outlined, 'Social'],
    ];

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 20, left: 20, right: 20),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(40),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.10),
                      blurRadius: 25,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(40),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: PUi.surface(isDark).withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(40),
                        border: Border.all(color: PUi.border(isDark)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: List.generate(items.length, (index) {
                          final bool active = _selectedIndex == index;
                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.lightImpact();
                              _onItemTapped(index);
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 300),
                              curve: Curves.easeOutCubic,
                              padding: EdgeInsets.symmetric(
                                horizontal: active ? 20 : 16,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: active ? primaryColor : Colors.transparent,
                                borderRadius: BorderRadius.circular(30),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    (active ? items[index][0] : items[index][1])
                                        as IconData,
                                    size: 24,
                                    color: active
                                        ? Colors.white
                                        : PUi.muted(isDark),
                                  ),
                                  if (active) ...[
                                    const SizedBox(width: 8),
                                    Text(
                                      items[index][2] as String,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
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
