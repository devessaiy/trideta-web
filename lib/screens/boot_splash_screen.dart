import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:trideta_v2/screens/guest/guest_home_screen.dart';
import 'package:trideta_v2/screens/guest/web_gate.dart';
import 'dart:math' as math;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/services/supabase_config.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'package:trideta_v2/services/notification_service.dart';
import 'package:trideta_v2/services/app_update_gate.dart';
import 'package:trideta_v2/services/resume_route.dart';
import 'package:trideta_v2/services/app_permissions.dart';
import 'package:trideta_v2/screens/shared/permissions_screen.dart';
import 'package:trideta_v2/services/session_guard.dart';
import 'package:trideta_v2/firebase_options.dart';
import 'package:trideta_v2/main.dart'; // Imports notifiers

// ROUTING IMPORTS
import 'package:trideta_v2/screens/auth/onboarding_screen.dart';
import 'package:trideta_v2/screens/auth/login_screen.dart';

// Trideta Blue — the splash always uses this, because the school colour is
// still being loaded while the splash is showing.
const Color _kSplashBlue = Color(0xFF007ACC);

class BootSplashScreen extends StatefulWidget {
  const BootSplashScreen({super.key});

  @override
  State<BootSplashScreen> createState() => _BootSplashScreenState();
}

class _BootSplashScreenState extends State<BootSplashScreen>
    with TickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _scaleAnimation;
  bool _logoPrecached = false;

  // Starts the moment Supabase is ready and runs alongside the rest of boot,
  // so it adds no waiting in the normal case. Never throws.
  Future<AppUpdateInfo> _updateCheck = Future.value(AppUpdateInfo.none);

  // True when the permissions screen opens after the splash (first open, or
  // something Trideta uses is still not allowed). Android phones only.
  bool _showPermissions = false;

  @override
  void initState() {
    super.initState();

    // Controls the gentle pulsing of the logo
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);

    _scaleAnimation = Tween<double>(begin: 0.96, end: 1.04).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _startBootSequence();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // ⚡ Decode the logo up-front so it never pops in late.
    if (!_logoPrecached) {
      _logoPrecached = true;
      precacheImage(
        const AssetImage('assets/icon/trideta_icon.png'),
        context,
        onError: (e, s) {},
      );
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _startBootSequence() async {
    // Wait for BOTH the initialization logic AND a short, smooth display.
    // ⚡ The display time was 1500ms; 700ms is enough to show the brand.
    await Future.wait([
      _initializeAllServices(),
      Future.delayed(const Duration(milliseconds: 700)),
    ]);

    _navigateNext();
  }

  Future<void> _initializeAllServices() async {
    // ⚡ Start reading the saved preferences straight away — it needs nothing
    // else, so it can finish while Firebase and Supabase are starting.
    final prefsFuture = SharedPreferences.getInstance();

    // 1 + 2. FIREBASE and SUPABASE do not depend on each other, so they now
    // start together instead of one after the other.
    await Future.wait([
      Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      ).then((_) {
        FirebaseMessaging.onBackgroundMessage(
          firebaseMessagingBackgroundHandler,
        );
      }),
      Supabase.initialize(
        url: supabaseUrl,
        anonKey: supabaseAnonKey,
      ).then((_) {
        // 2b. UPDATE CHECK (read in _navigateNext).
        _updateCheck = AppUpdateGate.check();
      }),
    ]);

    // 3. SMART NOTIFICATIONS
    // ⚡ These need Firebase AND Supabase, so they start only after both are
    // ready. They finish in the background: the app no longer waits up to
    // 5 seconds for them on the splash screen. Nothing on the next screen
    // needs them to be done (the push token is saved when they finish, and
    // again at every sign-in).
    final session = Supabase.instance.client.auth.currentSession;
    // When the permissions screen comes next, it explains notifications
    // first and starts them itself; otherwise their pop-up would appear
    // before the explanation. Local checks only: no waiting on the internet.
    _showPermissions = await AppPermissions.needsPrompt();
    if ((!kIsWeb || session != null) && !_showPermissions) {
      NotificationService().initialize().catchError((Object e) {
        debugPrint("Notifications setup failed: $e");
      });
    }

    // ==========================================
    // 4. LOAD SAVED PREFERENCES & BRAND COLOR
    // ==========================================
    final prefs = await prefsFuture;
    final savedTheme = prefs.getString('saved_theme');

    if (savedTheme == 'light') {
      themeNotifier.value = ThemeMode.light;
    } else if (savedTheme == 'dark') {
      themeNotifier.value = ThemeMode.dark;
    } else {
      themeNotifier.value = ThemeMode.system;
    }

    // DATABASE COLOR LOGIC
    Color finalColor = _kSplashBlue; // Default Trideta Blue

    // Use the colour saved on this phone first: no waiting on the internet.
    final int? cachedColorInt = prefs.getInt('app_primary_color');
    final bool useCachedColor = session != null && cachedColorInt != null;
    if (useCachedColor) {
      finalColor = Color(cachedColorInt);
    }

    if (session != null && !useCachedColor) {
      // ⚡ No colour saved on this phone yet: start with the default and
      // fetch the school's colour in the background (it was a wait of up to
      // 5 seconds). The colour is only used on ID cards, report cards and
      // receipts, which are never the first screen.
      _fetchBrandColor(session.user.id);
    } else {
      int? savedColor = prefs.getInt('app_primary_color');
      if (savedColor != null) finalColor = Color(savedColor);
    }

    appColorNotifier.value = finalColor;
  }

  /// The school's brand colour from the database, applied when it arrives.
  /// Same rules as before: admins and teachers get their school's colour;
  /// on any failure the default colour stays (this only runs when no colour
  /// was saved on this phone).
  static Future<void> _fetchBrandColor(String userId) async {
    try {
      final userData = await Supabase.instance.client
          .from('profiles')
          .select('role, schools(brand_color)')
          .eq('id', userId)
          .single()
          .timeout(const Duration(seconds: 5));

      final role = userData['role']?.toString().toLowerCase();

      // If they are an Admin/Teacher, try to use their school's color
      if (role != 'parent' && userData['schools'] != null) {
        String? dbColorStr = userData['schools']['brand_color'];

        if (dbColorStr != null && dbColorStr.isNotEmpty) {
          try {
            dbColorStr = dbColorStr.replaceAll('#', '');
            if (dbColorStr.length == 6) {
              dbColorStr = 'FF$dbColorStr';
            }
            appColorNotifier.value = Color(int.parse(dbColorStr, radix: 16));
          } catch (e) {
            debugPrint("Failed to parse DB color: $e");
          }
        }
      }
    } catch (e) {
      debugPrint("Offline or failed to fetch color: $e");
    }
  }

  void _navigateNext() async {
    // Below the minimum version: nothing else opens until it is updated.
    final update = await _updateCheck;
    if (!mounted) return;
    if (update.requirement == UpdateRequirement.required) {
      AppUpdateGate.block(update);
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    final hasSeenOnboarding = prefs.getBool('has_seen_onboarding') ?? false;

    final bool shouldShowOnboarding = kIsWeb ? false : !hasSeenOnboarding;

    // ⚡ Still signed in (the user did not log out): go straight to their
    // dashboard, so the login screen never shows, not even for a moment.
    // The account is re-checked in the background right after
    // (SessionGuard): a suspended or removed account, a terminated school
    // or a revoked or expired sign-in is signed out and sent to login.
    Widget? resumeScreen;
    if (!shouldShowOnboarding &&
        Supabase.instance.client.auth.currentSession != null) {
      final r = await ResumeRoute.find();
      if (r != null && !r.askRole) resumeScreen = r.screen;
    }

    if (mounted) {
      final bool resuming = resumeScreen != null;
      Widget nextScreen = resumeScreen ?? (shouldShowOnboarding
          ? const OnboardingScreen()
          : (WebGate.guestOnly && Supabase.instance.client.auth.currentSession == null
              ? const GuestHomeScreen() // guest-only website: start on Find a school
              : const LoginScreen()));
      // First open, or something was refused before: explain and ask, then
      // open the screen above.
      if (_showPermissions) {
        nextScreen = PermissionsScreen(
          next: nextScreen,
          startNotifications: true,
        );
      }

      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          // ⚡ Was 700ms; a quicker fade feels snappier.
          transitionDuration: const Duration(milliseconds: 350),
          pageBuilder: (_, _, _) => nextScreen,
          transitionsBuilder: (_, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
        ),
      );
      if (resuming) SessionGuard.revalidate();
      // Newer build available but not required: a skippable prompt.
      AppUpdateGate.apply(update);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Listen to the active theme from the MaterialApp
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    final double screenWidth = MediaQuery.of(context).size.width;

    return Scaffold(
      backgroundColor: TD.bg(isDark),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Soft pastel circles (top-left mint, bottom-right lilac)
          Positioned(
            left: -170,
            top: -150,
            child: _circle(420, TD.mint(isDark)),
          ),
          Positioned(
            right: -170,
            bottom: -130,
            child: _circle(math.min(screenWidth, 380.0), TD.purple(isDark)),
          ),

          // ─── CENTER CONTENT ───────────────────────────────────────────
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // APP LOGO (only this part animates)
                  RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: _scaleAnimation,
                      builder: (context, child) =>
                          Transform.scale(scale: _scaleAnimation.value, child: child),
                      child: Container(
                        width: 96,
                        height: 96,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white,
                        ),
                        child: ClipOval(
                          child: Image.asset(
                            'assets/icon/trideta_icon.png',
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stack) => Container(
                              color: TD.accent,
                              alignment: Alignment.center,
                              child: Text('T', style: TD.h(isDark, size: 40, color: Colors.white)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text('Trideta', style: TD.h(isDark, size: 38)),
                  const SizedBox(height: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 240),
                    child: Text(
                      'Powerful and intuitive school management software',
                      textAlign: TextAlign.center,
                      style: TD.u(isDark, size: 15),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ─── BOTTOM BRANDING ───────
          const Positioned(
            bottom: 36,
            left: 0,
            right: 0,
            child: SkynexAnimatedBranding(),
          ),
        ],
      ),
    );
  }

  Widget _circle(double size, Color color) => IgnorePointer(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Meta-Style Animated Skynex Branding Widget
// ─────────────────────────────────────────────────────────────────────────────
class SkynexAnimatedBranding extends StatefulWidget {
  const SkynexAnimatedBranding({super.key});

  @override
  State<SkynexAnimatedBranding> createState() => _SkynexAnimatedBrandingState();
}

class _SkynexAnimatedBrandingState extends State<SkynexAnimatedBranding>
    with SingleTickerProviderStateMixin {
  late AnimationController _sweepController;

  @override
  void initState() {
    super.initState();
    _sweepController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat();
  }

  @override
  void dispose() {
    _sweepController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('from', style: TD.u(isDark)),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            RepaintBoundary(
              child: AnimatedBuilder(
                animation: _sweepController,
                builder: (context, child) {
                  return ShaderMask(
                    shaderCallback: (Rect bounds) {
                      return SweepGradient(
                        startAngle: 0.0,
                        endAngle: math.pi * 2,
                        colors: [TD.ink(isDark), TD.muted(isDark), TD.ink(isDark)],
                        stops: const [0.0, 0.5, 1.0],
                        transform: GradientRotation(
                          _sweepController.value * 2 * math.pi,
                        ),
                      ).createShader(bounds);
                    },
                    child: const Icon(
                      Icons.all_inclusive_rounded,
                      size: 26,
                      color: Colors.white,
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 8),
            Text('SKYNEX', style: TD.h(isDark, size: 17).copyWith(letterSpacing: 2)),
          ],
        ),
      ],
    );
  }
}
