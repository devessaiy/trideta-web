import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/services/offline_queue.dart';

// 🚨 FIX: Restored the proper connection to the actual Staff Profile screen!
import 'add_staff_screen.dart';
import 'staff_profile_screen.dart';

class StaffDirectoryScreen extends StatefulWidget {
  const StaffDirectoryScreen({super.key});

  @override
  State<StaffDirectoryScreen> createState() => _StaffDirectoryScreenState();
}

class _StaffDirectoryScreenState extends State<StaffDirectoryScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  bool _isLoading = true;
  List<Map<String, dynamic>> _staffList = [];
  List<Map<String, dynamic>> _filteredList = [];

  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _fetchStaff();
    _searchCtrl.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged() => setState(_onSearchFilter);

  void _onSearchFilter() {
    final query = _searchCtrl.text.toLowerCase();
    {
      _filteredList = _staffList.where((s) {
        final name = (s['full_name'] ?? "").toString().toLowerCase();
        final role = (s['designation'] ?? "").toString().toLowerCase();
        return name.contains(query) || role.contains(query);
      }).toList();
    }
  }

  Future<void> _fetchStaff() async {
    final cacheKey = 'staff:list:${_supabase.auth.currentUser?.id}';
    // Show the last saved list at once; refresh quietly from the server.
    if (_staffList.isEmpty) {
      final c = await LocalCache.get(cacheKey);
      if (c is List && c.isNotEmpty && mounted && _staffList.isEmpty) {
        setState(() {
          _staffList = [for (final s in c) Map<String, dynamic>.from(s as Map)];
          _onSearchFilter();
          _isLoading = false;
        });
      }
    }
    final showing = _staffList.isNotEmpty;
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;

      final profile = await _supabase
          .from('profiles')
          .select('school_id')
          .eq('id', user.id)
          .single();
      final schoolId = profile['school_id'];

      final data = await _supabase
          .from('profiles')
          .select()
          .eq('school_id', schoolId)
          .neq('role', 'Admin')
          .order('full_name');

      if (mounted) {
        setState(() {
          _staffList = List<Map<String, dynamic>>.from(data);
          _onSearchFilter();
          _isLoading = false;
        });
      }
      await LocalCache.put(cacheKey, _staffList);
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        if (showing) return;
        showAuthErrorDialog(
          "We couldn't load the staff directory. Please check your connection and try again.",
        );
      }
    }
  }

  Future<void> _handleRefresh() async {
    await _fetchStaff();
  }

  Future<void> _openAdd() async {
    final result = await Navigator.push(context, MaterialPageRoute(builder: (_) => const AddStaffScreen()));
    if (result == true) {
      _fetchStaff();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = TD.dark(context);
    if (_isLoading) return const TLoading(title: "Staff");

    final roles = <String, int>{};
    for (final s in _filteredList) {
      final r = (s['role'] ?? 'teacher').toString().toLowerCase();
      roles[r] = (roles[r] ?? 0) + 1;
    }

    return TPage(
      title: "Staff",
      onRefresh: _handleRefresh,
      trailing: TRoundButton(icon: Icons.person_add_alt_1_rounded, tooltip: "Add staff", onTap: _openAdd),
      children: [
        TMaxWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              THero(
                color: TD.purple(isDark),
                label: "Team",
                value: "${_filteredList.length}",
                caption: roles.entries.map((e) => "${e.value} ${e.key}${e.value == 1 ? '' : 's'}").join(' · '),
                trailing: TChip(icon: Icons.badge_rounded, size: 44),
              ),
              TSearchField(controller: _searchCtrl, hint: "Search name or role"),
              const SizedBox(height: 4),
              TCard(
                color: TD.yellow(isDark),
                icon: Icons.person_add_alt_1_rounded,
                title: "Add a staff member",
                subtitle: "Teacher, bursar or principal",
                trailing: const TPill("Add"),
                onTap: _openAdd,
              ),
              if (_filteredList.isEmpty)
                const TEmpty(icon: Icons.groups_rounded, title: "No staff found")
              else
                const TLabel("Everyone"),
            ],
          ),
        ),
        // One row per ListView child: only rows on screen load photos.
        for (final row in TGroup.lazy(context, [for (final s in _filteredList) _buildStaffCard(s, isDark)]))
          TMaxWidth(child: row),
      ],
    );
  }

  Widget _buildStaffCard(Map<String, dynamic> staff, bool isDark) {
    final String id = staff['id'].toString();
    final String fullName = staff['full_name'] ?? "Unknown staff";
    final String designation = staff['designation'] ?? "Staff member";
    final String role = (staff['role'] ?? 'teacher').toString().toLowerCase();

    final TTone tone = switch (role) {
      'bursar' => TTone.success,
      'principal' => TTone.purple,
      'admin' => TTone.warning,
      _ => TTone.info,
    };

    return TRow(
      leading: Hero(
        tag: 'staff_avatar_$id',
        child: TAvatar(imageUrl: staff['passport_url'], name: fullName, size: 46),
      ),
      title: fullName,
      subtitle: designation,
      trailing: role.isEmpty ? null : TTag(role[0].toUpperCase() + role.substring(1), tone: tone),
      onTap: () async {
        final result = await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => StaffProfileScreen(staffData: staff)),
        );
        if (result == true) {
          _fetchStaff();
        }
      },
    );
  }
}
