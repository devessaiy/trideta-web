import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';
import 'package:trideta_v2/widgets/trideta_ui_kit.dart';

class OwnerProfilesManagementView extends StatefulWidget {
  const OwnerProfilesManagementView({super.key});

  @override
  State<OwnerProfilesManagementView> createState() => _OwnerProfilesManagementViewState();
}

class _OwnerProfilesManagementViewState extends State<OwnerProfilesManagementView> {
  final _supabase = Supabase.instance.client;

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = "";
  String _roleFilter = "all";
  String _statusFilter = "all"; // all | active | suspended

  static const int _pageSize = 20;
  int _currentPage = 0;

  List<Map<String, dynamic>> _profiles = [];
  Map<String, String> _schoolNames = {};
  bool _isLoading = true;
  bool _hasError = false;
  String? _actioningProfileId;

  @override
  void initState() {
    super.initState();
    _fetchProfiles();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchProfiles() async {
    if (mounted) setState(() => _isLoading = true);
    try {
      final data = await _supabase.from('profiles').select().order('created_at', ascending: false);
      final schoolsData = await _supabase.from('schools').select('id, name');

      final nameMap = <String, String>{for (var s in schoolsData) s['id'].toString(): s['name'] ?? 'Unknown School'};

      if (mounted) {
        setState(() {
          _profiles = List<Map<String, dynamic>>.from(data);
          _schoolNames = nameMap;
          _hasError = false;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("Profiles Fetch Error: $e");
      if (mounted) setState(() { _hasError = true; _isLoading = false; });
    }
  }

  List<String> get _availableRoles {
    final roles = _profiles.map((p) => (p['role'] ?? '').toString()).where((r) => r.isNotEmpty).toSet().toList();
    roles.sort();
    return roles;
  }

  List<Map<String, dynamic>> get _filteredProfiles {
    List<Map<String, dynamic>> list = List.from(_profiles);

    if (_searchQuery.isNotEmpty) {
      list = list.where((p) {
        final name = (p['full_name'] ?? '').toString().toLowerCase();
        final email = (p['email'] ?? '').toString().toLowerCase();
        return name.contains(_searchQuery) || email.contains(_searchQuery);
      }).toList();
    }

    if (_roleFilter != 'all') {
      list = list.where((p) => (p['role'] ?? '').toString() == _roleFilter).toList();
    }

    if (_statusFilter == 'active') {
      list = list.where((p) => p['is_suspended'] != true).toList();
    } else if (_statusFilter == 'suspended') {
      list = list.where((p) => p['is_suspended'] == true).toList();
    }

    return list;
  }

  Future<void> _confirmAndToggleSuspend(Map<String, dynamic> profile) async {
    final isSuspended = profile['is_suspended'] == true;
    final name = profile['full_name'] ?? 'this user';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(isSuspended ? "Restore $name?" : "Suspend $name?"),
        content: Text(
          isSuspended
              ? "This will restore their access to log in and use the app normally."
              : "This will immediately block them from logging in. Their data is preserved.",
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: isSuspended ? Colors.green : Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isSuspended ? "Restore" : "Suspend"),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _actioningProfileId = profile['id'].toString());
    try {
      await _supabase.from('profiles').update({'is_suspended': !isSuspended}).eq('id', profile['id']);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(isSuspended ? "$name restored" : "$name suspended"), backgroundColor: Colors.green),
        );
      }
      await _fetchProfiles();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Failed: $e"), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _actioningProfileId = null);
    }
  }

  // ===========================================================================
  // 🖼️ UI ONLY — presentation below. Loading, filters and the suspend /
  // restore flow above are unchanged.
  // ===========================================================================
  @override
  Widget build(BuildContext context) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color primaryColor = Theme.of(context).primaryColor;

    final filtered = _filteredProfiles;
    final totalPages = (filtered.length / _pageSize).ceil().clamp(1, 999999);
    final pageStart = _currentPage * _pageSize;
    final pageItems = filtered.skip(pageStart).take(_pageSize).toList();

    return Container(
      color: PUi.bg(isDark),
      child: PBackdrop(
        accent: primaryColor,
        child: SafeArea(
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final double side = constraints.maxWidth >= 900 ? 40 : 20;
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: EdgeInsets.fromLTRB(side + 4, 28, side, 18),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                "Global Directory",
                                style: PUi.title(isDark, size: 30),
                              ),
                            ),
                            PPill(
                              text: "${filtered.length} SHOWN",
                              color: primaryColor,
                            ),
                          ],
                        ),
                      ),

                      // ─── SEARCH ───
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: side),
                        child: Container(
                          decoration: BoxDecoration(
                            color: PUi.surface(isDark),
                            borderRadius: BorderRadius.circular(30),
                            border: Border.all(color: PUi.border(isDark)),
                          ),
                          child: TextField(
                            controller: _searchController,
                            onChanged: (value) => setState(() {
                              _searchQuery = value.toLowerCase();
                              _currentPage = 0;
                            }),
                            style: TextStyle(
                              fontSize: 14.5,
                              color: PUi.ink(isDark),
                            ),
                            decoration: InputDecoration(
                              hintText: "Search name or email...",
                              hintStyle: TextStyle(color: PUi.muted(isDark)),
                              prefixIcon: Icon(
                                Icons.search_rounded,
                                color: PUi.muted(isDark),
                              ),
                              suffixIcon: _searchQuery.isNotEmpty
                                  ? IconButton(
                                      icon: Icon(
                                        Icons.clear_rounded,
                                        color: PUi.muted(isDark),
                                      ),
                                      onPressed: () {
                                        _searchController.clear();
                                        setState(() {
                                          _searchQuery = "";
                                          _currentPage = 0;
                                        });
                                      },
                                    )
                                  : null,
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 16,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // ─── ROLE FILTERS ───
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: side),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(),
                          child: Row(
                            children: [
                              _buildChip(
                                "All Roles",
                                "all",
                                Colors.indigo,
                                isDark,
                                isRole: true,
                              ),
                              ..._availableRoles.map(
                                (r) => _buildChip(
                                  r.toUpperCase(),
                                  r,
                                  Colors.indigo,
                                  isDark,
                                  isRole: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // ─── STATUS FILTERS ───
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: side),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(),
                          child: Row(
                            children: [
                              _buildChip(
                                "All Status",
                                "all",
                                Colors.blueGrey,
                                isDark,
                                isRole: false,
                              ),
                              _buildChip(
                                "Active",
                                "active",
                                Colors.green,
                                isDark,
                                isRole: false,
                              ),
                              _buildChip(
                                "Suspended",
                                "suspended",
                                Colors.red,
                                isDark,
                                isRole: false,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // ─── LIST ───
                      Expanded(
                        child: _isLoading && _profiles.isEmpty
                            ? Center(child: TridetaLoader(color: primaryColor))
                            : _hasError && _profiles.isEmpty
                            ? Center(
                                child: PEmptyState(
                                  title: "Failed to load profiles.",
                                  message: "Pull down to try again.",
                                  accent: primaryColor,
                                ),
                              )
                            : RefreshIndicator(
                                onRefresh: _fetchProfiles,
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
                                                0.4,
                                            child: Center(
                                              child: PEmptyState(
                                                title:
                                                    "No profiles match this filter.",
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
                                          totalPages > 1 ? 12 : 110,
                                        ),
                                        itemCount: pageItems.length,
                                        itemBuilder: (context, index) => Padding(
                                          padding: const EdgeInsets.only(
                                            bottom: 12,
                                          ),
                                          child: _buildProfileTile(
                                            pageItems[index],
                                            isDark,
                                          ),
                                        ),
                                      ),
                              ),
                      ),

                      // ─── PAGER ───
                      if (totalPages > 1)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 100),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                style: IconButton.styleFrom(
                                  backgroundColor: PUi.surface(isDark),
                                  side: BorderSide(color: PUi.border(isDark)),
                                ),
                                icon: Icon(
                                  Icons.chevron_left_rounded,
                                  color: PUi.ink(isDark),
                                ),
                                onPressed: _currentPage > 0
                                    ? () => setState(() => _currentPage--)
                                    : null,
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                ),
                                child: Text(
                                  "Page ${_currentPage + 1} of $totalPages",
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: PUi.ink(isDark),
                                    fontSize: 13.5,
                                  ),
                                ),
                              ),
                              IconButton(
                                style: IconButton.styleFrom(
                                  backgroundColor: PUi.surface(isDark),
                                  side: BorderSide(color: PUi.border(isDark)),
                                ),
                                icon: Icon(
                                  Icons.chevron_right_rounded,
                                  color: PUi.ink(isDark),
                                ),
                                onPressed: _currentPage < totalPages - 1
                                    ? () => setState(() => _currentPage++)
                                    : null,
                              ),
                            ],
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

  Widget _buildProfileTile(Map<String, dynamic> profile, bool isDark) {
    final isSuspended = profile['is_suspended'] == true;
    final schoolId = profile['school_id']?.toString();
    final schoolName = schoolId != null
        ? (_schoolNames[schoolId] ?? 'Unknown School')
        : null;
    final isActioning = _actioningProfileId == profile['id'].toString();
    final String passport = profile['passport_url']?.toString() ?? '';
    final String fullName = (profile['full_name'] ?? 'No Name').toString();
    final Color accent = Theme.of(context).primaryColor;

    return PCard(
      radius: 26,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Row(
        children: [
          PAvatar(
            initial: fullName.isNotEmpty ? fullName[0].toUpperCase() : '?',
            imageUrl: passport,
            radius: 24,
            ringColor: isSuspended ? Colors.redAccent : accent,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fullName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15.5,
                    color: isSuspended ? PUi.muted(isDark) : PUi.ink(isDark),
                    decoration: isSuspended ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  "${(profile['role'] ?? '').toString().toUpperCase()} • ${profile['email'] ?? ''}",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: PUi.muted(isDark),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    PPill(
                      text: schoolName ?? 'No School',
                      color: schoolName == null
                          ? Colors.blueGrey
                          : Colors.indigo,
                    ),
                    if (isSuspended)
                      const PPill(text: "SUSPENDED", color: Colors.red),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          isActioning
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : IconButton(
                  tooltip: isSuspended ? "Restore" : "Suspend",
                  style: IconButton.styleFrom(
                    backgroundColor: PUi.tint(
                      isSuspended ? Colors.green : Colors.red,
                      isDark,
                      0.1,
                    ),
                    minimumSize: const Size(46, 46),
                  ),
                  icon: Icon(
                    isSuspended ? Icons.restore_rounded : Icons.block_rounded,
                    color: isSuspended ? Colors.green : Colors.red,
                  ),
                  onPressed: () => _confirmAndToggleSuspend(profile),
                ),
        ],
      ),
    );
  }

  Widget _buildChip(
    String label,
    String value,
    Color color,
    bool isDark, {
    required bool isRole,
  }) {
    bool isSelected = isRole ? _roleFilter == value : _statusFilter == value;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: GestureDetector(
        onTap: () => setState(() {
          if (isRole) {
            _roleFilter = value;
          } else {
            _statusFilter = value;
          }
          _currentPage = 0;
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          decoration: BoxDecoration(
            color: isSelected ? color : PUi.surface(isDark),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(
              color: isSelected ? color : PUi.border(isDark),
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
