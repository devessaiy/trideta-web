import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Keeps the latest posts of a feed on the phone, so a feed opens instantly
/// (even offline) and later visits only ask the server for what changed.
///
/// A visit costs at most two small requests instead of re-reading the feed:
///  1. posts created or edited since the last visit (`updated_at` > last sync);
///  2. the ids and like counts of the posts already on the phone, which also
///     drops posts that were removed or hidden since.
/// Photos are kept on the phone separately by PhotoStore.
class FeedCache {
  /// How many of the newest posts are kept per feed.
  static const keep = 40;

  /// A full reload instead of a catch-up after this long away.
  static const maxAge = Duration(days: 30);

  final String key;
  FeedCache(String feed)
      : key = 'feed:v1:${Supabase.instance.client.auth.currentUser?.id ?? 'guest'}:$feed';

  List<Map<String, dynamic>> posts = [];
  Set<String> liked = {};

  /// Anything else the feed wants kept with its posts (e.g. school names).
  Map<String, dynamic> extra = {};
  String? syncedAt;
  DateTime? savedAt;

  /// Reads the saved posts. Returns false when there is nothing usable.
  Future<bool> read() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw == null) return false;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      savedAt = DateTime.tryParse(j['saved_at']?.toString() ?? '');
      if (savedAt == null || DateTime.now().difference(savedAt!) > maxAge) return false;
      posts = [for (final p in (j['posts'] as List)) Map<String, dynamic>.from(p as Map)];
      liked = {for (final l in (j['liked'] as List? ?? const [])) l.toString()};
      syncedAt = j['synced_at']?.toString();
      extra = Map<String, dynamic>.from(j['extra'] as Map? ?? const {});
      return posts.isNotEmpty && syncedAt != null;
    } catch (_) {
      return false;
    }
  }

  Future<void> write() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final top = posts.take(keep).toList();
      final ids = {for (final p in top) p['id'].toString()};
      await prefs.setString(
        key,
        jsonEncode({
          'saved_at': DateTime.now().toIso8601String(),
          'synced_at': syncedAt,
          'posts': top,
          'liked': liked.where(ids.contains).toList(),
          'extra': extra,
        }),
      );
    } catch (_) {}
  }

  /// Starts afresh from the newest page the server sent.
  void replace(List<Map<String, dynamic>> rows, Set<String> likedIds) {
    posts = List.of(rows);
    liked = {...likedIds};
    syncedAt = _newest(rows, null);
  }

  /// Brings the saved posts up to date. [query] must return the feed's base
  /// query (its select and filters) for the given columns. Returns false
  /// when too much changed to catch up; the caller then reloads.
  Future<bool> catchUp(
    PostgrestFilterBuilder<List<Map<String, dynamic>>> Function(String columns) query, {
    required String columns,
    required Future<Set<String>> Function(List<String> ids) likedOf,
  }) async {
    const limit = 60;
    // Two minutes of overlap, so a post saved just as we last looked is not missed.
    final since = DateTime.tryParse(syncedAt!)?.toUtc().subtract(const Duration(minutes: 2)).toIso8601String() ?? syncedAt!;
    final fresh = List<Map<String, dynamic>>.from(
      await query(columns).gt('updated_at', since).order('updated_at', ascending: true).limit(limit),
    );
    if (fresh.length == limit) return false;

    final freshIds = {for (final r in fresh) r['id'].toString()};
    final oldIds = [for (final p in posts) p['id'].toString()].where((id) => !freshIds.contains(id)).toList();
    final alive = <String, int>{};
    if (oldIds.isNotEmpty) {
      final rows = await query('id, like_count').inFilter('id', oldIds);
      for (final r in rows) {
        alive[r['id'].toString()] = (r['like_count'] as num?)?.toInt() ?? 0;
      }
    }

    final byId = <String, Map<String, dynamic>>{};
    for (final p in posts) {
      final id = p['id'].toString();
      if (alive.containsKey(id)) byId[id] = {...p, 'like_count': alive[id]};
    }
    for (final r in fresh) {
      byId[r['id'].toString()] = r;
    }
    if (fresh.isNotEmpty) {
      final nowLiked = await likedOf(freshIds.toList());
      liked = {...liked.where((id) => !freshIds.contains(id)), ...nowLiked};
    }
    posts = byId.values.toList()
      ..sort((a, b) => (b['created_at'] ?? '').toString().compareTo((a['created_at'] ?? '').toString()));
    syncedAt = _newest(fresh, syncedAt);
    return true;
  }

  /// Adds an older page (scrolling down) without changing the sync point.
  void appendOlder(List<Map<String, dynamic>> rows, Set<String> likedIds) {
    final have = {for (final p in posts) p['id'].toString()};
    posts.addAll(rows.where((r) => !have.contains(r['id'].toString())));
    liked.addAll(likedIds);
  }

  /// The created_at of the oldest post shown (for loading older pages).
  String? get oldest => posts.isEmpty ? null : posts.last['created_at']?.toString();

  static String? _newest(List<Map<String, dynamic>> rows, String? current) {
    var best = current;
    for (final r in rows) {
      final u = r['updated_at']?.toString();
      if (u != null && (best == null || u.compareTo(best) > 0)) best = u;
    }
    return best;
  }
}
