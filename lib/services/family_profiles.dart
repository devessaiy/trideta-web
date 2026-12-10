import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Netflix-style family profiles on the parent app: the parent and each
/// child have a profile with a 4-digit PIN and a security question.
///
/// PINs and answers live only on the server (as hashes) and are only checked
/// there; nothing about them is stored on the phone. A child at more than one
/// school is one profile linked to every school record.
///
/// Trideta switches the whole feature on with `app_release.profile_pins`.
class FamilyProfile {
  final String id;
  final bool isParent;
  final String name;
  final bool hasPin;
  final DateTime? lockedUntil;
  final bool resetPending;
  final List<String> studentIds;

  const FamilyProfile({
    required this.id,
    required this.isParent,
    required this.name,
    required this.hasPin,
    required this.lockedUntil,
    required this.resetPending,
    required this.studentIds,
  });

  factory FamilyProfile.fromJson(Map<String, dynamic> j) => FamilyProfile(
        id: j['id'].toString(),
        isParent: j['kind'] == 'parent',
        name: (j['name'] ?? '').toString(),
        hasPin: j['has_pin'] == true,
        lockedUntil: j['locked_until'] == null ? null : DateTime.tryParse(j['locked_until'].toString())?.toLocal(),
        resetPending: j['reset_pending'] == true,
        studentIds: [for (final s in (j['student_ids'] as List? ?? const [])) s.toString()],
      );
}

/// Result of checking a PIN or a security answer.
class FamilyCheck {
  final bool ok;
  final bool needsSetup;
  final int? attemptsLeft;
  final int? lockedMinutes;
  final String? ticket;
  const FamilyCheck({required this.ok, this.needsSetup = false, this.attemptsLeft, this.lockedMinutes, this.ticket});

  factory FamilyCheck.fromJson(dynamic raw) {
    final j = Map<String, dynamic>.from(raw as Map);
    return FamilyCheck(
      ok: j['ok'] == true,
      needsSetup: j['needs_setup'] == true,
      attemptsLeft: (j['attempts_left'] as num?)?.toInt(),
      lockedMinutes: (j['locked_minutes'] as num?)?.toInt(),
      ticket: j['ticket']?.toString(),
    );
  }
}

class FamilyProfiles {
  FamilyProfiles._();

  static SupabaseClient get _db => Supabase.instance.client;

  /// True once the profile picker has been shown in this app run, so the
  /// parent screens know to offer "Switch profile".
  static bool active = false;

  static const _cacheKey = 'family_profiles_on_v1';

  /// Whether Trideta has switched profiles on. Never throws. Without a
  /// connection the last known answer is used, so going offline does not
  /// skip the PIN screen once profiles are on.
  static Future<bool> enabled() async {
    if (kIsWeb) return false; // The website is guest-only for parents.
    final prefs = await SharedPreferences.getInstance();
    try {
      final row = await _db
          .from('app_release')
          .select('profile_pins')
          .eq('platform', 'android')
          .maybeSingle()
          .timeout(const Duration(seconds: 6));
      final on = row?['profile_pins'] == true;
      await prefs.setBool(_cacheKey, on);
      return on;
    } catch (e) {
      debugPrint('Profile switch not read: $e');
      return prefs.getBool(_cacheKey) ?? false;
    }
  }

  static Future<List<FamilyProfile>> load() async {
    final rows = await _db.rpc('my_family_profiles');
    return [for (final r in (rows as List)) FamilyProfile.fromJson(Map<String, dynamic>.from(r as Map))];
  }

  static Future<FamilyCheck> unlock(String profileId, String pin) async =>
      FamilyCheck.fromJson(await _db.rpc('unlock_family_profile', params: {'p_id': profileId, 'p_pin': pin}));

  /// First PIN, a new PIN after the school's reset, a change with the current
  /// PIN, or a new PIN with the ticket from the security question.
  static Future<FamilyCheck> setPin(
    String profileId, {
    required String pin,
    required String question,
    required String answer,
    String? currentPin,
    String? ticket,
  }) async =>
      FamilyCheck.fromJson(await _db.rpc('set_family_profile_pin', params: {
        'p_id': profileId,
        'p_pin': pin,
        'p_question': question,
        'p_answer': answer,
        'p_current_pin': currentPin,
        'p_ticket': ticket,
      }));

  static Future<String?> question(String profileId) async =>
      (await _db.rpc('family_profile_question', params: {'p_id': profileId}))?.toString();

  static Future<FamilyCheck> answer(String profileId, String answer) async =>
      FamilyCheck.fromJson(await _db.rpc('answer_family_question', params: {'p_id': profileId, 'p_answer': answer}));

  static Future<void> askSchool(String profileId) =>
      _db.rpc('request_family_reset', params: {'p_id': profileId});

  /// A readable message for a failed call.
  static String error(Object e) {
    if (e is PostgrestException && e.code == 'P0001') return e.message;
    return 'Could not reach the server. Check your connection and try again.';
  }
}
