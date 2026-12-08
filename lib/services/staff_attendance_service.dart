import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Staff daily check-in and check-out (Premium, switched on per school by
/// Trideta). Every rule is enforced by the database; this only calls it.
class StaffAttendanceService {
  StaffAttendanceService._();

  static final SupabaseClient _db = Supabase.instance.client;
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _deviceKey = 'trideta_staff_device_id_v1';
  static const String _screenKey = 'trideta_checkin_screen_key_v1';

  /// A random id for this phone, kept in secure storage. The database ties
  /// each staff member to one phone; a new phone needs the admin's approval.
  static Future<String> deviceId() async {
    var id = await _storage.read(key: _deviceKey);
    if (id == null || id.length < 16) {
      final r = Random.secure();
      id =
          'dev-${List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
      await _storage.write(key: _deviceKey, value: id);
    }
    return id;
  }

  /// Whether staff attendance is on for the signed-in user's school, which
  /// ways of checking in it allows, and today's record.
  static Future<StaffAttendanceStatus> status() async {
    final res = await _db.rpc('staff_attendance_status');
    return StaffAttendanceStatus.fromJson(
      res is Map ? Map<String, dynamic>.from(res) : const {},
    );
  }

  /// Checks in or out with this phone. [method] is 'screen' (with the code
  /// scanned from the check-in screen) or 'self'.
  static Future<Map<String, dynamic>> check({
    required bool checkIn,
    required String method,
    String? code,
  }) async {
    final res = await _db.rpc(
      'staff_check',
      params: {
        'p_action': checkIn ? 'in' : 'out',
        'p_method': method,
        'p_code': code,
        'p_device_id': await deviceId(),
      },
    );
    return Map<String, dynamic>.from(res as Map);
  }

  /// A manager scans a staff ID card at the gate.
  static Future<Map<String, dynamic>> gateScan(
    String cardCode, {
    required bool checkIn,
  }) async {
    final res = await _db.rpc(
      'staff_gate_scan',
      params: {'p_card_code': cardCode, 'p_action': checkIn ? 'in' : 'out'},
    );
    return Map<String, dynamic>.from(res as Map);
  }

  // --- Check-in screen (a spare device, no login) ---------------------------

  static Future<String?> savedScreenKey() => _storage.read(key: _screenKey);

  static Future<void> saveScreenKey(String key) =>
      _storage.write(key: _screenKey, value: key);

  static Future<void> forgetScreenKey() => _storage.delete(key: _screenKey);

  /// The code the screen shows now (it changes every 20 seconds).
  static Future<Map<String, dynamic>> screenCode(String key) async {
    final res = await _db.rpc('checkin_screen_code', params: {'p_key': key});
    return Map<String, dynamic>.from(res as Map);
  }

  static bool looksLikeScreenKey(String s) =>
      RegExp(r'^TRDKIOSK:[0-9a-f]{48}$').hasMatch(s.trim());

  static bool looksLikeCheckinCode(String s) => s.startsWith('TRDCHK:');

  static bool looksLikeStaffCard(String s) =>
      RegExp(r'^TRDSTF-[0-9A-F]{12}$').hasMatch(s.trim());
}

class StaffAttendanceStatus {
  final bool active;
  final bool enabled;
  final bool premium;
  final bool isStaff;
  final List<String> modes;
  final String startTime;
  final String? closedReason;
  final DateTime? checkInAt;
  final DateTime? checkOutAt;

  const StaffAttendanceStatus({
    required this.active,
    required this.enabled,
    required this.premium,
    required this.isStaff,
    required this.modes,
    required this.startTime,
    required this.closedReason,
    required this.checkInAt,
    required this.checkOutAt,
  });

  factory StaffAttendanceStatus.fromJson(Map<String, dynamic> j) {
    final today = j['today'] is Map ? j['today'] as Map : const {};
    DateTime? t(dynamic v) =>
        v == null ? null : DateTime.tryParse(v.toString())?.toLocal();
    return StaffAttendanceStatus(
      active: j['active'] == true,
      enabled: j['enabled'] == true,
      premium: j['premium'] == true,
      isStaff: j['is_staff'] == true,
      modes: (j['modes'] is List)
          ? List<String>.from((j['modes'] as List).map((e) => e.toString()))
          : const ['gate', 'screen'],
      startTime: (j['start_time'] ?? '08:00').toString(),
      closedReason: j['closed_reason']?.toString(),
      checkInAt: t(today['check_in_at']),
      checkOutAt: t(today['check_out_at']),
    );
  }

  bool allows(String mode) => modes.contains(mode);
}
