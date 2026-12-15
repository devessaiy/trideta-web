import 'dart:async';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/screens/admin/student_admission_screen.dart';
import 'package:trideta_v2/screens/admin/id_card_generator_screen.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/utils/fetch_all.dart';
import 'package:trideta_v2/services/offline_queue.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// 🚨 IMPORT: Properly pulls in all separated UI components!
import 'components/student_list_card.dart';

class StudentManagementScreen extends StatefulWidget {
  const StudentManagementScreen({super.key});

  @override
  State<StudentManagementScreen> createState() =>
      _StudentManagementScreenState();
}

class _StudentManagementScreenState extends State<StudentManagementScreen> {
  final _supabase = Supabase.instance.client;

  String? _schoolId;
  String _searchQuery = "";

  Map<String, String> _formMasters = {};
  List<String> _officialClassOrder = [];
  List<Map<String, dynamic>> _allClassesData = [];

  bool _isLoading = true;
  List<dynamic> _students = [];
  List<dynamic> _allStudentsUnfiltered = [];

  String _selectedClassFilter = 'All Classes';
  String _selectedSort = 'First Name A-Z';
  List<String> _availableClasses = ['All Classes'];

  bool _isSelecting = false;
  final Set<String> _selectedStudentIds = {};

  // ignore: unused_field
  String _userEmail = "Admin";
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _searchDebounce;

  void _runSearch(String val) {
    _searchDebounce?.cancel();
    if (!mounted || val == _searchQuery) return;
    setState(() => _searchQuery = val);
    _filterAndSortStudents();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _fetchSchoolId();
  }

  String get _cacheKey => 'students:list:${_supabase.auth.currentUser?.id}';

  /// Shows the last saved list at once; the server copy replaces it quietly.
  Future<void> _showSavedList() async {
    final c = await LocalCache.get(_cacheKey);
    if (c is! Map || !mounted || _allStudentsUnfiltered.isNotEmpty) return;
    _schoolId ??= c['schoolId']?.toString();
    _allClassesData = [
      for (final x in (c['classes'] as List? ?? const [])) Map<String, dynamic>.from(x as Map),
    ];
    _officialClassOrder = _allClassesData.map((x) => x['name'].toString()).toList();
    _formMasters = Map<String, String>.from(c['formMasters'] as Map? ?? const {});
    _applyStudents(List<dynamic>.from(c['students'] as List? ?? const []));
  }

  Future<void> _fetchSchoolId() async {
    await _showSavedList();
    try {
      final user = _supabase.auth.currentUser;
      if (user != null) {
        _userEmail = user.email ?? "Admin";
        final profile = await _supabase
            .from('profiles')
            .select('school_id')
            .eq('id', user.id)
            .single();
        _schoolId = profile['school_id'];
        if (_schoolId != null) {
          await Future.wait([_fetchClassesAndOrder(), _fetchFormMasters()]);
          _fetchStudents();
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        if (_allStudentsUnfiltered.isEmpty) _showError("Failed to verify school ID.");
      }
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
      debugPrint("Failed to fetch official class order: $e");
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
    final showing = _allStudentsUnfiltered.isNotEmpty;
    if (!showing) setState(() => _isLoading = true);
    try {
      final response = await fetchAllRows(
        () => _supabase
          .from('students')
          .select('*')
          .eq('school_id', _schoolId!),
      );
      final List<dynamic> loadedStudents = List.from(response);
      _applyStudents(loadedStudents);
      await LocalCache.put(_cacheKey, {
        'schoolId': _schoolId,
        'classes': _allClassesData,
        'formMasters': _formMasters,
        'students': loadedStudents,
      });
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        if (!showing) _showError("Failed to fetch students. Please try again.");
      }
    }
  }

  void _applyStudents(List<dynamic> loadedStudents) {
    {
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
      _selectedStudentIds.removeWhere(
        (id) => !_students.any((student) => student['id'] == id),
      );
      if (_selectedStudentIds.isEmpty) _isSelecting = false;
    });
  }

  void _toggleSelection(String studentId) {
    setState(() {
      if (_selectedStudentIds.contains(studentId)) {
        _selectedStudentIds.remove(studentId);
      } else {
        _selectedStudentIds.add(studentId);
      }
      _isSelecting = _selectedStudentIds.isNotEmpty;
    });
  }

  void _selectAll() {
    setState(() {
      if (_selectedStudentIds.length == _students.length) {
        _selectedStudentIds.clear();
        _isSelecting = false;
      } else {
        _selectedStudentIds.addAll(_students.map((s) => s['id'] as String));
        _isSelecting = true;
      }
    });
  }

  void _showPromotionDialog() {
    String? selectedTargetClass;
    bool isProcessing = false;
    String confirmText = "";

    List<String> validTargetClasses = List.from(_officialClassOrder);
    validTargetClasses.addAll(["Graduated", "Withdrawn", "Expelled"]);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final d = TD.dark(context);
            return TDialog(
              icon: Icons.move_up_rounded,
              title: "Reassign ${_selectedStudentIds.length} students",
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TCard(
                    color: TD.yellow(d),
                    margin: EdgeInsets.zero,
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      "Moving a student makes them a member of the new class. "
                      "They inherit everything, just like a newly admitted student.",
                      style: TextStyle(fontSize: 13.5, height: 1.4, color: TD.ink(d)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    decoration: const InputDecoration(labelText: "Target class / status"),
                    initialValue: selectedTargetClass,
                    isExpanded: true,
                    items: validTargetClasses
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (val) => setDialogState(() => selectedTargetClass = val),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    onChanged: (val) => setDialogState(() => confirmText = val),
                    textCapitalization: TextCapitalization.characters,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: "Type CONFIRM to continue"),
                  ),
                ],
              ),
              actions: [
                Expanded(
                  child: TButton(
                    "Cancel",
                    secondary: true,
                    height: 52,
                    onPressed: isProcessing ? null : () => Navigator.pop(ctx),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TButton(
                    "Reassign",
                    height: 52,
                    loading: isProcessing,
                    onPressed: (selectedTargetClass == null || confirmText != "CONFIRM")
                        ? null
                        : () async {
                            setDialogState(() => isProcessing = true);
                            try {
                              String? newClassId;
                              if (selectedTargetClass != "Graduated" &&
                                  selectedTargetClass != "Withdrawn" &&
                                  selectedTargetClass != "Expelled") {
                                var targetClassMap = _allClassesData.firstWhere(
                                  (c) => c['name'] == selectedTargetClass,
                                  orElse: () => {},
                                );
                                newClassId = targetClassMap['id'];
                              }

                              Map<String, dynamic> updatePayload = {
                                'class_level': selectedTargetClass,
                              };
                              if (newClassId != null) {
                                updatePayload['class_id'] = newClassId;
                              }

                              for (String studentId in _selectedStudentIds) {
                                await _supabase
                                    .from('students')
                                    .update(updatePayload)
                                    .eq('id', studentId);
                              }

                              if (context.mounted) {
                                Navigator.pop(ctx);
                                _showSuccess(
                                  "${_selectedStudentIds.length} students reassigned to $selectedTargetClass",
                                );
                                setState(() {
                                  _selectedStudentIds.clear();
                                  _isSelecting = false;
                                });
                                _fetchStudents();
                              }
                            } catch (e) {
                              if (context.mounted) {
                                setDialogState(() => isProcessing = false);
                                _showError("Failed to reassign students: $e");
                              }
                            }
                          },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showError(String msg) => showTSnack(context, msg, error: true);

  void _showSuccess(String msg) => showTSnack(context, msg);

  // ===========================================================================
  // UI — presentation only. Loading, filtering, sorting and reassigning above.
  // ===========================================================================

  void _openClass(String className) {
    setState(() {
      _selectedClassFilter = className;
      _searchQuery = "";
      _searchCtrl.clear();
      _isSelecting = false;
      _selectedStudentIds.clear();
    });
    _filterAndSortStudents();
  }

  void _backToClasses() {
    setState(() {
      _selectedClassFilter = 'All Classes';
      _searchQuery = "";
      _searchCtrl.clear();
      _isSelecting = false;
      _selectedStudentIds.clear();
    });
    _filterAndSortStudents();
  }

  Widget _quickTile(bool d, IconData icon, String title, String sub, Color bg, VoidCallback onTap) {
    return Expanded(
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(TD.rCard),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TChip(icon: icon, size: 44),
                const SizedBox(height: 14),
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TD.t(d)),
                const SizedBox(height: 2),
                Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TD.u(d, size: 12.5)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverview(bool d, int total, int male, int female) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        THero(
          label: "Enrolled",
          value: "$total",
          caption: "$male boys · $female girls",
          trailing: const TPill("Active", leading: TDot(TD.accent)),
        ),
        const SizedBox(height: 4),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _quickTile(
                d,
                Icons.person_add_rounded,
                "Admit student",
                "Enrol a new student",
                TD.yellow(d),
                () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const StudentAdmissionScreen()),
                ).then((_) => _fetchStudents()),
              ),
              const SizedBox(width: 10),
              _quickTile(
                d,
                Icons.badge_rounded,
                "ID cards",
                "Make student ID cards",
                TD.blue(d),
                () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const IdCardGeneratorScreen()),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildClassCard(bool d, int i, String className, int count, String formMaster) {
    return TCard(
      color: TD.pastel(i, d),
      icon: className == 'Unassigned' ? Icons.help_outline_rounded : Icons.groups_rounded,
      title: className,
      subtitle: formMaster,
      trailing: TPill("$count", small: false),
      onTap: () => _openClass(className),
    );
  }

  Widget _buildSortButton(bool d) {
    const sorts = [
      'First Name A-Z',
      'First Name Z-A',
      'Date Added (Newest)',
      'Date Added (Oldest)',
    ];
    return PopupMenuButton<String>(
      tooltip: "Sort",
      initialValue: _selectedSort,
      onSelected: (v) {
        setState(() => _selectedSort = v);
        _filterAndSortStudents();
      },
      itemBuilder: (_) => [
        for (final s in sorts) PopupMenuItem(value: s, child: Text(s)),
      ],
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(color: TD.card(d), shape: BoxShape.circle),
        child: Icon(Icons.sort_rounded, color: TD.ink(d), size: 22),
      ),
    );
  }

  List<Widget> _buildStudentList(bool d) {
    if (_students.isEmpty) {
      return [
        TEmpty(
          icon: Icons.search_off_rounded,
          title: _searchQuery.isEmpty ? "No students in this class" : "No students found",
          message: _searchQuery.isEmpty ? null : "Try another name.",
        ),
      ];
    }
    return TGroup.lazy(
      context,
      [
        for (final s in _students)
          StudentListCard(
            key: ValueKey(s['id']),
            student: s,
            isDark: d,
            primaryColor: TD.ink(d),
            isSelected: _selectedStudentIds.contains(s['id']),
            isSelecting: _isSelecting,
            onToggleSelection: _toggleSelection,
            onRefresh: _fetchStudents,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final bool isDesktop = MediaQuery.of(context).size.width > 800;

    final int totalStudents = _allStudentsUnfiltered.length;
    final int maleCount = _allStudentsUnfiltered
        .where((s) => s['gender']?.toString().toLowerCase() == 'male')
        .length;
    final int femaleCount = _allStudentsUnfiltered
        .where((s) => s['gender']?.toString().toLowerCase() == 'female')
        .length;

    final List<String> classesToShow = List.from(_officialClassOrder);
    final int unassignedCount = _allStudentsUnfiltered.where((s) {
      final cl = s['class_level']?.toString();
      return cl == null || cl.isEmpty || !_officialClassOrder.contains(cl);
    }).length;
    if (unassignedCount > 0 && !classesToShow.contains('Unassigned')) {
      classesToShow.add('Unassigned');
    }

    final bool inClass = _selectedClassFilter != 'All Classes';
    final bool showClasses = !inClass && _searchQuery.isEmpty;

    final List<Widget> actions = [
      if (_selectedStudentIds.isNotEmpty)
        TRoundButton(
          icon: Icons.move_up_rounded,
          background: TD.ink(d),
          color: TD.onInk(d),
          tooltip: "Reassign",
          onTap: _showPromotionDialog,
        ),
      if (_isSelecting) ...[
        const SizedBox(width: 8),
        TRoundButton(icon: Icons.select_all_rounded, tooltip: "Select all", onTap: _selectAll),
        const SizedBox(width: 8),
        TRoundButton(
          icon: Icons.close_rounded,
          tooltip: "Cancel",
          onTap: () => setState(() {
            _selectedStudentIds.clear();
            _isSelecting = false;
          }),
        ),
      ],
      if (!_isSelecting && inClass) ...[
        TRoundButton(
          icon: Icons.checklist_rounded,
          tooltip: "Select students",
          onTap: () => setState(() => _isSelecting = true),
        ),
        const SizedBox(width: 8),
        _buildSortButton(d),
      ],
    ];

    final List<Widget> children = [];
    if (inClass) {
      children.addAll([
        Row(
          children: [
            TRoundButton(icon: Icons.arrow_back_rounded, tooltip: "All classes", onTap: _backToClasses),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_selectedClassFilter, maxLines: 1, overflow: TextOverflow.ellipsis, style: TD.h(d, size: 22)),
                  Text(
                    "${_students.length} students · ${_formMasters[_selectedClassFilter] ?? 'No form master'}",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TD.u(d, size: 13),
                  ),
                ],
              ),
            ),
            ...actions,
          ],
        ),
        const SizedBox(height: 14),
        TChoiceRow(
          options: classesToShow,
          selected: _selectedClassFilter,
          onSelected: _openClass,
        ),
        const SizedBox(height: 12),
      ]);
    } else {
      children.add(
        TPageTitle(
          "Students",
          subtitle: "Admissions, classes and records",
          trailing: actions.isEmpty ? null : Row(mainAxisSize: MainAxisSize.min, children: actions),
        ),
      );
    }

    children.add(
      TSearchField(
        controller: _searchCtrl,
        hint: inClass ? "Search $_selectedClassFilter" : "Search all students",
        // Filters once typing stops (or on the keyboard's Search button),
        // not on every letter, so long lists stay smooth.
        onChanged: (val) {
          _searchDebounce?.cancel();
          _searchDebounce = Timer(const Duration(milliseconds: 400), () => _runSearch(val));
        },
        onSubmitted: _runSearch,
        onClear: _searchQuery.isEmpty
            ? null
            : () {
                _searchDebounce?.cancel();
                _searchCtrl.clear();
                setState(() => _searchQuery = "");
                _filterAndSortStudents();
              },
      ),
    );

    if (_isLoading) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 60),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2.6, color: TD.ink(d))),
        ),
      );
    } else if (showClasses) {
      children.add(const SizedBox(height: 16));
      children.add(_buildOverview(d, totalStudents, maleCount, femaleCount));
      children.add(const TLabel("Classes"));
      for (var i = 0; i < classesToShow.length; i++) {
        final c = classesToShow[i];
        final count = c == 'Unassigned'
            ? unassignedCount
            : _allStudentsUnfiltered.where((s) => s['class_level'] == c).length;
        children.add(_buildClassCard(d, i, c, count, _formMasters[c] ?? 'No form master'));
      }
      if (classesToShow.isEmpty) {
        children.add(
          const TEmpty(
            icon: Icons.class_rounded,
            title: "No classes yet",
            message: "Add classes in School Configuration first.",
          ),
        );
      }
    } else {
      if (!inClass) children.add(TLabel("Results (${_students.length})"));
      if (inClass) children.add(const SizedBox(height: 4));
      children.addAll(_buildStudentList(d));
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _fetchStudents,
          // One child per row: only the students on screen are built, so only
          // their photos are asked for.
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            padding: EdgeInsets.fromLTRB(isDesktop ? 32 : 20, 8, isDesktop ? 32 : 20, 120),
            itemCount: children.length,
            itemBuilder: (context, i) => TMaxWidth(maxWidth: 820, child: children[i]),
          ),
        ),
      ),
    );
  }
}
