import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/screens/super_admin/owner_views/owner_notices_view.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/screens/super_admin/owner_views/photo_migration_dialog.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:trideta_v2/main.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';
import 'package:trideta_v2/widgets/color_picker_sheet.dart';
import 'package:trideta_v2/widgets/trideta_ui_kit.dart';
import 'package:trideta_v2/services/biometric_service.dart';
import 'package:trideta_v2/screens/auth/login_screen.dart';
import 'package:trideta_v2/utils/auth_error_handler.dart';

class OwnerSettingsView extends StatefulWidget {
  const OwnerSettingsView({super.key});

  @override
  State<OwnerSettingsView> createState() => _OwnerSettingsViewState();
}

class _OwnerSettingsViewState extends State<OwnerSettingsView>
    with AuthErrorHandler {
  final BiometricService _biometricService = BiometricService();
  bool _isBiometricEnabled = false;
  bool _canCheckBiometrics = false;
  final String _adminEmail =
      Supabase.instance.client.auth.currentUser?.email ?? "admin@trideta.com";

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

  void _showThemeSelectionPopup(SharedPreferences prefs) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color primaryColor = Theme.of(context).primaryColor;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        title: Text(
          "Choose Appearance",
          textAlign: TextAlign.center,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: PUi.ink(isDark),
          ),
        ),
        content: SizedBox(
          width: 300,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildThemeOption(
                ctx,
                prefs,
                Icons.brightness_auto,
                "System Default",
                ThemeMode.system,
                isDark,
                primaryColor,
              ),
              const SizedBox(height: 10),
              _buildThemeOption(
                ctx,
                prefs,
                Icons.light_mode,
                "Light Mode",
                ThemeMode.light,
                isDark,
                primaryColor,
              ),
              const SizedBox(height: 10),
              _buildThemeOption(
                ctx,
                prefs,
                Icons.dark_mode,
                "Dark Mode",
                ThemeMode.dark,
                isDark,
                primaryColor,
              ),
            ],
          ),
        ),),
    );
  }

  Widget _buildThemeOption(
    BuildContext ctx,
    SharedPreferences prefs,
    IconData icon,
    String title,
    ThemeMode mode,
    bool isDark,
    Color primary,
  ) {
    return Material(
      color: PUi.surfaceAlt(isDark),
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () async {
          themeNotifier.value = mode;
          await prefs.setBool('has_chosen_theme', true);
          await prefs.setString('saved_theme', mode.toString().split('.').last);
          if (ctx.mounted) Navigator.pop(ctx);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          child: Row(
            children: [
              Icon(icon, color: primary, size: 24),
              const SizedBox(width: 14),
              Text(
                title,
                style: TextStyle(
                  color: PUi.ink(isDark),
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _toggleBiometrics(bool value) async {
    if (!value) {
      await _biometricService.deleteCredentials();
      await _biometricService.setBiometricEnabled(false);
      setState(() => _isBiometricEnabled = false);
      return;
    }
    bool passedChallenge = await _biometricService.authenticate();
    if (passedChallenge && mounted) {
      _showBiometricPasswordPrompt();
    } else if (mounted) {
      showAuthErrorDialog(
        "Authentication failed. Cannot enable biometric login.",
      );
    }
  }

  void _showBiometricPasswordPrompt() {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color textColor = TD.ink(isDark);
    final passCtrl = TextEditingController();
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(
          "Verify Password",
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: Theme.of(context).primaryColor,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "Enter your password to securely encrypt it on this device for Biometric login.",
              style: TextStyle(color: textColor),
            ),
            const SizedBox(height: 15),
            TextField(
              controller: passCtrl,
              obscureText: true,
              style: TextStyle(color: textColor),
              decoration: InputDecoration(
                labelText: "Current Password",
                labelStyle: TextStyle(color: TD.muted(isDark)),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(),
            onPressed: () async {
              if (passCtrl.text.isEmpty) return;
              Navigator.pop(ctx);
              await _biometricService.saveCredentials(
                _adminEmail,
                passCtrl.text.trim(),
              );
              await _biometricService.setBiometricEnabled(true);
              setState(() => _isBiometricEnabled = true);
              if (mounted) {
                showSuccessDialog(
                  "Enabled",
                  "Biometric login successfully enabled!",
                );
              }
            },
            child: const Text(
              "Save & Enable",
              style: TextStyle(),
            ),
          ),
        ],),
    );
  }

  void _showPasswordModal() {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color textColor = TD.ink(isDark);
    final passCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          "Change Password",
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: Theme.of(context).primaryColor,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "Enter your new password below. You will be signed out of other devices.",
              style: TextStyle(color: textColor),
            ),
            const SizedBox(height: 15),
            TextField(
              controller: passCtrl,
              obscureText: true,
              style: TextStyle(color: textColor),
              decoration: InputDecoration(
                labelText: "New Password",
                labelStyle: TextStyle(color: TD.muted(isDark)),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(),
            onPressed: () async {
              if (passCtrl.text.length < 6) {
                showAuthErrorDialog("Password must be at least 6 characters.");
                return;
              }
              Navigator.pop(ctx);
              try {
                await Supabase.instance.client.auth.updateUser(
                  UserAttributes(password: passCtrl.text.trim()),
                );
                await _biometricService.deleteCredentials();
                await _biometricService.setBiometricEnabled(false);
                _loadSecurityPreferences();
                if (mounted) {
                  showSuccessDialog(
                    "Password Updated",
                    "Password updated securely.",
                  );
                }
              } catch (e) {
                if (mounted) showAuthErrorDialog(e.toString());
              }
            },
            child: const Text(
              "Update Password",
              style: TextStyle(),
            ),
          ),
        ],),
    );
  }

  void _handleLogout() async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const Center(child: TridetaLoader()),
    );
    await Supabase.instance.client.auth.signOut();
    if (mounted) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  // ===========================================================================
  // 🖼️ UI ONLY — presentation below.
  // ===========================================================================
  @override
  Widget build(BuildContext context) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color textColor = PUi.ink(isDark);
    Color primaryColor = Theme.of(context).primaryColor;

    return Scaffold(
      backgroundColor: PUi.bg(isDark),
      body: PBackdrop(
        accent: primaryColor,
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                children: [
                  // ─── TOP BAR ───
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 20, 0),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.maybePop(context),
                          style: IconButton.styleFrom(
                            backgroundColor: PUi.surface(isDark),
                            side: BorderSide(color: PUi.border(isDark)),
                            minimumSize: const Size(44, 44),
                          ),
                          icon: Icon(Icons.arrow_back_rounded, color: textColor),
                        ),
                        const SizedBox(width: 12),
                        Text("Settings", style: PUi.title(isDark, size: 22)),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 60),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(left: 4),
                            child: Text(
                              "Master Console Settings",
                              style: PUi.title(isDark, size: 28),
                            ),
                          ),
                          const SizedBox(height: 32),

                          Padding(
                            padding: const EdgeInsets.only(left: 4),
                            child: Text(
                              "TRIDETA NOTICES",
                              style: PUi.sectionLabel(isDark),
                            ),
                          ),
                          const SizedBox(height: 12),
                          _buildTile(
                            isDark,
                            textColor,
                            Icons.campaign_rounded,
                            "Update notices",
                            "Tell every Trideta user about updates and changes",
                            Colors.deepPurple,
                            () => Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const OwnerNoticesView()),
                            ),
                          ),
                          const SizedBox(height: 28),

                          Padding(
                            padding: const EdgeInsets.only(left: 4),
                            child: Text(
                              "APP CUSTOMIZATION",
                              style: PUi.sectionLabel(isDark),
                            ),
                          ),
                          const SizedBox(height: 12),

                          _buildTile(
                            isDark,
                            textColor,
                            Icons.brightness_6,
                            "App Theme",
                            "Light, Dark, or System",
                            primaryColor,
                            () async {
                              final prefs = await SharedPreferences.getInstance();
                              _showThemeSelectionPopup(prefs);
                            },
                          ),
                          _buildTile(
                            isDark,
                            textColor,
                            Icons.color_lens,
                            "Brand Color",
                            "Used on ID cards, report cards and receipts",
                            primaryColor,
                            () {
                              showModalBottomSheet(
                                context: context,
                                isScrollControlled: true,
                                backgroundColor: Colors.transparent,
                                builder: (ctx) =>
                                    ColorPickerSheet(currentColor: appColorNotifier.value),
                              );
                            },
                          ),
                          const SizedBox(height: 28),

                          Padding(
                            padding: const EdgeInsets.only(left: 4),
                            child: Text(
                              "SECURITY SETTINGS",
                              style: PUi.sectionLabel(isDark),
                            ),
                          ),
                          const SizedBox(height: 12),
                          _buildTile(
                            isDark,
                            textColor,
                            Icons.lock_reset,
                            "Change Password",
                            "Update master admin password",
                            Colors.brown,
                            _showPasswordModal,
                          ),
                          _buildTile(
                            isDark,
                            textColor,
                            Icons.cloud_upload_outlined,
                            "Copy photos to R2",
                            "Copies photos to Cloudflare R2 and checks each one. Nothing is changed or deleted.",
                            Colors.indigo,
                            () => showDialog(
                              context: context,
                              barrierDismissible: false,
                              builder: (_) => const PhotoMigrationDialog(),
                            ),
                          ),
                          if (_canCheckBiometrics)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: PCard(
                                radius: 24,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                child: SwitchListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  title: Text(
                                    "Biometric Login",
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15.5,
                                      color: textColor,
                                    ),
                                  ),
                                  subtitle: Padding(
                                    padding: const EdgeInsets.only(top: 3),
                                    child: Text(
                                      "Use fingerprint or face to login",
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: PUi.muted(isDark),
                                      ),
                                    ),
                                  ),
                                  secondary: const PIconBadge(
                                    icon: Icons.fingerprint,
                                    color: Colors.green,
                                    size: 46,
                                    iconSize: 22,
                                  ),
                                  activeThumbColor: primaryColor,
                                  value: _isBiometricEnabled,
                                  onChanged: _toggleBiometrics,
                                ),
                              ),
                            ),
                          const SizedBox(height: 28),

                          SizedBox(
                            width: double.infinity,
                            height: 56,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.redAccent.withValues(
                                  alpha: 0.1,
                                ),
                                foregroundColor: Colors.redAccent,
                                shape: StadiumBorder(
                                  side: BorderSide(
                                    color: Colors.redAccent.withValues(
                                      alpha: 0.3,
                                    ),
                                  ),
                                ),),
                              onPressed: _handleLogout,
                              icon: const Icon(Icons.logout),
                              label: const Text(
                                "TERMINATE SESSION",
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1.2,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTile(
    bool isDark,
    Color textColor,
    IconData icon,
    String title,
    String subtitle,
    Color color,
    VoidCallback onTap,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PCard(
        radius: 24,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        onTap: onTap,
        child: Row(
          children: [
            PIconBadge(icon: icon, color: color, size: 46, iconSize: 22),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15.5,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 13, color: PUi.muted(isDark)),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right_rounded, color: PUi.muted(isDark)),
          ],
        ),
      ),
    );
  }
}
