import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/services/read_through.dart';
import 'package:trideta_v2/services/offline_queue.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

class TeacherAlertsScreen extends StatefulWidget {
  const TeacherAlertsScreen({super.key});

  @override
  State<TeacherAlertsScreen> createState() => _TeacherAlertsScreenState();
}

class _TeacherAlertsScreenState extends State<TeacherAlertsScreen> {
  final _supabase = Supabase.instance.client;

  List<Map<String, dynamic>> _alerts = [];
  Map<String, dynamic>? _selectedAlert;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchAlerts();
  }

  Future<void> _fetchAlerts() async {
    final cacheKey = 'alerts:teacher:${_supabase.auth.currentUser?.id}';
    // Show the saved list at once; the server copy replaces it quietly.
    if (_alerts.isEmpty) {
      final c = await LocalCache.get(cacheKey);
      if (c is List && c.isNotEmpty && mounted) {
        setState(() {
          _alerts = [for (final a in c) Map<String, dynamic>.from(a as Map)];
          _selectedAlert ??= _alerts[0];
          _isLoading = false;
        });
      }
    }
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;

      final profile = await readThrough(
        'a851cdd3|profiles|${user.id}',
        () async => await _supabase
          .from('profiles')
          .select('school_id')
          .eq('id', user.id)
          .single(),
        fresh: const Duration(minutes: 10),
      );

      // 🚨 MAINTAINED STRICT LOGIC: Only Teacher-relevant alerts
      final allowedAlertTypes = ['school_website', 'general', 'teacher_alert'];

      // 🚨 Added JOIN for school data to get Brand Color & Logos for the UI
      final alertsData = await readThrough(
        'e38530ae|alerts|${profile['school_id']}|$allowedAlertTypes',
        () async => await _supabase
          .from('alerts')
          .select('*, schools(id, name, logo_url, brand_color)')
          .eq('school_id', profile['school_id'])
          .filter('type', 'in', allowedAlertTypes)
          .order('created_at', ascending: false),
      );

      // 🚨 Safe Read-Receipt Check (For the Unread Badge Integration)
      List<String> fetchedAlertIds = (alertsData as List)
          .map((a) => a['id'].toString())
          .toList();
      Set<String> readAlertIds = {};

      if (fetchedAlertIds.isNotEmpty) {
        final readsData = await readThrough(
        '169a3b11|alert_reads|${user.id}|$fetchedAlertIds',
        () async => await _supabase
            .from('alert_reads')
            .select('alert_id')
            .eq('user_id', user.id)
            .filter('alert_id', 'in', fetchedAlertIds),
      );

        readAlertIds = (readsData as List)
            .map((r) => r['alert_id'].toString())
            .toSet();
      }

      final fresh = List<Map<String, dynamic>>.from(alertsData).map((alert) {
        alert['is_read'] = readAlertIds.contains(alert['id'].toString());
        return alert;
      }).toList();

      if (mounted) {
        setState(() {
          final keepId = _selectedAlert?['id']?.toString();
          _alerts = fresh;
          _selectedAlert = fresh.isEmpty
              ? null
              : fresh.firstWhere((a) => a['id'].toString() == keepId, orElse: () => fresh[0]);
          _isLoading = false;
        });
      }
      await LocalCache.put(cacheKey, fresh);
    } catch (e) {
      debugPrint("Failed to load teacher alerts: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // 🚨 Triggers when a teacher clicks an alert to read it
  Future<void> _markAsRead(Map<String, dynamic> alert, bool isMobile) async {
    final user = _supabase.auth.currentUser;
    if (user == null) return;

    setState(() {
      _selectedAlert = alert;
      int index = _alerts.indexWhere((a) => a['id'] == alert['id']);
      if (index != -1) _alerts[index]['is_read'] = true;
    });

    try {
      await _supabase.from('alert_reads').upsert({
        'alert_id': alert['id'],
        'user_id': user.id,
      });
    } catch (e) {
      debugPrint("Background read-receipt sync failed: $e");
    }

    if (isMobile && mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => MobileTeacherAlertDetailScreen(alert: alert),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    if (_isLoading) return const TLoading(title: "Announcements");

    return LayoutBuilder(
      builder: (context, constraints) {
        final bool isMobile = constraints.maxWidth < 900;
        final int unread = _alerts.where((a) => !(a['is_read'] ?? false)).length;

        final Widget inboxList = SizedBox(
          width: isMobile ? double.infinity : 400,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 120),
            children: [
              Text("Announcements", style: TD.h(d, size: 30)),
              const SizedBox(height: 4),
              Text(unread == 0 ? "You're all caught up." : "$unread unread", style: TD.u(d, size: 13.5)),
              const SizedBox(height: 16),
              if (_alerts.isEmpty)
                const TEmpty(icon: Icons.mark_email_read_outlined, title: "Nothing new", message: "Announcements from your school will show here.")
              else
                for (final alert in _alerts) _alertTile(alert, d, isMobile),
            ],
          ),
        );

        if (isMobile) return Scaffold(body: SafeArea(child: inboxList));

        return Scaffold(
          body: SafeArea(
            child: Row(
              children: [
                inboxList,
                Expanded(
                  child: _selectedAlert == null
                      ? const TEmpty(icon: Icons.mark_email_unread_outlined, title: "Pick an announcement to read")
                      : buildDetailPane(_selectedAlert!, TD.ink(d), d),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  static (IconData, Color Function(bool), TTone, String) _kind(Map<String, dynamic> alert) {
    final type = (alert['type'] ?? '').toString().toLowerCase();
    if (type.contains('urgent')) return (Icons.warning_rounded, TD.red, TTone.danger, "Urgent");
    if (type.contains('teacher')) return (Icons.school_rounded, TD.purple, TTone.purple, "Teachers");
    return (Icons.notifications_rounded, TD.blue, TTone.info, "School");
  }

  Widget _alertTile(Map<String, dynamic> alert, bool d, bool isMobile) {
    final bool isSelected = !isMobile && _selectedAlert?['id'] == alert['id'];
    final bool isUnread = !(alert['is_read'] ?? false);
    final (icon, bg, _, _) = _kind(alert);
    final created = DateTime.tryParse(alert['created_at']?.toString() ?? '');

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: isSelected ? TD.chip(d) : TD.card(d),
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => _markAsRead(alert, isMobile),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TChip(icon: icon, background: isUnread ? bg(d) : TD.chip(d), color: isUnread ? TD.ink(d) : TD.muted(d)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              alert['title'] ?? 'Notice',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontWeight: isUnread ? FontWeight.w800 : FontWeight.w600, fontSize: 15, color: TD.ink(d)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (created != null) Text(DateFormat('d MMM').format(created), style: TD.u(d, size: 11.5)),
                          if (isUnread) ...[const SizedBox(width: 6), TDot(TD.info(d))],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        alert['message'] ?? '',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, height: 1.35, color: isUnread ? TD.ink(d) : TD.muted(d)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Reading pane, shared with the mobile reading screen.
  static Widget buildDetailPane(Map<String, dynamic> alert, Color primaryColor, bool isDark) {
    final d = isDark;
    final (icon, bg, tone, label) = _kind(alert);
    final created = DateTime.tryParse(alert['created_at']?.toString() ?? '');
    final school = alert['schools'] as Map?;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
      children: [
        TMaxWidth(
          maxWidth: 720,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(color: bg(d), borderRadius: BorderRadius.circular(28)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        TTag(label, tone: tone, icon: icon),
                        const Spacer(),
                        if (created != null) Text(DateFormat('d MMM yyyy · h:mm a').format(created), style: TextStyle(fontSize: 12, color: TD.ink(d))),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(alert['title'] ?? 'Notice', style: TD.h(d, size: 24)),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        TAvatar(imageUrl: school?['logo_url'], name: school?['name']?.toString() ?? 'School', size: 36),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text("From", style: TextStyle(fontSize: 11.5, color: TD.ink(d).withValues(alpha: 0.7))),
                              Text(
                                school?['name']?.toString() ?? 'School administration',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: TD.ink(d)),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(color: TD.card(d), borderRadius: BorderRadius.circular(28)),
                child: SelectableText(alert['message'] ?? '', style: TextStyle(fontSize: 15.5, height: 1.7, color: TD.ink(d))),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ─── MOBILE READING VIEW ───
class MobileTeacherAlertDetailScreen extends StatelessWidget {
  final Map<String, dynamic> alert;
  const MobileTeacherAlertDetailScreen({super.key, required this.alert});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const Padding(padding: EdgeInsets.fromLTRB(20, 8, 20, 6), child: THeader(title: "Announcement")),
            Expanded(child: _TeacherAlertsScreenState.buildDetailPane(alert, TD.ink(d), d)),
          ],
        ),
      ),
    );
  }
}
