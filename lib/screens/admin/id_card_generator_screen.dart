import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/utils/fetch_all.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

// 🚨 IMPORT: Properly pulling in the unified Roster/Search components!

import 'id_card_preview_screen.dart'; // 🚨 Ensure this points to your preview screen
import 'components/id_card_designs.dart';
import 'components/id_card_widget.dart';
import 'package:trideta_v2/utils/db_messages.dart';

class IdCardGeneratorScreen extends StatefulWidget {
  const IdCardGeneratorScreen({super.key});

  @override
  State<IdCardGeneratorScreen> createState() => _IdCardGeneratorScreenState();
}

class _IdCardGeneratorScreenState extends State<IdCardGeneratorScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  bool _isLoading = true;
  final bool _isGenerating = false;

  // 🚨 ID CARD SPECIFIC CONFIG
  String? _schoolId;
  String _schoolName = "Trideta School";
  String _schoolAddress = "Return to School Administration";
  String _schoolPhone = "";
  String _schoolEmail = "";
  String _brandColorHex = "#007ACC";
  String? _logoUrl;
  String _session = "";
  String _design = IdCardDesigns.classic;
  bool _hasDesignFeature = false;
  bool _isAdmin = false;

  // 🚨 UNIFIED SEARCH & ROSTER STATE (Ported directly from Student Management)
  String _searchQuery = "";
  Map<String, String> _formMasters = {};
  List<String> _officialClassOrder = [];
  List<Map<String, dynamic>> _allClassesData = [];
  List<dynamic> _students = [];
  List<dynamic> _allStudentsUnfiltered = [];

  String _selectedClassFilter = 'All Classes';
  String _selectedSort = 'First Name A-Z';
  List<String> _availableClasses = ['All Classes'];

  @override
  void initState() {
    super.initState();
    _initData();
  }

  // ============================================================================
  // 🚨 HYBRID LOGIC ENGINE: ID CONFIG + GLOBAL SEARCH (UNTOUCHED CORE)
  // ============================================================================
  Future<void> _initData() async {
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;

      final profile = await _supabase
          .from('profiles')
          .select('school_id, role')
          .eq('id', user.id)
          .single();
      _schoolId = profile['school_id'];
      _isAdmin = (profile['role'] ?? '').toString().toLowerCase() == 'admin';

      if (_schoolId != null) {
        // 1. Fetch ID Card Configuration
        final schoolData = await _supabase
            .from('schools')
            .select(
              'name, address, contact_phone, contact_email, brand_color, logo_url, current_session, id_card_design',
            )
            .eq('id', _schoolId!)
            .single();
        _logoUrl = schoolData['logo_url']?.toString();
        _session = schoolData['current_session']?.toString() ?? "";
        _design = IdCardDesigns.normalize(
          schoolData['id_card_design']?.toString(),
        );
        try {
          _hasDesignFeature =
              await _supabase.rpc(
                'school_has_feature',
                params: {
                  'p_school_id': _schoolId,
                  'p_feature': 'id_card_designs',
                },
              ) ==
              true;
        } catch (_) {
          _hasDesignFeature = false;
        }
        // A school that left Premium keeps printing the classic card.
        if (!_hasDesignFeature) _design = IdCardDesigns.classic;

        _schoolName = schoolData['name'] ?? "Trideta School";
        _schoolAddress =
            schoolData['address'] ?? "Return to School Administration";
        _schoolPhone = schoolData['contact_phone'] ?? "";
        _schoolEmail = schoolData['contact_email'] ?? "";
        _brandColorHex = schoolData['brand_color'] ?? "#007ACC";

        // 2. Fetch Classes & Order
        await _fetchClassesAndOrder();

        // 3. Fetch Form Masters (For the Roster UI)
        await _fetchFormMasters();

        // 4. Fetch All Students (For Global Search)
        await _fetchStudents();
      }
    } catch (e) {
      debugPrint("Failed to load init data: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _fetchClassesAndOrder() async {
    try {
      final classesResponse = await _supabase
          .from('classes')
          .select('id, name')
          .eq('school_id', _schoolId!)
          .order('list_order', ascending: true);

      _allClassesData = List<Map<String, dynamic>>.from(classesResponse);
      _officialClassOrder = _allClassesData
          .map((c) => c['name'].toString())
          .toList();
    } catch (e) {
      debugPrint("Failed to fetch classes: $e");
    }
  }

  Future<void> _fetchFormMasters() async {
    try {
      final assignments = await _supabase
          .from('staff_assignments')
          .select(
            'class_assigned, profiles!staff_assignments_staff_id_fkey (full_name)',
          )
          .eq('school_id', _schoolId!)
          .isFilter('subject_assigned', null);

      Map<String, String> masterMap = {};
      for (var assignment in assignments) {
        String classLevel = assignment['class_assigned']?.toString() ?? '';
        var profile = assignment['profiles'];
        if (classLevel.isNotEmpty && profile != null) {
          String masterName =
              profile['full_name']?.toString() ?? 'Unknown Staff';
          masterMap[classLevel] = masterName;
        }
      }

      if (mounted) setState(() => _formMasters = masterMap);
    } catch (e) {
      debugPrint("Failed to fetch form masters: $e");
    }
  }

  Future<void> _fetchStudents() async {
    if (!mounted) return;
    try {
      final response = await fetchAllRows(
        () => _supabase
          .from('students')
          .select(
            'id, first_name, last_name, admission_no, passport_url, class_level, created_at, gender',
          )
          .eq('school_id', _schoolId!),
      );

      final List<dynamic> loadedStudents = List.from(response);

      Set<String> classSet = {'All Classes'};
      classSet.addAll(_officialClassOrder);

      bool hasUnassigned = false;
      for (var s in loadedStudents) {
        final cl = s['class_level']?.toString();
        if (cl == null || cl.isEmpty || !_officialClassOrder.contains(cl)) {
          hasUnassigned = true;
        }
      }

      if (hasUnassigned) {
        classSet.add('Unassigned');
      }

      if (mounted) {
        setState(() {
          _allStudentsUnfiltered = loadedStudents;
          _availableClasses = classSet.toList();

          _availableClasses.sort((a, b) {
            if (a == 'All Classes') return -1;
            if (b == 'All Classes') return 1;
            if (a == 'Unassigned') return 1;
            if (b == 'Unassigned') return -1;
            int indexA = _officialClassOrder.indexOf(a);
            int indexB = _officialClassOrder.indexOf(b);
            if (indexA == -1 && indexB == -1) return a.compareTo(b);
            if (indexA == -1) return 1;
            if (indexB == -1) return -1;
            return indexA.compareTo(indexB);
          });

          if (!_availableClasses.contains(_selectedClassFilter)) {
            _selectedClassFilter = 'All Classes';
          }

          _filterAndSortStudents();
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("Failed to fetch students: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _filterAndSortStudents() {
    List<dynamic> filtered = List.from(_allStudentsUnfiltered);

    if (_searchQuery.isNotEmpty) {
      filtered = filtered.where((s) {
        final fName = s['first_name']?.toString().toLowerCase() ?? '';
        final lName = s['last_name']?.toString().toLowerCase() ?? '';
        final query = _searchQuery.toLowerCase();
        return fName.contains(query) || lName.contains(query);
      }).toList();
    }

    if (_selectedClassFilter != 'All Classes') {
      if (_selectedClassFilter == 'Unassigned') {
        filtered = filtered.where((s) {
          final cl = s['class_level']?.toString();
          return cl == null || cl.isEmpty || !_officialClassOrder.contains(cl);
        }).toList();
      } else {
        filtered = filtered
            .where((s) => s['class_level'] == _selectedClassFilter)
            .toList();
      }
    }

    filtered.sort((a, b) {
      switch (_selectedSort) {
        case 'First Name A-Z':
          return (a['first_name'] ?? '').compareTo(b['first_name'] ?? '');
        case 'First Name Z-A':
          return (b['first_name'] ?? '').compareTo(a['first_name'] ?? '');
        case 'Date Added (Newest)':
          DateTime dtA = a['created_at'] != null
              ? DateTime.parse(a['created_at'])
              : DateTime.now();
          DateTime dtB = b['created_at'] != null
              ? DateTime.parse(b['created_at'])
              : DateTime.now();
          return dtB.compareTo(dtA);
        case 'Date Added (Oldest)':
          DateTime dtA = a['created_at'] != null
              ? DateTime.parse(a['created_at'])
              : DateTime.now();
          DateTime dtB = b['created_at'] != null
              ? DateTime.parse(b['created_at'])
              : DateTime.now();
          return dtA.compareTo(dtB);
        default:
          return 0;
      }
    });

    setState(() {
      _students = filtered;
    });
  }

  // ============================================================================
  // 🚨 ID CARD GENERATION ROUTING (STRICTLY UNTOUCHED)
  // ============================================================================
  void _generateIndividualId(Map<String, dynamic> student) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => IdCardPreviewScreen(
          student: student,
          schoolName: _schoolName,
          schoolAddress: _schoolAddress,
          schoolPhone: _schoolPhone,
          schoolEmail: _schoolEmail,
          brandColorHex: _brandColorHex,
          design: _design,
          logoUrl: _logoUrl,
          session: _session,
        ),
      ),
    );
  }

  // ============================================================================
  // CARD DESIGN PICKER (Premium designs are checked again by the database)
  // ============================================================================
  Future<void> _saveDesign(String design) async {
    if (_schoolId == null || design == _design) return;
    try {
      await _supabase
          .from('schools')
          .update({'id_card_design': design})
          .eq('id', _schoolId!)
          .timeout(const Duration(seconds: 20));
      if (mounted) {
        setState(() => _design = design);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              "ID cards now use the ${IdCardDesigns.label(design)} design.",
            ),),
        );
      }
    } catch (e) {
      if (!mounted) return;
      showAuthErrorDialog(
        isPremiumRequired(e)
            ? '${friendlyDbMessage(e)} Contact Trideta to upgrade your plan.'
            : e is PostgrestException
            ? friendlyDbMessage(e)
            : "The design could not be saved. Check your connection and try again.",
      );
    }
  }

  void _showDesignPicker() {
    final sample = <String, dynamic>{
      'first_name': 'Amina',
      'last_name': 'Bello',
      'admission_no': 'ADM/0001',
      'class_level': _officialClassOrder.isNotEmpty
          ? _officialClassOrder.first
          : 'JSS 1',
    };
    showTSheet(
      context,
      builder: (ctx) {
        final d = TD.dark(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text("ID card design", style: TD.h(d, size: 20)),
            const SizedBox(height: 4),
            Text(
              !_isAdmin
                  ? "Only the school admin can change the design."
                  : _hasDesignFeature
                  ? "Every design has the attendance QR code on the back."
                  : "Confetti and Lanyard Badge come with the Premium and Enterprise plans. Contact Trideta to upgrade.",
              style: TD.u(d, size: 13.5),
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 300,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [for (final id in IdCardDesigns.all) _designOption(ctx, id, sample, TD.ink(d))],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _designOption(BuildContext ctx, String id, Map<String, dynamic> sample, Color primary) {
    final d = TD.dark(ctx);
    final selected = id == _design;
    final locked = IdCardDesigns.isPremium(id) && !_hasDesignFeature;
    final enabled = _isAdmin && !locked;
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: Material(
        color: selected ? TD.mint(d) : TD.bg(d),
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: enabled
              ? () {
                  Navigator.pop(ctx);
                  _saveDesign(id);
                }
              : null,
          child: Container(
            width: 250,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Center(
                    child: Opacity(
                      opacity: locked ? 0.45 : 1,
                      child: FittedBox(
                        child: TridetaIdCard(
                          student: sample,
                          schoolName: _schoolName,
                          schoolAddress: _schoolAddress,
                          schoolPhone: _schoolPhone,
                          schoolEmail: _schoolEmail,
                          brandColorHex: _brandColorHex,
                          design: id,
                          logoUrl: _logoUrl,
                          session: _session,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(IdCardDesigns.label(id), style: TD.t(d).copyWith(fontSize: 14.5)),
                    if (locked) const TTag("Premium", tone: TTone.warning),
                    if (selected) const TTag("In use", tone: TTone.success),
                  ],
                ),
                const SizedBox(height: 2),
                Text(IdCardDesigns.description(id), maxLines: 2, overflow: TextOverflow.ellipsis, style: TD.u(d, size: 12)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  final TextEditingController _searchCtl = TextEditingController();

  static const _sorts = ['First Name A-Z', 'First Name Z-A', 'Date Added (Newest)', 'Date Added (Oldest)'];

  @override
  Widget build(BuildContext context) {
    final bool isDark = TD.dark(context);
    if (_isLoading) return const TLoading(title: "ID cards");

    final List<String> classesToShow = List.from(_officialClassOrder);
    final int unassignedCount = _allStudentsUnfiltered.where((s) {
      final cl = s['class_level']?.toString();
      return cl == null || cl.isEmpty || !_officialClassOrder.contains(cl);
    }).length;
    if (unassignedCount > 0 && !classesToShow.contains('Unassigned')) classesToShow.add('Unassigned');

    final bool showingClasses = _selectedClassFilter == 'All Classes' && _searchQuery.isEmpty;

    return TPage(
      title: "ID cards",
      trailing: TRoundButton(
        icon: Icons.palette_outlined,
        tooltip: "Card design: ${IdCardDesigns.label(_design)}",
        onTap: _showDesignPicker,
      ),
      children: [
        TMaxWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TCard(
                color: TD.purple(isDark),
                icon: Icons.palette_outlined,
                title: "Design · ${IdCardDesigns.label(_design)}",
                subtitle: "Tap to see or change the card design",
                trailing: const TPill("Change"),
                onTap: _showDesignPicker,
              ),
              Row(
                children: [
                  Expanded(
                    child: TSearchField(
                      controller: _searchCtl,
                      hint: "Search every student",
                      onChanged: (val) {
                        setState(() => _searchQuery = val);
                        _filterAndSortStudents();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  PopupMenuButton<String>(
                    tooltip: "Sort",
                    onSelected: (v) {
                      setState(() => _selectedSort = v);
                      _filterAndSortStudents();
                    },
                    itemBuilder: (_) => [
                      for (final s in _sorts) CheckedPopupMenuItem(value: s, checked: s == _selectedSort, child: Text(s)),
                    ],
                    child: const IgnorePointer(child: TRoundButton(icon: Icons.sort_rounded)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TChoiceRow(
                options: _availableClasses,
                selected: _selectedClassFilter,
                onSelected: (v) {
                  setState(() => _selectedClassFilter = v);
                  _filterAndSortStudents();
                },
              ),
              const SizedBox(height: 6),
              if (showingClasses) ...[
                const TLabel("Pick a class"),
                for (int i = 0; i < classesToShow.length; i++)
                  Builder(builder: (_) {
                    final className = classesToShow[i];
                    final int count = className == 'Unassigned'
                        ? unassignedCount
                        : _allStudentsUnfiltered.where((s) => s['class_level'] == className).length;
                    return TCard(
                      color: TD.pastel(i, isDark),
                      icon: Icons.groups_rounded,
                      title: className,
                      subtitle: _formMasters[className] ?? 'No class teacher',
                      trailing: TPill("$count"),
                      onTap: () {
                        _searchCtl.clear();
                        setState(() {
                          _selectedClassFilter = className;
                          _searchQuery = "";
                        });
                        _filterAndSortStudents();
                      },
                    );
                  }),
              ] else ...[
                TLabel(_searchQuery.isNotEmpty ? "Results · ${_students.length}" : "$_selectedClassFilter · ${_students.length}"),
                if (_students.isEmpty)
                  TEmpty(icon: Icons.search_off_rounded, title: _searchQuery.isEmpty ? "No students in this class" : "No students found")
                else
                  TGroup(
                    children: [
                      for (final student in _students)
                        TRow(
                          leading: TAvatar(
                            imageUrl: student['passport_url'],
                            name: "${student['first_name']} ${student['last_name']}",
                            size: 44,
                          ),
                          title: "${student['first_name']} ${student['last_name']}",
                          subtitle: _searchQuery.isNotEmpty
                              ? "${student['class_level']} · ${student['admission_no'] ?? 'No ID'}"
                              : "${student['admission_no'] ?? 'No ID'}",
                          trailing: TPill(
                            "Card",
                            small: true,
                            leading: const Icon(Icons.badge_rounded, size: 15),
                            onTap: _isGenerating ? null : () => _generateIndividualId(student),
                          ),
                          onTap: _isGenerating ? null : () => _generateIndividualId(student),
                        ),
                    ],
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
