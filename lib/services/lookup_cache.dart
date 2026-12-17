import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Short-lived, in-memory copies of lookups that many screens read and that
/// rarely change: the school's current session and term, its fee structures
/// and the signed-in user's school.
///
/// - A copy is used for at most [ttl]; after that the server is asked again.
/// - Requests that start at the same time share one network call.
/// - Payments and balances are never kept here, so money figures always come
///   from the server.
/// - [clear] drops everything. It runs on every [FinanceSignal.changed]
///   (payment, fee change, app back on screen, push message) and on
///   pull-to-refresh, so a refresh always reads fresh lookups.
class LookupCache {
  static const Duration ttl = Duration(minutes: 2);
  static final Map<String, ({Future<Object?> value, DateTime at})> _entries = {};

  static Future<T> _get<T>(
    String key,
    Future<T> Function() fetch, {
    bool force = false,
  }) {
    final e = _entries[key];
    if (!force && e != null && DateTime.now().difference(e.at) < ttl) {
      return e.value.then((v) => _copy(v) as T);
    }
    final f = fetch();
    final entry = (value: f as Future<Object?>, at: DateTime.now());
    _entries[key] = entry;
    // A failed request is not kept: the next caller tries again.
    f.then((_) {}, onError: (Object _) {
      if (identical(_entries[key], entry)) _entries.remove(key);
    });
    return f.then((v) => _copy(v) as T);
  }

  /// Every caller gets its own copy, so changing a map on one screen never
  /// changes what another screen reads.
  static Object? _copy(Object? v) {
    if (v is List) return [for (final x in v) _copy(x)];
    if (v is Map) {
      return <String, dynamic>{
        for (final e in v.entries) e.key.toString(): _copy(e.value),
      };
    }
    return v;
  }

  static void clear() => _entries.clear();

  /// The school's current session and term:
  /// `{'current_session': ..., 'current_term': ...}`.
  static Future<Map<String, dynamic>> schoolTerm(
    SupabaseClient db,
    String schoolId, {
    bool force = false,
  }) {
    return _get('term:$schoolId', () async {
      final row = await db
          .from('schools')
          .select('current_session, current_term')
          .eq('id', schoolId)
          .single();
      return Map<String, dynamic>.from(row);
    }, force: force);
  }

  /// Every fee structure of the school, with the columns the fee rules use.
  static Future<List<Map<String, dynamic>>> feeStructures(
    SupabaseClient db,
    String schoolId, {
    bool force = false,
  }) {
    return _get('fees:$schoolId', () async {
      final rows = await db
          .from('fee_structures')
          .select(
            'id, fee_name, amount, academic_session, academic_term, applicable_classes, applicable_class_ids, applicable_categories',
          )
          .eq('school_id', schoolId);
      return [for (final r in rows) Map<String, dynamic>.from(r)];
    }, force: force);
  }

  /// The signed-in user's school id (from their profile), or null.
  static Future<String?> mySchoolId(SupabaseClient db, {bool force = false}) {
    final uid = db.auth.currentUser?.id;
    if (uid == null) return Future.value(null);
    return _get('myschool:$uid', () async {
      final row = await db
          .from('profiles')
          .select('school_id')
          .eq('id', uid)
          .single();
      return row['school_id']?.toString();
    }, force: force);
  }
}

/// Tells open finance screens to reload their balances quietly.
///
/// Fired after a payment is recorded or a fee is added, changed or removed
/// on this phone, when the app comes back on screen, and when a push message
/// arrives while the app is open (a payment made on another phone usually
/// comes with one). Screens that show money listen to [changes] and reload
/// in the background, so the new balance appears without a spinner.
class FinanceSignal {
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  static void changed() {
    LookupCache.clear();
    changes.value++;
  }
}
