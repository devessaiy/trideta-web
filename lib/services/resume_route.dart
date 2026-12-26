import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:trideta_v2/dashboard.dart';
import 'package:trideta_v2/main.dart' show appColorNotifier;
import 'package:trideta_v2/screens/admin/finance_dashboard_screen.dart';
import 'package:trideta_v2/screens/alumni/alumni_screens.dart';
import 'package:trideta_v2/screens/family/family_gate_screen.dart';
import 'package:trideta_v2/screens/guest/web_gate.dart';
import 'package:trideta_v2/screens/super_admin/trideta_owner_dashboard.dart';
import 'package:trideta_v2/screens/teacher/teacher_dashboard_screen.dart';
import 'package:trideta_v2/services/session_guard.dart';

/// Where a returning, still signed-in user goes, worked out from what was
/// saved on this phone the last time the server could be reached
/// ([SessionSnapshot]). No internet is needed.
///
/// Used by the splash screen (so a returning user goes straight to their
/// dashboard, without the login screen showing first) and by the login
/// screen. After opening the screen, the caller runs
/// [SessionGuard.revalidate], which signs the user out at once if the
/// account was suspended or removed, the school was terminated, or the
/// sign-in itself was revoked or has expired.
class ResumeRoute {
  /// - `null`: no quick route; use the full login checks (no saved copy,
  ///   unfinished school setup, unknown role, or any error).
  /// - `askRole: true`: an admin who is also a parent; the login screen asks
  ///   which side to open.
  /// - otherwise `screen` is the dashboard to open.
  static Future<({Widget? screen, bool askRole})?> find() async {
    try {
      final user = Supabase.instance.client.auth.currentUser;
      if (user == null) return null;
      final snap = await SessionSnapshot.load(user.id);
      if (snap == null) return null;

      final role = (snap['role'] ?? '').toString();
      // Website (when switched to guest-only): only Trideta's owner signs in here.
      if (WebGate.guestOnly && snap['isOwner'] != true && role != 'owner') {
        return (screen: const UseTheAppScreen(), askRole: false);
      }
      if (role == 'admin' && snap['isConfigured'] != true) {
        return null; // unfinished school setup: use the normal checks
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

      if (snap['isOwner'] == true || role == 'owner') {
        return (screen: const TridetaOwnerDashboard(), askRole: false);
      }
      if (role == 'admin') {
        if (snap['isAlsoParent'] == true) return (screen: null, askRole: true);
        return (screen: const DashboardScreen(userRole: "Admin"), askRole: false);
      }
      if (role == 'parent') {
        return (screen: const FamilyGateScreen(), askRole: false);
      }
      if (role == 'teacher') {
        return (screen: TeacherDashboardScreen(userRole: role), askRole: false);
      }
      if (role == 'bursar' || role == 'finance') {
        return (screen: FinanceDashboardScreen(userRole: role), askRole: false);
      }
      if (role == 'alumni') {
        return (screen: const AlumniGateScreen(), askRole: false);
      }
      return null;
    } catch (e) {
      debugPrint('Quick resume skipped: $e');
      return null;
    }
  }
}
