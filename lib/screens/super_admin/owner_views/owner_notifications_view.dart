import 'package:trideta_v2/theme/t.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';
import 'package:trideta_v2/widgets/trideta_ui_kit.dart';
import 'package:trideta_v2/screens/super_admin/owner_views/school_master_details_screen.dart';

class OwnerNotificationsView extends StatefulWidget {
  const OwnerNotificationsView({super.key});

  @override
  State<OwnerNotificationsView> createState() => _OwnerNotificationsViewState();
}

class _OwnerNotificationsViewState extends State<OwnerNotificationsView> {
  final _supabase = Supabase.instance.client;

  String _typeFilter = "all";
  List<Map<String, dynamic>> _notifications = [];
  bool _isLoading = true;
  bool _hasError = false;

  static const Map<String, String> _typeLabels = {
    'new_school': 'New Schools',
    'new_student': 'New Students',
    'new_parent': 'New Parents',
    'subscription_expiring_soon': 'Expiring Soon',
    'subscription_expired': 'Expired',
  };

  @override
  void initState() {
    super.initState();
    _fetchNotifications();
  }

  Future<void> _fetchNotifications() async {
    if (mounted) setState(() => _isLoading = true);
    try {
      final data = await _supabase
          .from('admin_notifications')
          .select()
          .order('created_at', ascending: false)
          .limit(200);

      if (mounted) {
        setState(() {
          _notifications = List<Map<String, dynamic>>.from(data);
          _hasError = false;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("Notifications Fetch Error: $e");
      if (mounted) setState(() { _hasError = true; _isLoading = false; });
    }
  }

  List<Map<String, dynamic>> get _filtered {
    if (_typeFilter == 'all') return _notifications;
    return _notifications.where((n) => n['type'] == _typeFilter).toList();
  }

  int get _unreadCount => _notifications.where((n) => n['is_read'] != true).length;

  Future<void> _markAsRead(Map<String, dynamic> notification) async {
    if (notification['is_read'] == true) return;
    setState(() => notification['is_read'] = true); // optimistic
    try {
      await _supabase.from('admin_notifications').update({'is_read': true}).eq('id', notification['id']);
    } catch (e) {
      debugPrint("Mark read failed: $e");
      if (mounted) setState(() => notification['is_read'] = false);
    }
  }

  Future<void> _markAllAsRead() async {
    final unreadIds = _notifications.where((n) => n['is_read'] != true).map((n) => n['id']).toList();
    if (unreadIds.isEmpty) return;

    setState(() {
      for (var n in _notifications) {
        n['is_read'] = true;
      }
    });
    try {
      await _supabase.from('admin_notifications').update({'is_read': true}).inFilter('id', unreadIds);
    } catch (e) {
      debugPrint("Mark all read failed: $e");
      _fetchNotifications();
    }
  }

  // ===========================================================================
  // 🖼️ UI ONLY — presentation below. Loading, filtering and mark-as-read
  // above are unchanged.
  // ===========================================================================
  @override
  Widget build(BuildContext context) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color primaryColor = Theme.of(context).primaryColor;

    final filtered = _filtered;

    return Scaffold(
      backgroundColor: PUi.bg(isDark),
      body: PBackdrop(
        accent: primaryColor,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final double side = constraints.maxWidth >= 900 ? 40 : 20;
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: Column(
                    children: [
                      // ─── TOP BAR ───
                      Padding(
                        padding: EdgeInsets.fromLTRB(side - 8, 8, side, 0),
                        child: Row(
                          children: [
                            IconButton(
                              onPressed: () => Navigator.maybePop(context),
                              style: IconButton.styleFrom(
                                backgroundColor: PUi.surface(isDark),
                                side: BorderSide(color: PUi.border(isDark)),
                                minimumSize: const Size(44, 44),
                              ),
                              icon: Icon(
                                Icons.arrow_back_rounded,
                                color: PUi.ink(isDark),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                "Notifications",
                                style: PUi.title(isDark, size: 26),
                              ),
                            ),
                            if (_unreadCount > 0)
                              TextButton(
                                onPressed: _markAllAsRead,
                                style: TextButton.styleFrom(
                                  shape: const StadiumBorder(),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 10,
                                  ),
                                ),
                                child: Text(
                                  "Mark all read",
                                  style: TextStyle(
                                    color: primaryColor,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // ─── TYPE FILTERS ───
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: side),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(),
                          child: Row(
                            children: [
                              _buildFilterChip("All", "all", isDark, primaryColor),
                              ..._typeLabels.entries.map(
                                (e) => _buildFilterChip(
                                  e.value,
                                  e.key,
                                  isDark,
                                  primaryColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      Expanded(
                        child: _isLoading && _notifications.isEmpty
                            ? Center(child: TridetaLoader(color: primaryColor))
                            : _hasError && _notifications.isEmpty
                            ? Center(
                                child: PEmptyState(
                                  title: "Failed to load notifications.",
                                  message: "Pull down to try again.",
                                  accent: primaryColor,
                                ),
                              )
                            : RefreshIndicator(
                                onRefresh: _fetchNotifications,
                                color: primaryColor,
                                child: filtered.isEmpty
                                    ? ListView(
                                        physics:
                                            const AlwaysScrollableScrollPhysics(),
                                        children: [
                                          SizedBox(
                                            height:
                                                MediaQuery.of(
                                                  context,
                                                ).size.height *
                                                0.5,
                                            child: Center(
                                              child: PEmptyState(
                                                title: "No notifications here.",
                                                accent: primaryColor,
                                              ),
                                            ),
                                          ),
                                        ],
                                      )
                                    : ListView.builder(
                                        physics:
                                            const AlwaysScrollableScrollPhysics(),
                                        padding: EdgeInsets.fromLTRB(
                                          side,
                                          4,
                                          side,
                                          40,
                                        ),
                                        itemCount: filtered.length,
                                        itemBuilder: (context, index) =>
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                bottom: 12,
                                              ),
                                              child: _buildNotificationTile(
                                                filtered[index],
                                                isDark,
                                              ),
                                            ),
                                      ),
                              ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildNotificationTile(
    Map<String, dynamic> notification,
    bool isDark,
  ) {
    final type = notification['type'] as String;
    final isUnread = notification['is_read'] != true;
    final date = DateTime.parse(notification['created_at']).toLocal();

    IconData icon;
    Color color;
    switch (type) {
      case 'new_school':
        icon = Icons.domain_add_rounded;
        color = Colors.blue;
        break;
      case 'new_student':
        icon = Icons.person_add_alt_1_rounded;
        color = Colors.green;
        break;
      case 'new_parent':
        icon = Icons.family_restroom_rounded;
        color = Colors.purple;
        break;
      case 'subscription_expiring_soon':
        icon = Icons.timer_rounded;
        color = TD.warning(false);
        break;
      case 'subscription_expired':
        icon = Icons.error_rounded;
        color = Colors.red;
        break;
      default:
        icon = Icons.notifications_rounded;
        color = Colors.grey;
    }

    return PCard(
      radius: 26,
      padding: const EdgeInsets.all(16),
      color: isUnread ? PUi.tint(color, isDark, 0.04) : null,
      borderColor: isUnread ? color.withValues(alpha: 0.3) : null,
      onTap: () {
        _markAsRead(notification);
        if (notification['school_id'] != null) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => SchoolMasterDetailsScreen(
                school: {'id': notification['school_id']},
              ),
            ),
          );
        }
      },
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              PIconBadge(icon: icon, color: color, size: 46, iconSize: 22),
              if (isUnread)
                Positioned(
                  right: -1,
                  top: -1,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(color: PUi.surface(isDark), width: 2),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  notification['title'] ?? '',
                  style: TextStyle(
                    fontWeight: isUnread ? FontWeight.w800 : FontWeight.w600,
                    fontSize: 14.5,
                    color: PUi.ink(isDark),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  notification['body'] ?? '',
                  style: TextStyle(
                    fontSize: 13,
                    color: PUi.muted(isDark),
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  DateFormat('MMM dd, yyyy • hh:mm a').format(date),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: PUi.muted(isDark).withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(
    String label,
    String value,
    bool isDark,
    Color primaryColor,
  ) {
    bool isSelected = _typeFilter == value;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: GestureDetector(
        onTap: () => setState(() => _typeFilter = value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          decoration: BoxDecoration(
            color: isSelected ? primaryColor : PUi.surface(isDark),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(
              color: isSelected ? primaryColor : PUi.border(isDark),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: isSelected ? Colors.white : PUi.muted(isDark),
              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}
