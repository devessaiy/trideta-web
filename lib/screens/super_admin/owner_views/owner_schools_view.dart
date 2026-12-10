import 'package:trideta_v2/theme/t.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';
import 'package:trideta_v2/widgets/trideta_ui_kit.dart';
import 'package:trideta_v2/screens/super_admin/owner_views/school_master_details_screen.dart';
import 'package:trideta_v2/screens/super_admin/owner_views/school_verification_review_screen.dart';

class OwnerSchoolsManagementView extends StatefulWidget {
  const OwnerSchoolsManagementView({super.key});

  @override
  State<OwnerSchoolsManagementView> createState() => _OwnerSchoolsManagementViewState();
}

class _OwnerSchoolsManagementViewState extends State<OwnerSchoolsManagementView> {
  final _supabase = Supabase.instance.client;

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = "";
  String _selectedFilter = "all"; // all | active | paused_payment | terminated | free_granted
  String _sortBy = "recent"; // recent | name | expiry

  static const int _pageSize = 20;
  int _currentPage = 0;

  List<Map<String, dynamic>> _allSchools = [];
  bool _isLoading = true;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _fetchSchools();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchSchools() async {
    if (mounted && !_isLoading) setState(() => _isLoading = true);
    try {
      final data = await _supabase.from('schools').select('*').order('created_at', ascending: false);

      if (mounted) {
        setState(() {
          _allSchools = List<Map<String, dynamic>>.from(data);
          _hasError = false;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("Schools Fetch Error: $e");
      if (mounted) setState(() { _hasError = true; _isLoading = false; });
    }
  }

  /// Schools that sent (or still owe) their verification photo.
  int get _waitingCount => _allSchools
      .where((s) => s['verification_status'] != null && s['verification_status'] != 'approved')
      .length;

  List<Map<String, dynamic>> get _filteredSchools {
    List<Map<String, dynamic>> list = List.from(_allSchools);

    if (_searchQuery.isNotEmpty) {
      list = list.where((s) {
        final name = (s['name'] ?? '').toString().toLowerCase();
        final acronym = (s['acronym'] ?? '').toString().toLowerCase();
        return name.contains(_searchQuery) || acronym.contains(_searchQuery);
      }).toList();
    }

    if (_selectedFilter == 'free_granted') {
      list = list.where((s) => s['is_free_granted'] == true).toList();
    } else if (_selectedFilter != 'all') {
      list = list.where((s) => (s['subscription_status'] ?? 'active') == _selectedFilter).toList();
    }

    if (_sortBy == 'name') {
      list.sort((a, b) => (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString()));
    } else if (_sortBy == 'expiry') {
      list.sort((a, b) {
        final ea = a['subscription_expiry_date'];
        final eb = b['subscription_expiry_date'];
        if (ea == null && eb == null) return 0;
        if (ea == null) return 1;
        if (eb == null) return -1;
        return ea.toString().compareTo(eb.toString());
      });
    }
    // 'recent' is already the default order from the query

    return list;
  }

  // ===========================================================================
  // 🖼️ UI ONLY — presentation below. Loading, search, filter, sort and paging
  // above are unchanged.
  // ===========================================================================
  @override
  Widget build(BuildContext context) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color primaryColor = Theme.of(context).primaryColor;

    final filtered = _filteredSchools;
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
                                "Client Schools",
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

                      // ─── SCHOOLS WAITING FOR VERIFICATION ───
                      if (_waitingCount > 0)
                        Padding(
                          padding: EdgeInsets.fromLTRB(side, 0, side, 14),
                          child: Material(
                            color: TD.warning(false).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(18),
                            child: ListTile(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                              leading: Icon(Icons.verified_user_outlined, color: TD.warning(false)),
                              title: Text(
                                "$_waitingCount school${_waitingCount == 1 ? '' : 's'} waiting for verification",
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                              subtitle: const Text("Review the live photo, then approve or reject."),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => const SchoolVerificationReviewScreen()),
                                );
                                _fetchSchools();
                              },
                            ),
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
                              hintText: "Search school name or acronym...",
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

                      // ─── FILTERS + SORT ───
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: side),
                        child: Row(
                          children: [
                            Expanded(
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                physics: const BouncingScrollPhysics(),
                                child: Row(
                                  children: [
                                    _buildFilterChip(
                                      "All",
                                      "all",
                                      Colors.blue,
                                      isDark,
                                    ),
                                    _buildFilterChip(
                                      "Active",
                                      "active",
                                      Colors.green,
                                      isDark,
                                    ),
                                    _buildFilterChip(
                                      "Paused",
                                      "paused_payment",
                                      TD.warning(false),
                                      isDark,
                                    ),
                                    _buildFilterChip(
                                      "Terminated",
                                      "terminated",
                                      Colors.red,
                                      isDark,
                                    ),
                                    _buildFilterChip(
                                      "Free/Granted",
                                      "free_granted",
                                      Colors.teal,
                                      isDark,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            PopupMenuButton<String>(
                              tooltip: "Sort",
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                              ),
                              icon: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: PUi.tint(primaryColor, isDark, 0.12),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.sort_rounded,
                                  color: primaryColor,
                                  size: 20,
                                ),
                              ),
                              initialValue: _sortBy,
                              onSelected: (v) => setState(() {
                                _sortBy = v;
                                _currentPage = 0;
                              }),
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'recent',
                                  child: Text('Most Recent'),
                                ),
                                PopupMenuItem(
                                  value: 'name',
                                  child: Text('Name (A-Z)'),
                                ),
                                PopupMenuItem(
                                  value: 'expiry',
                                  child: Text('Expiry Date'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // ─── LIST ───
                      Expanded(
                        child: _isLoading && _allSchools.isEmpty
                            ? Center(child: TridetaLoader(color: primaryColor))
                            : _hasError && _allSchools.isEmpty
                            ? Center(
                                child: PEmptyState(
                                  title: "Failed to load schools.",
                                  message: "Pull down to try again.",
                                  accent: primaryColor,
                                ),
                              )
                            : RefreshIndicator(
                                onRefresh: _fetchSchools,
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
                                                0.45,
                                            child: Center(
                                              child: PEmptyState(
                                                title:
                                                    "No schools match this filter.",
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
                                          child: _buildSchoolTile(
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

  Widget _buildSchoolTile(Map<String, dynamic> school, bool isDark) {
    final status = school['subscription_status'] ?? 'active';
    final isFreeGranted = school['is_free_granted'] == true;
    final tier = (school['subscription_tier'] ?? 'tier_1').toString();

    final bool isActive = status == 'active';
    final bool isPaused = status == 'paused_payment';
    final bool isTerminated = status == 'terminated';

    Color statusColor = isActive
        ? Colors.green
        : (isPaused ? TD.warning(false) : Colors.red);
    String displayStatus = isActive
        ? "ACTIVE"
        : (isPaused ? "PAUSED" : "TERMINATED");

    String? expiryLabel;
    if (isActive &&
        !isFreeGranted &&
        tier != 'tier_1' &&
        school['subscription_expiry_date'] != null) {
      final expiry = DateTime.tryParse(school['subscription_expiry_date']);
      if (expiry != null) {
        final daysLeft = expiry.difference(DateTime.now()).inDays;
        if (daysLeft <= 14) {
          expiryLabel = daysLeft < 0
              ? "Expired"
              : (daysLeft == 0 ? "Expires today" : "${daysLeft}d left");
        }
      }
    }

    return PCard(
      radius: 26,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      onTap: () {
        Navigator.of(context)
            .push(
              MaterialPageRoute(
                builder: (_) => SchoolMasterDetailsScreen(school: school),
              ),
            )
            .then((_) => _fetchSchools());
      },
      child: Row(
        children: [
          PIconBadge(
            icon: isActive
                ? Icons.verified_rounded
                : (isPaused
                      ? Icons.pause_circle_filled_rounded
                      : Icons.block_rounded),
            color: statusColor,
            size: 52,
            iconSize: 26,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  school['name'] ?? 'Unnamed School',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15.5,
                    color: isTerminated
                        ? PUi.muted(isDark)
                        : PUi.ink(isDark),
                    decoration: isTerminated
                        ? TextDecoration.lineThrough
                        : null,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      "${school['acronym'] ?? ''} • $displayStatus",
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: statusColor,
                      ),
                    ),
                    PPill(text: tier.toUpperCase(), color: Colors.blueGrey),
                    if (isFreeGranted)
                      const PPill(text: "FREE", color: Colors.teal),
                    if (expiryLabel != null)
                      PPill(text: expiryLabel, color: TD.warning(false)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.chevron_right_rounded, color: PUi.muted(isDark)),
        ],
      ),
    );
  }

  Widget _buildFilterChip(
    String label,
    String value,
    Color color,
    bool isDark,
  ) {
    bool isSelected = _selectedFilter == value;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: GestureDetector(
        onTap: () => setState(() {
          _selectedFilter = value;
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
