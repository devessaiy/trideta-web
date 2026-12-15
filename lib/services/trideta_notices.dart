import 'package:supabase_flutter/supabase_flutter.dart';

/// A notice from Trideta (the super admin) to every user of the app.
/// Stored in `trideta_notices`; the database only returns notices inside
/// their active window to normal users.
class TridetaNotice {
  final String id;
  final String title;
  final String body;
  final bool major;
  final String? actionNeeded;
  final String? whatToExpect;
  final String? linkLabel;
  final String? linkUrl;
  final DateTime activeFrom;
  final DateTime? activeTo;
  final DateTime createdAt;

  const TridetaNotice({
    required this.id,
    required this.title,
    required this.body,
    this.major = false,
    this.actionNeeded,
    this.whatToExpect,
    this.linkLabel,
    this.linkUrl,
    required this.activeFrom,
    this.activeTo,
    required this.createdAt,
  });

  static String? _text(dynamic v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }

  factory TridetaNotice.fromMap(Map<String, dynamic> m) {
    final from = DateTime.tryParse(m['active_from']?.toString() ?? '')?.toLocal() ?? DateTime.now();
    return TridetaNotice(
      id: m['id'].toString(),
      title: m['title']?.toString() ?? '',
      body: m['body']?.toString() ?? '',
      major: m['severity'] == 'major',
      actionNeeded: _text(m['action_needed']),
      whatToExpect: _text(m['what_to_expect']),
      linkLabel: _text(m['link_label']),
      linkUrl: _text(m['link_url']),
      activeFrom: from,
      activeTo: DateTime.tryParse(m['active_to']?.toString() ?? '')?.toLocal(),
      createdAt: DateTime.tryParse(m['created_at']?.toString() ?? '')?.toLocal() ?? from,
    );
  }

  /// A link the app may open: https only (the database enforces this too).
  Uri? get link {
    final u = linkUrl == null ? null : Uri.tryParse(linkUrl!);
    return (u != null && u.scheme == 'https' && u.host.isNotEmpty) ? u : null;
  }

  bool isActiveAt(DateTime t) => !activeFrom.isAfter(t) && (activeTo == null || activeTo!.isAfter(t));

  /// "Live", "Scheduled" or "Ended" (owner screen).
  String statusAt(DateTime t) => activeFrom.isAfter(t)
      ? 'Scheduled'
      : (activeTo != null && !activeTo!.isAfter(t))
          ? 'Ended'
          : 'Live';
}

/// Active notices plus which ones this user has closed.
class NoticeFeed {
  final List<TridetaNotice> notices;
  final Set<String> dismissed;
  const NoticeFeed(this.notices, this.dismissed);

  static const empty = NoticeFeed([], {});

  /// Newest first; major notices before minor ones.
  List<TridetaNotice> get undismissed => notices.where((n) => !dismissed.contains(n.id)).toList();

  /// What the admin carousel shows: the top unread notice, else the newest.
  TridetaNotice? get headline {
    final open = undismissed;
    if (open.isNotEmpty) return open.first;
    return notices.isEmpty ? null : notices.first;
  }
}

/// Reads and dismisses Trideta notices. Results are kept for a few minutes so
/// every home screen does not ask the server again.
class TridetaNotices {
  TridetaNotices._();

  static NoticeFeed? _cache;
  static DateTime? _cachedAt;
  static String? _cachedFor;

  static SupabaseClient get _db => Supabase.instance.client;

  static List<TridetaNotice> sort(Iterable<TridetaNotice> list, DateTime now) {
    final out = list.where((n) => n.isActiveAt(now)).toList()
      ..sort((a, b) {
        if (a.major != b.major) return a.major ? -1 : 1;
        return b.activeFrom.compareTo(a.activeFrom);
      });
    return out;
  }

  static Future<NoticeFeed> load({bool refresh = false}) async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return NoticeFeed.empty;
    final fresh = _cachedAt != null && DateTime.now().difference(_cachedAt!) < const Duration(minutes: 5);
    if (!refresh && fresh && _cachedFor == uid && _cache != null) return _cache!;
    try {
      final rows = await _db
          .from('trideta_notices')
          .select('id, title, body, severity, action_needed, what_to_expect, link_label, link_url, active_from, active_to, created_at')
          .lte('active_from', DateTime.now().toUtc().toIso8601String())
          .order('active_from', ascending: false)
          .limit(20);
      final notices = sort([for (final r in rows) TridetaNotice.fromMap(Map<String, dynamic>.from(r))], DateTime.now());
      Set<String> dismissed = {};
      if (notices.isNotEmpty) {
        final d = await _db
            .from('trideta_notice_dismissals')
            .select('notice_id')
            .eq('user_id', uid)
            .inFilter('notice_id', [for (final n in notices) n.id]);
        dismissed = {for (final r in d) r['notice_id'].toString()};
      }
      _cache = NoticeFeed(notices, dismissed);
      _cachedAt = DateTime.now();
      _cachedFor = uid;
      return _cache!;
    } catch (_) {
      // Older database without the table, or offline: show nothing.
      return _cachedFor == uid ? (_cache ?? NoticeFeed.empty) : NoticeFeed.empty;
    }
  }

  static Future<void> dismiss(String noticeId) async {
    final c = _cache;
    if (c != null) _cache = NoticeFeed(c.notices, {...c.dismissed, noticeId});
    try {
      await _db.from('trideta_notice_dismissals').upsert(
        {'notice_id': noticeId, 'user_id': _db.auth.currentUser!.id},
        onConflict: 'notice_id,user_id',
        ignoreDuplicates: true,
      );
    } catch (_) {
      // Stays closed on this phone until the app restarts; retried next time.
    }
  }

  /// Super admin: every notice, newest first.
  static Future<List<TridetaNotice>> all() async {
    final rows = await _db.from('trideta_notices').select().order('active_from', ascending: false).limit(200);
    return [for (final r in rows) TridetaNotice.fromMap(Map<String, dynamic>.from(r))];
  }

  static Future<void> save(Map<String, dynamic> row, {String? id}) async {
    if (id == null) {
      await _db.from('trideta_notices').insert(row);
    } else {
      await _db.from('trideta_notices').update(row).eq('id', id);
    }
    _cachedAt = null;
  }

  static Future<void> delete(String id) async {
    await _db.from('trideta_notices').delete().eq('id', id);
    _cachedAt = null;
  }

  /// Super admin: how many people closed a notice.
  static Future<int> dismissCount(String id) async {
    final r = await _db.from('trideta_notice_dismissals').select('notice_id').eq('notice_id', id).count(CountOption.exact);
    return r.count;
  }
}
