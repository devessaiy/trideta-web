import 'package:trideta_v2/screens/staff_attendance/staff_attendance_admin_screen.dart';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/services/notification_service.dart';
import 'package:trideta_v2/screens/shared/about_trideta_screen.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trideta_v2/screens/admin/school_data_export_screen.dart';
import 'package:trideta_v2/widgets/color_picker_sheet.dart';
import 'package:trideta_v2/screens/social/school_feed_screen.dart';
import 'package:trideta_v2/screens/admin/alumni_admin_screen.dart';
import 'package:trideta_v2/screens/admin/family_reset_admin_screen.dart';

import 'package:trideta_v2/screens/auth/login_screen.dart';
import 'package:trideta_v2/screens/admin/school_profile_screen.dart';
import 'package:trideta_v2/screens/admin/public_profile_screen.dart';
import 'package:trideta_v2/screens/admin/school_configuration_screen.dart';
import 'package:trideta_v2/screens/admin/end_of_year_processing_screen.dart';
import 'package:trideta_v2/screens/admin/end_of_term_proceedings_screen.dart';
import 'package:trideta_v2/services/biometric_service.dart';
import 'package:trideta_v2/main.dart';

class ProfileMenuScreen extends StatefulWidget {
  const ProfileMenuScreen({super.key});

  @override
  State<ProfileMenuScreen> createState() => _ProfileMenuScreenState();
}

class _ProfileMenuScreenState extends State<ProfileMenuScreen>
    with AuthErrorHandler {
  final Set<String> _downloadedTables = {};
  final int _totalRequiredTables = 14;

  // 🚨 NEW: Dynamic Subscription Tracker
  String _subscriptionStatus = "Checking...";
  bool _isLoadingStatus = true;

  @override
  void initState() {
    super.initState();
    _loadSavedColor();
    _fetchSubscriptionStatus(); // 🚨 Fetch from DB on load
  }

  // 🚨 NEW: Fetch dynamic subscription status
  Future<void> _fetchSubscriptionStatus() async {
    try {
      final supabase = Supabase.instance.client;
      final user = supabase.auth.currentUser;
      if (user == null) return;

      final profile = await supabase
          .from('profiles')
          .select('school_id')
          .eq('id', user.id)
          .single();

      final school = await supabase
          .from('schools')
          .select('subscription_status')
          .eq('id', profile['school_id'])
          .single();

      if (mounted) {
        setState(() {
          _subscriptionStatus =
              school['subscription_status'] ?? 'Unknown Status';
          _isLoadingStatus = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _subscriptionStatus = "Error fetching status";
          _isLoadingStatus = false;
        });
      }
    }
  }

  // --- LOAD SAVED BRAND COLOR ---
  Future<void> _loadSavedColor() async {
    final prefs = await SharedPreferences.getInstance();
    int? colorValue = prefs.getInt('app_primary_color');
    if (colorValue != null) {
      appColorNotifier.value = Color(colorValue);
    }
  }

  void _showThemeSelectionPopup(SharedPreferences prefs) {
    showTSheet(
      context,
      builder: (ctx) {
        final d = TD.dark(ctx);
        Widget option(IconData icon, String title, ThemeMode mode) {
          final sel = themeNotifier.value == mode;
          return TRow(
            leading: TChip(icon: icon, size: 44, background: sel ? TD.mint(d) : TD.chip(d)),
            title: title,
            trailing: Icon(
              sel ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
              color: sel ? TD.ink(d) : TD.muted(d),
            ),
            onTap: () async {
              themeNotifier.value = mode;
              final prefs = await SharedPreferences.getInstance();
              await prefs.setBool('has_chosen_theme', true);
              await prefs.setString('saved_theme', mode.toString().split('.').last);
              if (ctx.mounted) Navigator.pop(ctx);
            },
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text("Appearance", style: TD.h(d, size: 20)),
            const SizedBox(height: 14),
            TGroup(
              color: TD.bg(d),
              children: [
                option(Icons.brightness_auto_rounded, "Match my phone", ThemeMode.system),
                option(Icons.light_mode_rounded, "Light", ThemeMode.light),
                option(Icons.dark_mode_rounded, "Dark", ThemeMode.dark),
              ],
            ),
          ],
        );
      },
    );
  }

  void _showContactSupportOptions(BuildContext context, bool isDark, Color primaryColor) {
    showTSheet(
      context,
      builder: (ctx) {
        final d = TD.dark(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text("Contact support", style: TD.h(d, size: 20)),
            const SizedBox(height: 6),
            Text("Choose how to reach our team.", style: TD.u(d, size: 13.5)),
            const SizedBox(height: 14),
            TGroup(
              color: TD.bg(d),
              children: [
                TRow(
                  leading: TChip(icon: Icons.email_rounded, size: 44, background: TD.blue(d)),
                  title: "Email us",
                  subtitle: "trideta.app@gmail.com",
                  chevron: true,
                  onTap: () {
                    launchUrl(Uri(
                      scheme: 'mailto',
                      path: 'trideta.app@gmail.com',
                      query: 'subject=TriDeta Admin Support Request',
                    ));
                    Navigator.pop(ctx);
                  },
                ),
                TRow(
                  leading: TChip(icon: Icons.chat_rounded, size: 44, background: TD.mint(d)),
                  title: "WhatsApp us",
                  subtitle: "07040686186",
                  chevron: true,
                  onTap: () {
                    launchUrl(Uri.parse("https://wa.me/2347040686186"));
                    Navigator.pop(ctx);
                  },
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  // ignore: unused_element
  Future<void> _handleDeleteSchool(BuildContext context) async {

    if (_downloadedTables.length < _totalRequiredTables) {
      showAuthErrorDialog(
        "Action Prohibited.\n\nYou must first use the 'Export All Data (CSV)' module in Data & Security to backup all $_totalRequiredTables tables before the system will allow account deletion.",
      );
      return;
    }

    bool confirm =
        await showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: const Column(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.redAccent,
                  size: 60,
                ),
                SizedBox(height: 15),
                Text(
                  "DELETE ENTIRE SCHOOL?",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.redAccent,
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                  ),
                ),
              ],
            ),
            content: const Text(
              "This action is PERMANENT and CANNOT be undone.\n\nBecause you have exported your data, we will now proceed to permanently erase all student records, transactions, and school configurations.",
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            actionsAlignment: MainAxisAlignment.spaceEvenly,
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text(
                  "CANCEL",
                  style: TextStyle(
                    color: Colors.grey,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.redAccent,),
                onPressed: () => Navigator.pop(context, true),
                child: const Text(
                  "I UNDERSTAND, DELETE",
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],),
        ) ??
        false;

    if (!confirm) return;

    if (context.mounted) {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) =>
            const Center(child: TridetaLoader(color: Colors.redAccent)),
      );
    }

    try {
      final supabase = Supabase.instance.client;
      final userId = supabase.auth.currentUser!.id;

      final userData = await supabase
          .from('profiles')
          .select('school_id')
          .eq('id', userId)
          .single();

      final schoolId = userData['school_id'];

      if (schoolId == null) {
        throw "Could not identify your school ID.";
      }

      final List<String> safeDeletionOrder = [
        'alert_reads',
        'alerts',
        'affective_traits',
        'exam_scores',
        'term_results',
        'attendance',
        'transactions',
        'staff_assignments',
        'class_subjects',
        'fee_structures',
        'students',
        'classes',
        'profiles',
      ];
      for (String tName in safeDeletionOrder) {
        try {
          await supabase.from(tName).delete().eq('school_id', schoolId);
        } catch (_) {}
      }

      await supabase.from('schools').delete().eq('id', schoolId);
      await supabase.auth.signOut();

      if (context.mounted) {
        Navigator.pop(context);
        showSuccessDialog(
          "School Deleted",
          "Your school and all associated data have been permanently removed from TriDeta.",
        );

        Future.delayed(const Duration(seconds: 2), () {
          if (context.mounted) {
            Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(builder: (_) => const LoginScreen()),
              (route) => false,
            );
          }
        });
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.pop(context);
        showAuthErrorDialog(
          "Failed to delete school. Please contact support. Error: $e",
        );
      }
    }
  }

  TTone _subscriptionTone(String status) {
    status = status.toLowerCase();
    if (status.contains('active') || status.contains('trial')) return TTone.success;
    if (status.contains('terminated') || status.contains('suspended') || status.contains('paused')) {
      return TTone.danger;
    }
    return TTone.warning;
  }

  Future<void> _openExport() async {
    final supabase = Supabase.instance.client;
    final user = supabase.auth.currentUser;
    if (user == null) return;
    final profile = await supabase.from('profiles').select('school_id').eq('id', user.id).single();
    if (!mounted) return;
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SchoolDataExportScreen(
          schoolId: profile['school_id'],
          alreadyDownloaded: _downloadedTables,
        ),
      ),
    );
    if (result != null && result is Set<String>) {
      setState(() => _downloadedTables.addAll(result));
    }
  }

  Future<void> _logout() async {
    final confirmLogout = await showTConfirm(
      context,
      icon: Icons.logout_rounded,
      title: "Log out?",
      message: "You will need your email and password to sign in again.",
      confirmLabel: "Log out",
      danger: true,
    );
    if (!confirmLogout || !mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const Center(child: CircularProgressIndicator(color: Colors.white)),
    );

    await NotificationService.removeThisDeviceToken();
    await Supabase.instance.client.auth.signOut();

    if (mounted) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  void _go(Widget screen) => Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final bool isDark = TD.dark(context);
    final user = Supabase.instance.client.auth.currentUser;
    final String email = user?.email ?? '';

    return TPage(
      title: "Profile",
      showBack: false,
      children: [
        TMaxWidth(
          maxWidth: 680,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(color: TD.mint(isDark), borderRadius: BorderRadius.circular(32)),
                child: Row(
                  children: [
                    const TChip(icon: Icons.admin_panel_settings_rounded, size: 64, round: true),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text("School admin", style: TD.h(isDark, size: 20)),
                          const SizedBox(height: 2),
                          Text(email, maxLines: 1, overflow: TextOverflow.ellipsis, style: TD.u(isDark, size: 13.5)),
                          const SizedBox(height: 8),
                          if (_isLoadingStatus)
                            SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: TD.ink(isDark)))
                          else
                            TTag(
                              _subscriptionStatus.isEmpty ? 'Unknown' : _subscriptionStatus[0].toUpperCase() + _subscriptionStatus.substring(1),
                              tone: _subscriptionTone(_subscriptionStatus),
                              icon: Icons.workspace_premium_rounded,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const TLabel("Appearance"),
              TGroup(
                children: [
                  TRow(
                    icon: Icons.brightness_6_rounded,
                    title: "App theme",
                    subtitle: "Light, dark or match my phone",
                    chevron: true,
                    onTap: () async {
                      final prefs = await SharedPreferences.getInstance();
                      _showThemeSelectionPopup(prefs);
                    },
                  ),
                  TRow(
                    icon: Icons.color_lens_rounded,
                    title: "School brand colour",
                    subtitle: "Used on ID cards, report cards and receipts",
                    chevron: true,
                    onTap: () => showModalBottomSheet(
                      context: context,
                      backgroundColor: Colors.transparent,
                      isScrollControlled: true,
                      builder: (ctx) => ColorPickerSheet(currentColor: appColorNotifier.value),
                    ),
                  ),
                ],
              ),
              const TLabel("School"),
              TGroup(
                children: [
                  TRow(icon: Icons.domain_rounded, title: "School profile", subtitle: "Name, logo, address and session", chevron: true, onTap: () => _go(const SchoolProfileScreen())),
                  TRow(icon: Icons.public_rounded, title: "Public page and news", subtitle: "Let guests find your school", chevron: true, onTap: () => _go(const PublicProfileScreen())),
                  TRow(icon: Icons.tune_rounded, title: "School setup", subtitle: "Terms, classes and subjects", chevron: true, onTap: () => _go(const SchoolConfigurationScreen())),
                  TRow(icon: Icons.how_to_reg_rounded, title: "Staff attendance", subtitle: "Daily check-in and check-out (Premium)", chevron: true, onTap: () => _go(const StaffAttendanceAdminScreen())),
                ],
              ),
              const StaffSchoolFeedCard(),
              const AdminAlumniRow(),
              const AdminProfileResetRow(),
              const TLabel("Term and year"),
              TGroup(
                children: [
                  TRow(icon: Icons.update_rounded, title: "End of term", subtitle: "Close the term and freeze its records", chevron: true, onTap: () => _go(const EndOfTermProceedingsScreen())),
                  TRow(icon: Icons.event_repeat_rounded, title: "End of year", subtitle: "Promote students and graduate the final class", chevron: true, onTap: () => _go(const EndOfYearProcessingScreen())),
                ],
              ),
              const TLabel("Data and security"),
              TGroup(
                children: [
                  TRow(icon: Icons.download_rounded, title: "Export all data (CSV)", subtitle: "Download school records", chevron: true, onTap: _openExport),
                  TRow(icon: Icons.security_rounded, title: "Security", subtitle: "Password and fingerprint", chevron: true, onTap: () => _go(const SecuritySettingsScreen())),
                ],
              ),
              const TLabel("Help"),
              TGroup(
                children: [
                  TRow(
                    icon: Icons.play_circle_outline_rounded,
                    title: "Tutorials",
                    subtitle: "Learn how to use Trideta",
                    chevron: true,
                    onTap: () async {
                      final Uri url = Uri.parse('https://www.youtube.com/@SkynexOfficial');
                      if (!await launchUrl(url)) debugPrint('Could not launch $url');
                    },
                  ),
                  TRow(icon: Icons.support_agent_rounded, title: "Contact support", subtitle: "Email or WhatsApp", chevron: true, onTap: () => _showContactSupportOptions(context, isDark, TD.ink(isDark))),
                  TRow(icon: Icons.description_outlined, title: "Terms of service", chevron: true, onTap: () => launchUrl(Uri.parse('https://skynex.com.ng/trideta-terms'))),
                  TRow(icon: Icons.privacy_tip_outlined, title: "Privacy policy", chevron: true, onTap: () => launchUrl(Uri.parse('https://skynex.com.ng/trideta-privacy-policy'))),
                  TRow(icon: Icons.info_outline_rounded, title: "About Trideta", subtitle: "Version and features", chevron: true, onTap: () => _go(const AboutTridetaScreen())),
                ],
              ),
              const SizedBox(height: 20),
              TButton("Log out", icon: Icons.logout_rounded, danger: true, secondary: true, onPressed: _logout),
              const SizedBox(height: 100),
            ],
          ),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// ORIGINAL SECURITY SETTINGS SCREEN RESTORED
// -----------------------------------------------------------------------------
class SecuritySettingsScreen extends StatefulWidget {
  const SecuritySettingsScreen({super.key});

  @override
  State<SecuritySettingsScreen> createState() => _SecuritySettingsScreenState();
}

class _SecuritySettingsScreenState extends State<SecuritySettingsScreen>
    with AuthErrorHandler {
  final BiometricService _biometricService = BiometricService();
  bool _isBiometricEnabled = false;
  bool _canCheckBiometrics = false;

  @override
  void initState() {
    super.initState();
    _loadSecurityPreferences();
  }

  Future<void> _loadSecurityPreferences() async {
    bool canCheck = await _biometricService.isBiometricAvailable();
    bool isEnabled = await _biometricService.isBiometricEnabled();
    if (mounted) {
      setState(() {
        _canCheckBiometrics = canCheck;
        _isBiometricEnabled = isEnabled;
      });
    }
  }

  Future<void> _toggleBiometrics(bool value) async {
    if (!value) {
      await _biometricService.deleteCredentials();
      await _biometricService.setBiometricEnabled(false);
      setState(() => _isBiometricEnabled = false);
      return;
    }

    final supabase = Supabase.instance.client;
    final user = supabase.auth.currentUser;

    if (user != null) {
      bool passedChallenge = await _biometricService.authenticate();
      if (passedChallenge) {
        if (mounted) _showBiometricPasswordPrompt(user.email!);
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                "Authentication failed. Cannot enable biometric login.",
              ),
            ),
          );
        }
      }
    }
  }

  Widget _passwordDialog({
    required BuildContext ctx,
    required IconData icon,
    required String title,
    required String message,
    required String label,
    required String confirmLabel,
    required TextEditingController ctrl,
    required VoidCallback onConfirm,
  }) {
    return TDialog(
      icon: icon,
      title: title,
      message: message,
      content: TextField(controller: ctrl, obscureText: true, decoration: InputDecoration(labelText: label)),
      actions: [
        Expanded(child: TButton("Cancel", secondary: true, height: 52, onPressed: () => Navigator.pop(ctx))),
        const SizedBox(width: 10),
        Expanded(child: TButton(confirmLabel, height: 52, onPressed: onConfirm)),
      ],
    );
  }

  void _showBiometricPasswordPrompt(String email) {
    final passCtrl = TextEditingController();
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _passwordDialog(
        ctx: ctx,
        icon: Icons.fingerprint_rounded,
        title: "Confirm your password",
        message: "Enter your password once so fingerprint sign-in can use it on this phone. It is stored encrypted.",
        label: "Current password",
        confirmLabel: "Turn on",
        ctrl: passCtrl,
        onConfirm: () async {
          if (passCtrl.text.isEmpty) return;
          Navigator.pop(ctx);
          await _biometricService.saveCredentials(email, passCtrl.text.trim());
          await _biometricService.setBiometricEnabled(true);
          setState(() => _isBiometricEnabled = true);
          if (mounted) showTSnack(context, "Fingerprint sign-in is on.");
        },
      ),
    );
  }

  void _showPasswordModal(Color currentPrimary) {
    final passCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => _passwordDialog(
        ctx: ctx,
        icon: Icons.lock_reset_rounded,
        title: "Change password",
        message: "You will be signed out of your other devices.",
        label: "New password (6+ characters)",
        confirmLabel: "Update",
        ctrl: passCtrl,
        onConfirm: () async {
          if (passCtrl.text.trim().length < 6) {
            showAuthErrorDialog("Password must be at least 6 characters long.");
            return;
          }
          Navigator.pop(ctx);
          try {
            await Supabase.instance.client.auth.updateUser(UserAttributes(password: passCtrl.text.trim()));
            await _biometricService.deleteCredentials();
            await _biometricService.setBiometricEnabled(false);
            _loadSecurityPreferences();
            if (mounted) {
              showSuccessDialog(
                "Password Updated",
                "Password updated securely. If you use Biometrics, please re-enable them.",
              );
            }
          } catch (e) {
            if (mounted) showAuthErrorDialog(e.toString());
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = TD.dark(context);
    return TPage(
      title: "Security",
      children: [
        TMaxWidth(
          maxWidth: 680,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const TLabel("Sign-in"),
              TGroup(
                children: [
                  TRow(
                    icon: Icons.lock_reset_rounded,
                    title: "Change password",
                    subtitle: "Update your account password",
                    chevron: true,
                    onTap: () => _showPasswordModal(TD.ink(isDark)),
                  ),
                ],
              ),
              if (_canCheckBiometrics) ...[
                const TLabel("This phone"),
                TGroup(
                  children: [
                    TRow(
                      icon: Icons.fingerprint_rounded,
                      title: "Fingerprint sign-in",
                      subtitle: "Use your fingerprint or face to sign in",
                      trailing: Switch(value: _isBiometricEnabled, onChanged: _toggleBiometrics),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
