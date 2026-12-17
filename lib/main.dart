import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/app_theme.dart';
import 'package:trideta_v2/theme/t.dart';

// 🚨 UPDATED: Using bulletproof absolute imports
import 'package:trideta_v2/screens/auth/login_screen.dart';
import 'package:trideta_v2/screens/boot_splash_screen.dart'; // 🚨 Imports your new loader!
import 'package:trideta_v2/services/app_update_gate.dart';
import 'package:trideta_v2/services/lookup_cache.dart';

// 🚨 FIREBASE IMPORTS
import 'package:firebase_messaging/firebase_messaging.dart';

// 1. GLOBAL KEY
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

// 2. THE "HALL PASS" (Security Bypass Flag)
bool isInteractingWithSystem = false;

// 3. THEMING NOTIFIERS (Moved up here so the splash screen can update them)
final ValueNotifier<ThemeMode> themeNotifier = ValueNotifier(ThemeMode.system);
// The school's brand colour. Since the Soft Pastel redesign it is NOT used by
// the app theme; only ID cards, report cards and receipts use it.
final ValueNotifier<Color> appColorNotifier = schoolBrand;

// 🚨 BACKGROUND NOTIFICATION HANDLER
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  debugPrint("Handling a background message: ${message.messageId}");
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Full screen: draw behind the status and navigation bars on every page.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    AppTheme.overlay(
      WidgetsBinding.instance.platformDispatcher.platformBrightness ==
          Brightness.dark,
    ),
  );

  // 🚨 FIXED: Run MyApp directly so the ThemeBuilders wrap the ENTIRE app!
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  // 🚨 REMOVED showOnboarding: The routing logic is now safely handled inside BootSplashScreen
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    // Catch people who leave the app open for days across a forced update.
    if (state == AppLifecycleState.resumed) {
      AppUpdateGate.recheckOnResume();
      // Back on screen: open finance screens reload their balances quietly,
      // so a payment made while the app was in the background shows at once.
      FinanceSignal.changed();
    }

    if (state == AppLifecycleState.detached && !isInteractingWithSystem) {
      debugPrint("--- APP CLOSED: LOCKING SCREEN ---");

      navigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(builder: (context) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeNotifier,
      builder: (context, currentMode, child) {
        return MaterialApp(
          navigatorKey: navigatorKey,
          debugShowCheckedModeBanner: false,
          title: 'Trideta',
          themeMode: currentMode,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          // Edge to edge: the status bar is transparent; the navigation bar
          // area takes the page colour (white / black), so 3-button navigation
          // matches the app in light and dark mode.
          builder: (context, child) {
            final d = Theme.of(context).brightness == Brightness.dark;
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: AppTheme.overlay(d),
              child: ColoredBox(
                color: TD.bg(d),
                child: SafeArea(
                  top: false,
                  left: false,
                  right: false,
                  child: child ?? const SizedBox.shrink(),
                ),
              ),
            );
          },
          home: const BootSplashScreen(),
        );
      },
    );
  }
}
