import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// Admin bottom navigation: the design's floating white pill with a black
/// (white in dark mode) selected button. Icons only; labels are tooltips.
class AdminBottomNavBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onItemSelected;
  final Color primaryColor;
  final Color navBarColor;

  const AdminBottomNavBar({
    super.key,
    required this.selectedIndex,
    required this.onItemSelected,
    required this.primaryColor,
    required this.navBarColor,
  });

  static const items = [
    TFloatingNavItem(icon: Icons.home_outlined, activeIcon: Icons.home_rounded, label: 'Home'),
    TFloatingNavItem(icon: Icons.people_outline_rounded, activeIcon: Icons.people_alt_rounded, label: 'Students'),
    TFloatingNavItem(icon: Icons.campaign_outlined, activeIcon: Icons.campaign_rounded, label: 'Alerts'),
    TFloatingNavItem(icon: Icons.settings_outlined, activeIcon: Icons.settings_rounded, label: 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    return TFloatingNav(
      items: items,
      index: selectedIndex,
      onTap: (i) {
        HapticFeedback.lightImpact();
        onItemSelected(i);
      },
    );
  }
}
