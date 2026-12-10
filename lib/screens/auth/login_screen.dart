import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/theme/t.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

// --- AUTH & SERVICES ---
import 'package:trideta_v2/services/auth_service.dart';
import 'package:trideta_v2/services/biometric_service.dart';
import 'package:trideta_v2/services/session_guard.dart';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/services/app_activity_logger.dart'; // 🚨 INJECTED LOGGER

// --- SCREENS ---
import 'package:trideta_v2/dashboard.dart';
import 'package:trideta_v2/screens/parent/parent_dashboard_screen.dart';
import 'package:trideta_v2/screens/teacher/teacher_dashboard_screen.dart';
import 'package:trideta_v2/screens/admin/finance_dashboard_screen.dart';
import 'package:trideta_v2/screens/super_admin/trideta_owner_dashboard.dart';
import 'package:trideta_v2/screens/shared/setup_wizard.dart';
import 'package:trideta_v2/main.dart';

// 🚨 IMPORTED REGISTRATION & RECOVERY SCREENS
import 'package:trideta_v2/screens/auth/school_registration_screen.dart';
import 'package:trideta_v2/screens/auth/password_recovery_screen.dart';
import 'package:trideta_v2/screens/auth/pending_verification_screen.dart';
import 'package:trideta_v2/screens/guest/guest_home_screen.dart';
import 'package:trideta_v2/screens/guest/web_gate.dart';
import 'package:trideta_v2/screens/staff_attendance/checkin_screen_kiosk.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with AuthErrorHandler {
  bool _isLoading = false;
  bool _canCheckBiometrics = false;
  int _currentStep = 0; // 0 = Email Step, 1 = Password Step
  bool _obscurePassword = true;

  // 🚨 SESSION RESUME: true while we silently check an existing persisted
  // session and route straight to the right dashboard, skipping the form.
  bool _isResumingSession = false;

  // true only while a Google sign-in is being routed (controls the wording
  // of the "no account found" message).
  bool _signedInViaGoogle = false;

  final _authService = AuthService();
  final _biometricService = BiometricService();
  final _supabase = Supabase.instance.client;

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _checkBiometrics();

    final existingSession = _supabase.auth.currentSession;

    if (existingSession != null) {
      // A session already exists - skip the form and silently resume,
      // reusing the exact same routing/suspension/termination checks
      // that a fresh login already goes through.
      _isResumingSession = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        // Fast path: open the right dashboard straight from what was saved
        // on this phone, then re-check the account in the background.
        final opened = await _tryFastResume();
        if (!opened) await _checkAndNavigate();
        // Still here means navigation didn't happen (suspended, terminated,
        // or an error) - fall back to the normal login form instead of
        // leaving the user stuck on a spinner.
        if (mounted) setState(() => _isResumingSession = false);
      });
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _checkAndShowThemePopup();
      });
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  // ============================================================================
  // 🎨 UI STATE & THEME LOGIC
  // ============================================================================
  void _proceedToPassword() {
    if (_emailController.text.trim().isEmpty) {
      showAuthErrorDialog("Please enter your Email or Phone Number.");
      return;
    }
    setState(() => _currentStep = 1);
  }

  // ============================================================================
  // ⚡ FAST RESUME: no waiting on the internet when a session already exists
  // ============================================================================
  Future<bool> _tryFastResume() async {
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return false;
      final snap = await SessionSnapshot.load(user.id);
      if (snap == null || !mounted) return false;

      final role = (snap['role'] ?? '').toString();
      // Website (when switched to guest-only): only Trideta's owner signs in here.
      if (WebGate.guestOnly && snap['isOwner'] != true && role != 'owner') {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const UseTheAppScreen()),
        );
        return true;
      }
      if (role == 'admin' && snap['isConfigured'] != true) {
        return false; // unfinished school setup: use the normal checks
      }

      if (role == 'parent') {
        appColorNotifier.value = const Color(0xFF007ACC);
      } else if (snap['isOwner'] != true) {
        String? c = snap['brandColor']?.toString();
        if (c != null && c.isNotEmpty) {
          try {
            c = c.replaceAll('#', '');
            if (c.length == 6) c = 'FF$c';
            appColorNotifier.value = Color(int.parse(c, radix: 16));
          } catch (_) {}
        }
      }

      final Widget? target;
      if (snap['isOwner'] == true || role == 'owner') {
        target = const TridetaOwnerDashboard();
      } else if (role == 'admin') {
        if (snap['isAlsoParent'] == true) {
          _showRoleSelectionDialog(true);
          SessionGuard.revalidate();
          return true;
        }
        target = const DashboardScreen(userRole: "Admin");
      } else if (role == 'parent') {
        target = const ParentDashboardScreen();
      } else if (role == 'teacher') {
        target = TeacherDashboardScreen(userRole: role);
      } else if (role == 'bursar' || role == 'finance') {
        target = FinanceDashboardScreen(userRole: role);
      } else {
        target = null;
      }
      if (target == null) return false;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => target!),
      );
      SessionGuard.revalidate(); // checks suspension / termination quietly
      return true;
    } catch (e) {
      debugPrint('Fast resume skipped: $e');
      return false;
    }
  }

  Future<void> _checkAndShowThemePopup() async {
    final prefs = await SharedPreferences.getInstance();
    bool hasChosenTheme = prefs.getBool('has_chosen_theme') ?? false;

    if (!hasChosenTheme && mounted) {
      _showThemeSelectionPopup(prefs);
    }
  }

  void _showThemeSelectionPopup(SharedPreferences prefs) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color primaryColor = Theme.of(context).primaryColor;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(
          "Choose Appearance",
          textAlign: TextAlign.center,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: TD.ink(isDark),
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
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
            const Divider(),
            _buildThemeOption(
              ctx,
              prefs,
              Icons.light_mode,
              "Light Mode",
              ThemeMode.light,
              isDark,
              primaryColor,
            ),
            const Divider(),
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
    return ListTile(
      leading: Icon(icon, color: primary, size: 28),
      title: Text(
        title,
        style: TextStyle(
          color: TD.ink(isDark),
          fontWeight: FontWeight.w600,
        ),
      ),
      onTap: () {
        themeNotifier.value = mode;
        prefs.setBool('has_chosen_theme', true);
        Navigator.pop(ctx);
      },
    );
  }

  // ============================================================================
  // 🔐 AUTHENTICATION LOGIC
  // ============================================================================
  Future<void> _checkBiometrics() async {
    bool canCheck = await _biometricService.isBiometricAvailable();
    setState(() => _canCheckBiometrics = canCheck);
  }

  // 🚨 GOOGLE SIGN-IN (login only). It can never create an account here:
  // _checkAndNavigate() signs the user straight back out when no Trideta
  // profile exists for the Google email.
  Future<void> _loginWithGoogle() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    _signedInViaGoogle = true;

    final error = await _authService.signInWithGoogle();
    if (!mounted) return;

    if (error == AuthService.googleCancelled) {
      _signedInViaGoogle = false;
      setState(() => _isLoading = false);
      return;
    }
    if (error != null) {
      _signedInViaGoogle = false;
      setState(() => _isLoading = false);
      showAuthErrorDialog(error);
      return;
    }
    await _checkAndNavigate();
  }

  Future<void> _handleLogin() async {
    final rawInput = _emailController.text.trim();
    final password = _passwordController.text.trim();

    if (rawInput.isEmpty || password.isEmpty) {
      showAuthErrorDialog(
        "Please enter both your Login ID and password to log in.",
      );
      return;
    }

    setState(() => _isLoading = true);

    String loginId = rawInput;
    final isPhoneLogin = !rawInput.contains('@');

    if (isPhoneLogin) {
      String formattedPhone = rawInput.replaceAll(' ', '');
      if (formattedPhone.startsWith('0')) {
        formattedPhone = '+234${formattedPhone.substring(1)}';
      } else if (!formattedPhone.startsWith('+')) {
        formattedPhone = '+234$formattedPhone';
      }
      loginId = '$formattedPhone@trideta.com';
    }

    try {
      String? error = await _authService.login(loginId, password);

      if (error == null) {
        final storedCreds = await _biometricService.getCredentials();
        final isBiometricEnabledForThisUser =
            (storedCreds != null && storedCreds['email'] == loginId);

        if (_canCheckBiometrics && !isBiometricEnabledForThisUser) {
          if (mounted) {
            bool? wantsBiometrics = await _showBiometricPromptDialog(rawInput);
            if (wantsBiometrics == true) {
              bool passedChallenge = await _biometricService.authenticate();
              if (passedChallenge) {
                await _biometricService.saveCredentials(loginId, password);
                await _biometricService.setBiometricEnabled(true);
              } else {
                if (mounted) {
                  showAuthErrorDialog(
                    "Biometric scan failed. Auto-login was not enabled.",
                  );
                }
              }
            } else {
              await _biometricService.deleteCredentials();
            }
          }
        } else if (isBiometricEnabledForThisUser) {
          await _biometricService.saveCredentials(loginId, password);
          await _biometricService.setBiometricEnabled(true);
        }
        await _checkAndNavigate();
      } else {
        setState(() => _isLoading = false);
        showAuthErrorDialog(error);
      }
    } catch (e) {
      setState(() => _isLoading = false);
      showAuthErrorDialog(e.toString());
    }
  }

  Future<bool?> _showBiometricPromptDialog(String email) async {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color primaryColor = Theme.of(context).primaryColor;

    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Column(
          children: [
            Icon(Icons.fingerprint, color: primaryColor, size: 50),
            const SizedBox(height: 10),
            Text(
              "Enable Quick Login?",
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 18,
                color: TD.ink(isDark),
              ),
            ),
          ],
        ),
        content: Text(
          "Would you like to securely log in to $email on this device next time?",
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            color: TD.ink(isDark),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(
              "Not Now",
              style: TextStyle(color: Colors.grey, fontWeight: FontWeight.bold),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              "Enable",
              style: TextStyle(
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],),
    );
  }

  Future<void> _handleBiometricLogin() async {
    final creds = await _biometricService.getCredentials();

    if (creds == null) {
      showAuthErrorDialog(
        "No biometrics configured on this device yet. Please login manually first.",
      );
      return;
    }

    bool authenticated = await _biometricService.authenticate();
    if (authenticated) {
      setState(() => _isLoading = true);
      try {
        String? error = await _authService.login(
          creds['email']!,
          creds['password']!,
        );
        if (error == null) {
          await _checkAndNavigate();
        } else {
          setState(() => _isLoading = false);
          if (error.toLowerCase().contains("invalid login credentials")) {
            await _biometricService.deleteCredentials();
            showAuthErrorDialog(
              "Your password was changed recently. Please login manually to re-authorize your fingerprint.",
            );
          } else {
            showAuthErrorDialog("Auto-login failed: $error");
          }
        }
      } catch (e) {
        setState(() => _isLoading = false);
        showAuthErrorDialog(e.toString());
      }
    }
  }

  // ============================================================================
  // 🧭 ROUTING LOGIC
  // ============================================================================
  Future<void> _checkAndNavigate() async {
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) throw "Session error. Please try logging again.";

      final superAdminCheck = await _supabase
          .from('super_admins')
          .select()
          .eq('id', user.id)
          .maybeSingle();
      if (superAdminCheck != null) {
        await SessionSnapshot.save(user.id, role: 'owner', isOwner: true);
        if (!mounted) return;
        setState(() => _isLoading = false);
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const TridetaOwnerDashboard()),
        );
        return;
      }

      // Website (when switched to guest-only): everyone but Trideta's owner
      // is asked to use the app. Nothing is created or changed for them here.
      if (WebGate.guestOnly) {
        if (!mounted) return;
        setState(() => _isLoading = false);
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const UseTheAppScreen()),
        );
        return;
      }

      Map<String, dynamic>? profile = await _supabase
          .from('profiles')
          .select(
            'role, school_id, is_suspended, schools(brand_color, subscription_status)',
          )
          .eq('id', user.id)
          .maybeSingle();

      if (profile == null) {
        bool profileCreated = false;
        final childrenRes = await _supabase
            .from('students')
            .select('school_id, parent_name')
            .eq('parent_email', user.email!)
            .limit(1);

        if (childrenRes.isNotEmpty) {
          await _supabase.from('profiles').insert({
            'id': user.id,
            'role': 'parent',
            'email': user.email,
            'full_name': childrenRes.first['parent_name'] ?? 'Parent',
            'school_id': childrenRes.first['school_id'],
          });
          profileCreated = true;
        } else {
          final teacherRes = await _supabase
              .from('teachers')
              .select('school_id, name')
              .eq('email', user.email!)
              .limit(1);
          if (teacherRes.isNotEmpty) {
            await _supabase.from('profiles').insert({
              'id': user.id,
              'role': 'teacher',
              'email': user.email,
              'full_name': teacherRes.first['name'] ?? 'Teacher',
              'school_id': teacherRes.first['school_id'],
            });
            profileCreated = true;
          }
        }
        if (profileCreated) {
          profile = await _supabase
              .from('profiles')
              .select(
                'role, school_id, is_suspended, schools(brand_color, subscription_status)',
              )
              .eq('id', user.id)
              .maybeSingle();
        }
      }

      if (!mounted) return;
      setState(() => _isLoading = false);

      if (profile == null) {
        // Web: coming back from "Register with Google" -> continue on the
        // registration screen instead of signing the user out.
        if (kIsWeb && Uri.base.queryParameters['intent'] == 'register') {
          if (mounted) {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(
                builder: (_) => WebGate.guestOnly
                    ? const UseTheAppScreen(forRegistration: true)
                    : const SchoolRegistrationScreen(),
              ),
            );
          }
          return;
        }
        final googleEmail = user.email ?? '';
        await _authService.signOutSession();
        if (_signedInViaGoogle) {
          _signedInViaGoogle = false;
          showAuthErrorDialog(
            "No Trideta account was found for this Google email${googleEmail.isEmpty ? '' : ' ($googleEmail)'}.\n\n"
            "• Parents and teachers: ask your school to register this exact email address, or sign in with the Login ID / phone number and password your school gave you.\n\n"
            "• School owners: tap \"Register your school\" to create a new school.",
          );
        } else {
          showAuthErrorDialog(
            "Your TriDeta profile hasn't been created yet. Please contact your School Administrator.",
          );
        }
        return;
      }

      if (profile['is_suspended'] == true) {
        await _authService.signOutSession();
        final tryAnother = _signedInViaGoogle
            ? "\n\nYou can go back and sign in with a different Google account."
            : "";
        _signedInViaGoogle = false;
        if (mounted) {
          showAuthErrorDialog(
            "Access Denied. Your account has been suspended for violating community guidelines. Please contact support.$tryAnother",
          );
        }
        return;
      }

      if (profile['schools'] != null) {
        final subStatus = profile['schools']['subscription_status'];
        if (subStatus == 'terminated') {
          await _authService.signOutSession();
          final tryAnother = _signedInViaGoogle
              ? "\n\nYou can go back and sign in with a different Google account."
              : "";
          _signedInViaGoogle = false;
          if (mounted) {
            showAuthErrorDialog(
              "Access Denied. Your school's Trideta subscription has been terminated. Please contact your school administrator.$tryAnother",
            );
          }
          return;
        }
      }

      final String role = (profile['role'] ?? 'parent')
          .toString()
          .toLowerCase();

      // A new school waits for Trideta to verify it before it can be used.
      // (The database blocks its writes too; this only shows the right screen.)
      if (role != 'parent' && profile['school_id'] != null) {
        final status = await PendingVerificationScreen.statusOf(
          profile['school_id'].toString(),
        );
        if (status != 'approved') {
          if (!mounted) return;
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => PendingVerificationScreen(
                schoolId: profile!['school_id'].toString(),
                isSchoolAdmin: role == 'admin' || role == 'principal',
              ),
            ),
          );
          return;
        }
      }

      // 🚨 INJECTED LOGGER LOGIC
      if (profile['school_id'] != null) {
        AppActivityLogger.log(
          schoolId: profile['school_id'].toString(),
          module: 'auth',
          action: 'login',
        );
      }

      if (role == 'parent') {
        appColorNotifier.value = const Color(0xFF007ACC);
      } else if (profile['schools'] != null) {
        String? dbColorStr = profile['schools']['brand_color'];
        if (dbColorStr != null && dbColorStr.isNotEmpty) {
          try {
            dbColorStr = dbColorStr.replaceAll('#', '');
            if (dbColorStr.length == 6) dbColorStr = 'FF$dbColorStr';
            final Color fetchedColor = Color(int.parse(dbColorStr, radix: 16));
            appColorNotifier.value = fetchedColor;
            final prefs = await SharedPreferences.getInstance();
            await prefs.setInt('app_primary_color', fetchedColor.toARGB32());
          } catch (e) {
            debugPrint("Failed to parse DB color: $e");
          }
        }
      }

      final String? brandStr = profile['schools']?['brand_color']?.toString();
      final String? subStr = profile['schools']?['subscription_status']
          ?.toString();
      if (role != 'admin') {
        await SessionSnapshot.save(
          user.id,
          role: role,
          brandColor: brandStr,
          subStatus: subStr,
        );
      }

      if (role == 'admin') {
        bool isConfigured = await _authService.isSchoolConfigured();
        final childrenRes = await _supabase
            .from('students')
            .select('id')
            .eq('parent_email', user.email!)
            .limit(1);
        bool isAlsoParent = childrenRes.isNotEmpty;
        await SessionSnapshot.save(
          user.id,
          role: role,
          isConfigured: isConfigured,
          isAlsoParent: isAlsoParent,
          brandColor: brandStr,
          subStatus: subStr,
        );

        if (isAlsoParent) {
          if (mounted) _showRoleSelectionDialog(isConfigured);
        } else {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => isConfigured
                  ? const DashboardScreen(userRole: "Admin")
                  : const SetupWizardScreen(),
            ),
          );
        }
      } else if (role == 'parent') {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const ParentDashboardScreen()),
        );
      } else if (role == 'teacher') {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => TeacherDashboardScreen(userRole: role),
          ),
        );
      } else if (role == 'bursar' || role == 'finance') {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => FinanceDashboardScreen(userRole: role),
          ),
        );
      } else {
        showAuthErrorDialog(
          "Unrecognized account type: '$role'. Please contact support.",
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog(e.toString());
      }
    }
  }

  void _showRoleSelectionDialog(bool isConfigured) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color primaryColor = Theme.of(context).primaryColor;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: TD.card(isDark),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              "Choose Dashboard",
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            const Text(
              "Your email is registered as an Administrator and a Parent.",
              style: TextStyle(color: Colors.grey, fontSize: 13),
            ),
            const SizedBox(height: 20),
            ListTile(
              leading: CircleAvatar(
                backgroundColor: primaryColor.withValues(alpha: 0.1),
                child: Icon(Icons.admin_panel_settings, color: primaryColor),
              ),
              title: const Text(
                "Admin Dashboard",
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: const Text(
                "Manage school, staff, and settings",
                style: TextStyle(fontSize: 12),
              ),
              onTap: () {
                Navigator.pop(ctx);
                Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(
                    builder: (_) => isConfigured
                        ? const DashboardScreen(userRole: "Admin")
                        : const SetupWizardScreen(),
                  ),
                );
              },
            ),
            const Divider(),
            ListTile(
              leading: CircleAvatar(
                backgroundColor: Colors.green.withValues(alpha: 0.1),
                child: const Icon(Icons.family_restroom, color: Colors.green),
              ),
              title: const Text(
                "Parent Portal",
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: const Text(
                "View your children's records and fees",
                style: TextStyle(fontSize: 12),
              ),
              onTap: () {
                Navigator.pop(ctx);
                Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const ParentDashboardScreen(),
                  ),
                );
              },
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  // ============================================================================
  // 🖼️ NEW UI BUILDER — presentation only. No authentication/routing logic
  // lives below this line; every button calls the original handlers above.
  // ============================================================================
  static const double _desktopBreakpoint = 900;

  // Welcome (landing) view vs login form. Starts on the welcome view only when
  // there is no existing session, so the session-resume path is unaffected.
  late bool _showWelcome = _supabase.auth.currentSession == null;

  @override
  Widget build(BuildContext context) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color bgColor = TD.bg(isDark);

    // 🚨 SESSION RESUME: a valid session already exists, so skip the login
    // form entirely while _checkAndNavigate() (triggered in initState) routes
    // to the right dashboard.
    if (_isResumingSession) {
      return Scaffold(
        backgroundColor: bgColor,
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return PopScope(
      // System back from the login form returns to the welcome view.
      canPop: _showWelcome,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) setState(() => _showWelcome = true);
      },
      child: Scaffold(
        backgroundColor: bgColor,
        body: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          layoutBuilder: (current, previous) => Stack(
            fit: StackFit.expand,
            children: [...previous, ?current],
          ),
          child: KeyedSubtree(
            key: ValueKey<bool>(_showWelcome),
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth >= _desktopBreakpoint) {
                  return _buildDesktop(isDark);
                }
                return _buildMobile(constraints, isDark);
              },
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 📱 MOBILE + TABLET (content is capped at 480px wide and centred on tablets)
  // ---------------------------------------------------------------------------
  Widget _buildMobile(BoxConstraints c, bool isDark) {
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: _showWelcome
                ? _buildWelcomeMobile(c, isDark)
                : _buildForm(isDark),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 🖥️ DESKTOP (>= 900px): feature panel + form column
  // ---------------------------------------------------------------------------
  Widget _buildDesktop(bool isDark) {
    return Row(
      children: [
        Expanded(flex: 5, child: _buildDesktopPanel(isDark)),
        Expanded(
          flex: 5,
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: _showWelcome
                    ? _buildDesktopWelcome(isDark)
                    : _buildForm(isDark),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDesktopPanel(bool isDark) {
    return Container(
      margin: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: TD.mint(isDark),
        borderRadius: BorderRadius.circular(40),
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(48),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _logoChip(isDark, 64),
                const SizedBox(height: 28),
                Text("Manage your school with ease", style: TD.h(isDark, size: 40)),
                const SizedBox(height: 12),
                Text(
                  "Everything your school needs, in one place.",
                  style: TD.u(isDark, size: 17),
                ),
                const SizedBox(height: 28),
                ..._featureCards(isDark, onWhite: true),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The Trideta logo (same asset as the app icon and splash); a plain "T"
  /// only if the image ever fails to load.
  Widget _logoChip(bool isDark, double size) => SizedBox(
    width: size,
    height: size,
    child: ClipOval(
      child: Image.asset(
        'assets/icon/trideta_icon.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        semanticLabel: 'Trideta',
        errorBuilder: (_, _, _) => Container(
          color: TD.accent,
          alignment: Alignment.center,
          child: Text("T", style: TD.h(isDark, size: size * 0.42, color: Colors.white)),
        ),
      ),
    ),
  );

  List<Widget> _featureCards(bool isDark, {bool onWhite = false}) => [
    TCard(
      color: onWhite ? TD.chip(isDark) : TD.mint(isDark),
      icon: Icons.assignment_outlined,
      title: "Results",
      subtitle: "Reports, ready to publish",
      leading: onWhite ? TChip(icon: Icons.assignment_outlined, background: TD.mint(isDark)) : null,
    ),
    TCard(
      color: onWhite ? TD.chip(isDark) : TD.yellow(isDark),
      icon: Icons.account_balance_wallet_outlined,
      title: "Fees",
      subtitle: "Payments and receipts",
      leading: onWhite
          ? TChip(icon: Icons.account_balance_wallet_outlined, background: TD.yellow(isDark))
          : null,
    ),
    TCard(
      color: onWhite ? TD.chip(isDark) : TD.purple(isDark),
      icon: Icons.groups_outlined,
      title: "Staff and classes",
      subtitle: "Roles and attendance",
      leading: onWhite ? TChip(icon: Icons.groups_outlined, background: TD.purple(isDark)) : null,
    ),
  ];

  // ---------------------------------------------------------------------------
  // 👋 WELCOME VIEW ("Manage your school with ease")
  // ---------------------------------------------------------------------------
  void _continueAsGuest() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const GuestHomeScreen()),
    );
  }

  Widget _buildWelcomeMobile(BoxConstraints c, bool isDark) {
    final compact = c.maxHeight < 700;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ..._featureCards(isDark),
        SizedBox(height: compact ? 16 : 26),
        Text("Manage your school with ease", style: TD.h(isDark, size: 34)),
        const SizedBox(height: 8),
        Text(
          "Everything your school needs, in one place.",
          style: TD.u(isDark, size: 15),
        ),
        const SizedBox(height: 22),
        _buildWelcomeActions(isDark),
      ],
    );
  }

  // Desktop: the left panel already carries the headline, so the right
  // column only shows a short title plus the same actions.
  Widget _buildDesktopWelcome(bool isDark) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text("Get started", style: TD.h(isDark, size: 36)),
        const SizedBox(height: 8),
        Text("Choose how you'd like to continue.", style: TD.u(isDark, size: 15)),
        const SizedBox(height: 28),
        _buildWelcomeActions(isDark),
      ],
    );
  }

  Widget _googleLabel(bool isDark, String text) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(width: 22, height: 22, child: CustomPaint(painter: _GoogleLogoPainter())),
      const SizedBox(width: 10),
      Flexible(
        child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TD.button()),
      ),
    ],
  );

  void _openRegistration() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WebGate.guestOnly
            ? const UseTheAppScreen(forRegistration: true)
            : const SchoolRegistrationScreen(),
      ),
    );
  }

  Widget _buildWelcomeActions(bool isDark) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 🚨 GOOGLE → existing handler
        SizedBox(
          height: 56,
          child: FilledButton(
            onPressed: _loginWithGoogle,
            child: _googleLabel(isDark, "Continue with Google"),
          ),
        ),
        const SizedBox(height: 10),
        // REGISTER WITH EMAIL → same screen as the old "Sign up" link
        TButton("Register with email", secondary: true, onPressed: _openRegistration),
        const SizedBox(height: 10),
        // 🚨 GUEST → guest mode (find schools, read news)
        TextButton(
          onPressed: _continueAsGuest,
          style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          child: const Text("Continue as guest"),
        ),
        // Staff check-in screen (a spare device; no login).
        TextButton.icon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const CheckinScreenKiosk()),
          ),
          icon: Icon(Icons.qr_code_2_rounded, color: TD.muted(isDark), size: 18),
          label: Text(
            "Staff check-in screen",
            style: TextStyle(color: TD.muted(isDark), fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ),
        const SizedBox(height: 8),
        // ALREADY HAVE AN ACCOUNT? → show the login form
        Center(
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text("Already have an account? ", style: TD.u(isDark)),
              GestureDetector(
                onTap: () => setState(() => _showWelcome = false),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    "Log in",
                    style: TextStyle(
                      color: TD.ink(isDark),
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 🔐 THE FORM (shared by mobile, tablet and desktop — single set of
  // controllers and handlers, no duplicated logic)
  // ---------------------------------------------------------------------------
  Widget _buildForm(bool isDark) {
    final muted = TD.muted(isDark);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(alignment: Alignment.centerLeft, child: _logoChip(isDark, 56)),
        const SizedBox(height: 22),
        Text("Welcome back", style: TD.h(isDark, size: 36)),
        const SizedBox(height: 8),
        Text("Sign in to continue to your school.", style: TD.u(isDark, size: 15)),
        const SizedBox(height: 22),

        // LOGIN ID (email or phone — same controller as before)
        _buildPillField(
          isDark: isDark,
          controller: _emailController,
          hint: "Email or phone number",
          icon: Icons.mail_outline_rounded,
          action: TextInputAction.next,
          onSubmitted: (_) => FocusScope.of(context).nextFocus(),
        ),
        const SizedBox(height: 10),

        // PASSWORD
        _buildPillField(
          isDark: isDark,
          controller: _passwordController,
          hint: "Password",
          icon: Icons.lock_outline_rounded,
          obscure: _obscurePassword,
          action: TextInputAction.done,
          onSubmitted: (_) => _handleLogin(),
          suffix: IconButton(
            icon: Icon(
              _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
              color: muted,
            ),
            onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
          ),
        ),

        // 🚨 PASSWORD RECOVERY (same navigation as before)
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ForgotPasswordScreen(
                    initialEmail: _emailController.text.trim(),
                  ),
                ),
              );
            },
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              minimumSize: const Size(50, 40),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              "Forgot password?",
              style: TextStyle(color: TD.ink(isDark), fontSize: 14, fontWeight: FontWeight.w500),
            ),
          ),
        ),
        const SizedBox(height: 12),

        // LOG IN BUTTON
        TButton("Log in", loading: _isLoading, onPressed: _handleLogin),
        const SizedBox(height: 14),

        // OR CONTINUE WITH
        Row(
          children: [
            Expanded(child: Divider(color: TD.line(isDark))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text("or continue with", style: TD.u(isDark, size: 13)),
            ),
            Expanded(child: Divider(color: TD.line(isDark))),
          ],
        ),
        const SizedBox(height: 14),

        // 🚨 GOOGLE (same handler as before)
        SizedBox(
          height: 56,
          child: FilledButton(
            onPressed: _loginWithGoogle,
            style: FilledButton.styleFrom(
              backgroundColor: TD.card(isDark),
              foregroundColor: TD.ink(isDark),
            ),
            child: _googleLabel(isDark, "Continue with Google"),
          ),
        ),

        // 🚨 BIOMETRICS (only shown when available, same handler as before)
        if (_canCheckBiometrics) ...[
          const SizedBox(height: 18),
          Center(
            child: InkWell(
              onTap: _handleBiometricLogin,
              borderRadius: BorderRadius.circular(20),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.fingerprint_rounded, size: 40, color: TD.ink(isDark)),
                    const SizedBox(height: 4),
                    Text(
                      "Login with biometrics",
                      style: TextStyle(
                        color: TD.ink(isDark),
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 22),
        _buildSignUpText(isDark, TD.ink(isDark)),
      ],
    );
  }

  // Grey pill text field used for both Login ID and Password
  Widget _buildPillField({
    required bool isDark,
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    bool obscure = false,
    Widget? suffix,
    TextInputAction? action,
    ValueChanged<String>? onSubmitted,
  }) {
    return TextFormField(
      controller: controller,
      obscureText: obscure,
      // Login ID is an email or a phone number: the "@" keyboard has both.
      keyboardType: obscure ? null : TextInputType.emailAddress,
      autocorrect: false,
      enableSuggestions: !obscure,
      textInputAction: action,
      style: TextStyle(fontSize: 16, color: TD.ink(isDark)),
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 18, right: 10),
          child: Icon(icon, color: TD.muted(isDark)),
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        suffixIcon: suffix,
        contentPadding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      ),
      onFieldSubmitted: onSubmitted,
    );
  }

  // Clickable "Create account" row (same navigation as the old Sign Up link)
  Widget _buildSignUpText(bool isDark, Color accent) {
    return Center(
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text("New to Trideta? ", style: TD.u(isDark)),
          GestureDetector(
            onTap: _openRegistration,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                "Create account",
                style: TextStyle(color: accent, fontWeight: FontWeight.w700, fontSize: 14),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Multi-colour Google "G" drawn with arcs (no image asset needed)
class _GoogleLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width * 0.36;
    final sw = size.width * 0.2;
    final rect = Rect.fromCircle(center: c, radius: r);

    Paint p(Color color) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..color = color;

    canvas.drawArc(rect, -2.35, 1.55, false, p(const Color(0xFFEA4335)));
    canvas.drawArc(rect, 2.4, 1.54, false, p(const Color(0xFFFBBC05)));
    canvas.drawArc(rect, 0.85, 1.55, false, p(const Color(0xFF34A853)));
    canvas.drawArc(rect, 0.0, 0.85, false, p(const Color(0xFF4285F4)));
    canvas.drawLine(
      c,
      Offset(c.dx + r + sw / 2, c.dy),
      p(const Color(0xFF4285F4)),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
