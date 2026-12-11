import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/services/notification_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// 🚨 IMPORT YOUR MAIN.DART SO WE CAN TALK TO YOUR THEME NOTIFIER!
import 'package:trideta_v2/main.dart';
// 🚨 IMPORT YOUR LOGIN SCREEN SO WE CAN NAVIGATE THERE!
import 'package:trideta_v2/screens/auth/login_screen.dart';
import 'package:trideta_v2/screens/family/family_gate_screen.dart';
import 'package:trideta_v2/screens/shared/about_trideta_screen.dart';
import 'package:trideta_v2/screens/shared/tutorials_screen.dart';
import 'package:trideta_v2/services/family_profiles.dart';
import 'package:trideta_v2/screens/parent/topper_consent.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

class ParentProfileTab extends StatefulWidget {
  final String parentName;

  const ParentProfileTab({super.key, required this.parentName});

  @override
  State<ParentProfileTab> createState() => _ParentProfileTabState();
}

class _ParentProfileTabState extends State<ParentProfileTab> {
  final _supabase = Supabase.instance.client;

  late String _selectedTheme;

  @override
  void initState() {
    super.initState();
    // Sync the starting UI with whatever your main.dart is currently set to
    if (themeNotifier.value == ThemeMode.light) {
      _selectedTheme = 'Light';
    } else if (themeNotifier.value == ThemeMode.dark) {
      _selectedTheme = 'Dark';
    } else {
      _selectedTheme = 'System';
    }
  }

  Future<void> _handleLogout(BuildContext context) async {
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
    await _supabase.auth.signOut();
    if (context.mounted) {
      // Clear the back stack so nobody can go back into the account.
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (context) => const LoginScreen()),
        (Route<dynamic> route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool d = TD.dark(context);
    final String email = _supabase.auth.currentUser?.email ?? "No email";
    const modes = ['Light', 'System', 'Dark'];

    return Scaffold(
      body: SafeArea(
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
                  child: Row(
                    children: [
                      TAvatar(name: widget.parentName.isEmpty ? 'P' : widget.parentName, size: 64, background: TD.card(d)),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(widget.parentName, maxLines: 2, overflow: TextOverflow.ellipsis, style: TD.h(d, size: 20)),
                            const SizedBox(height: 2),
                            Text(email, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: TD.ink(d))),
                            const SizedBox(height: 8),
                            const TTag("Parent", tone: TTone.success, icon: Icons.family_restroom_rounded),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const TLabel("Appearance"),
                TSegmented(
                  labels: modes,
                  index: modes.indexOf(_selectedTheme).clamp(0, 2),
                  onChanged: (i) {
                    final mode = modes[i];
                    setState(() => _selectedTheme = mode);
                    themeNotifier.value = mode == 'Light' ? ThemeMode.light : (mode == 'Dark' ? ThemeMode.dark : ThemeMode.system);
                  },
                ),
                if (FamilyProfiles.active) ...[
                  const TLabel("Profiles"),
                  TGroup(
                    children: [
                      TRow(
                        icon: Icons.switch_account_rounded,
                        title: "Switch profile",
                        subtitle: "Change PINs from the profiles screen",
                        onTap: () => switchFamilyProfile(context),
                      ),
                    ],
                  ),
                ],
                const TLabel("Privacy"),
                TGroup(
                  children: [
                    TRow(
                      icon: Icons.emoji_events_outlined,
                      title: "Quiz star posts",
                      subtitle: "Allow the school to name your child as a weekly quiz star",
                      chevron: true,
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TopperConsentScreen())),
                    ),
                  ],
                ),
                const TLabel("Help"),
                TGroup(
                  children: [
                    TRow(
                      icon: Icons.play_circle_outline_rounded,
                      title: "Tutorials",
                      subtitle: "Short videos on using Trideta",
                      chevron: true,
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TutorialsScreen(roles: ['parent']))),
                    ),
                    TRow(
                      icon: Icons.info_outline_rounded,
                      title: "About Trideta",
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AboutTridetaScreen())),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                TButton("Log out", icon: Icons.logout_rounded, secondary: true, danger: true, onPressed: () => _handleLogout(context)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
