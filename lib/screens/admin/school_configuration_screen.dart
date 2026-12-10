import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

// 🚨 IMPORT: Points to the separated UI components
import '../school_configuration_widgets.dart';
import 'result_method_screen.dart';
import 'package:trideta_v2/services/read_through.dart';

class SchoolConfigurationScreen extends StatefulWidget {
  const SchoolConfigurationScreen({super.key});

  @override
  State<SchoolConfigurationScreen> createState() =>
      _SchoolConfigurationScreenState();
}

class _SchoolConfigurationScreenState extends State<SchoolConfigurationScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isOffDaysExpanded =
      false; // 🚨 UI STATE: Collapsed by default for more space
  String? _schoolId;

  // --- RELATIONAL STATE DATA ---
  List<Map<String, dynamic>> _classes = [];
  List<Map<String, dynamic>> _classSubjects = [];

  final List<String> _deletedClassIds = [];
  final List<String> _deletedSubjectIds = [];

  final Map<String, String> _renamedClasses = {};

  // Calendar Operating Days State
  List<String> _selectedOffDays = ['Saturday', 'Sunday'];
  final List<String> _daysOfWeek = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  // --- INPUT CONTROLLERS ---
  final _classController = TextEditingController();
  final _subjectController = TextEditingController();
  String? _selectedClassName;
  String _subjectType = 'Compulsory';

  @override
  void initState() {
    super.initState();
    _fetchRelationalConfig();
  }

  // ===========================================================================
  // 🚨 LOGIC ENGINE: STRICTLY UNTOUCHED
  // ===========================================================================
  Future<void> _fetchRelationalConfig() async {
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;

      final profile = await _supabase
          .from('profiles')
          .select('school_id')
          .eq('id', user.id)
          .single();
      _schoolId = profile['school_id'];

      final school = await _supabase
          .from('schools')
          .select('active_classes, class_subjects, off_days')
          .eq('id', _schoolId!)
          .single();

      final classesData = await _supabase
          .from('classes')
          .select('id, name, list_order, promotion_criteria')
          .eq('school_id', _schoolId!)
          .order('list_order', ascending: true);

      final subjectsData = await _supabase
          .from('class_subjects')
          .select()
          .eq('school_id', _schoolId!);

      if (mounted) {
        setState(() {
          if (school['off_days'] != null) {
            _selectedOffDays = List<String>.from(school['off_days']);
          }

          _classes = List<Map<String, dynamic>>.from(classesData).map((c) {
            return {
              'id': c['id'],
              'name': c['name'],
              'promotion_criteria':
                  c['promotion_criteria'] ??
                  {'pass_mark': 40, 'core_subjects': []},
              'list_order': c['list_order'],
            };
          }).toList();

          _classSubjects = List<Map<String, dynamic>>.from(subjectsData);

          var activeClassesRaw = school['active_classes'];
          if (activeClassesRaw != null && activeClassesRaw.toString() != '[]') {
            try {
              List<dynamic> jsonClasses = activeClassesRaw is String
                  ? jsonDecode(activeClassesRaw)
                  : activeClassesRaw;
              for (var jc in jsonClasses) {
                String cName = jc.toString().trim().toUpperCase();
                if (cName.isNotEmpty &&
                    !_classes.any(
                      (c) => c['name'].toString().toUpperCase() == cName,
                    )) {
                  _classes.add({
                    'id': null,
                    'name': cName,
                    'promotion_criteria': {
                      'pass_mark': 40,
                      'core_subjects': [],
                    },
                    'list_order': _classes.length,
                  });
                }
              }
            } catch (e) {
              debugPrint("JSON Decode Error (Classes): $e");
            }
          }

          var classSubjectsRaw = school['class_subjects'];
          if (classSubjectsRaw != null && classSubjectsRaw.toString() != '{}') {
            try {
              Map<String, dynamic> jsonSubjects = classSubjectsRaw is String
                  ? jsonDecode(classSubjectsRaw)
                  : classSubjectsRaw;
              jsonSubjects.forEach((className, typeMap) {
                if (typeMap is Map) {
                  typeMap.forEach((type, subs) {
                    if (subs is List) {
                      for (var sub in subs) {
                        String sName = sub.toString().trim().toUpperCase();
                        String cName = className
                            .toString()
                            .trim()
                            .toUpperCase();
                        String cleanType =
                            type.toString().toLowerCase() == 'optional'
                            ? 'Elective'
                            : type.toString();

                        bool exists = _classSubjects.any(
                          (s) =>
                              s['class_name'].toString().toUpperCase() ==
                                  cName &&
                              s['subject_name'].toString().toUpperCase() ==
                                  sName,
                        );

                        if (!exists && sName.isNotEmpty) {
                          _classSubjects.add({
                            'id': null,
                            'class_name': cName,
                            'subject_name': sName,
                            'type': cleanType,
                          });
                        }
                      }
                    }
                  });
                }
              });
            } catch (e) {
              debugPrint("JSON Decode Error (Subjects): $e");
            }
          }

          if (_classes.isNotEmpty) {
            if (_selectedClassName == null ||
                !_classes.any((c) => c['name'] == _selectedClassName)) {
              _selectedClassName = _classes.first['name'];
            }
          }
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog(
          "Failed to load configuration. Please check connection.",
        );
      }
    }
  }

  Future<void> _saveConfig() async {
    setState(() => _isSaving = true);
    try {
      bool hasDeleteConflicts = false;

      // Safe Loop for Classes
      if (_deletedClassIds.isNotEmpty) {
        for (String id in _deletedClassIds) {
          try {
            await _supabase.from('classes').delete().eq('id', id);
          } catch (e) {
            hasDeleteConflicts = true;
          }
        }
      }

      // 🚨 THE FIX: "Zero-is-Null" Engine for Subjects
      if (_deletedSubjectIds.isNotEmpty) {
        for (String id in _deletedSubjectIds) {
          try {
            // 1. Fetch all scores tied to this subject
            final scoresData = await _supabase
                .from('exam_scores')
                .select('total_score')
                .eq('subject_id', id);

            bool hasRealScores = false;

            // 2. Scan for any score greater than 0
            for (var row in scoresData) {
              double score =
                  double.tryParse(row['total_score']?.toString() ?? '0') ?? 0;
              if (score > 0) {
                hasRealScores = true;
                break;
              }
            }

            if (hasRealScores) {
              // Protect the database: Block deletion
              hasDeleteConflicts = true;
            } else {
              // Treat 0 as Null: Wipe the empty placeholder rows first!
              await _supabase.from('exam_scores').delete().eq('subject_id', id);
              // Now the database constraint is unlocked, safely delete the subject
              await _supabase.from('class_subjects').delete().eq('id', id);
            }
          } catch (e) {
            hasDeleteConflicts = true;
          }
        }
      }

      for (String oldName in _renamedClasses.keys) {
        String newName = _renamedClasses[oldName]!;
        await _supabase
            .from('students')
            .update({'class_level': newName})
            .eq('school_id', _schoolId!)
            .eq('class_level', oldName);
        await _supabase
            .from('staff_assignments')
            .update({'class_assigned': newName})
            .eq('school_id', _schoolId!)
            .eq('class_assigned', oldName);
      }

      List<Map<String, dynamic>> classesToInsert = [];
      List<Map<String, dynamic>> classesToUpdate = [];

      for (int i = 0; i < _classes.length; i++) {
        var c = _classes[i];
        if (c['id'] == null) {
          classesToInsert.add({
            'school_id': _schoolId,
            'name': c['name'],
            'promotion_criteria': c['promotion_criteria'],
            'list_order': i,
          });
        } else {
          classesToUpdate.add({
            'id': c['id'],
            'school_id': _schoolId,
            'name': c['name'],
            'promotion_criteria': c['promotion_criteria'],
            'list_order': i,
          });
        }
      }

      Map<String, String> classNameToId = {};

      if (classesToInsert.isNotEmpty) {
        final insertedClasses = await _supabase
            .from('classes')
            .insert(classesToInsert)
            .select('id, name');
        for (var c in insertedClasses) {
          classNameToId[c['name'].toString()] = c['id'].toString();
        }
      }
      if (classesToUpdate.isNotEmpty) {
        final updatedClasses = await _supabase
            .from('classes')
            .upsert(classesToUpdate)
            .select('id, name');
        for (var c in updatedClasses) {
          classNameToId[c['name'].toString()] = c['id'].toString();
        }
      }

      List<Map<String, dynamic>> subjectsToInsert = [];
      List<Map<String, dynamic>> subjectsToUpdate = [];

      for (var s in _classSubjects) {
        if (s['id'] == null) {
          subjectsToInsert.add({
            'school_id': _schoolId,
            'class_name': s['class_name'],
            'class_id': classNameToId[s['class_name']],
            'subject_name': s['subject_name'],
            'type': s['type'],
          });
        } else {
          subjectsToUpdate.add({
            'id': s['id'],
            'school_id': _schoolId,
            'class_name': s['class_name'],
            'class_id': classNameToId[s['class_name']],
            'subject_name': s['subject_name'],
            'type': s['type'],
          });
        }
      }

      if (subjectsToInsert.isNotEmpty) {
        await _supabase.from('class_subjects').insert(subjectsToInsert);
      }
      if (subjectsToUpdate.isNotEmpty) {
        await _supabase.from('class_subjects').upsert(subjectsToUpdate);
      }

      await _supabase
          .from('schools')
          .update({
            'active_classes': [],
            'class_subjects': {},
            'off_days': _selectedOffDays,
          })
          .eq('id', _schoolId!);

      if (mounted) {
        setState(() {
          _isSaving = false;
          _renamedClasses.clear();
          _deletedClassIds.clear();
          _deletedSubjectIds.clear();
        });

        ReadThrough.invalidateAll(); // classes may have changed
        if (hasDeleteConflicts) {
          _showDeleteConflictDialog();
          _fetchRelationalConfig();
        } else {
          showSuccessDialog(
            "Success",
            "School structure secured to the database.",
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        showAuthErrorDialog("Failed to save. Please check your connection.");
      }
    }
  }

  // ===========================================================================
  // 🚨 DIALOG HANDLERS (UPGRADED TO CUSTOM POPUPS)
  // ===========================================================================

  void _showDeleteConflictDialog() {
    showDialog(
      context: context,
      builder: (ctx) => TDialog(
        icon: Icons.warning_amber_rounded,
        title: "Some items were kept",
        message:
            "Some classes or subjects were not deleted because they still have students or past scores, which must be kept. Move the students to another class first. For help, contact Trideta IT Support.",
        actions: [
          Expanded(child: TButton("Close", secondary: true, height: 52, onPressed: () => Navigator.pop(ctx))),
          const SizedBox(width: 10),
          Expanded(
            child: TButton(
              "Get help",
              icon: Icons.support_agent_rounded,
              height: 52,
              onPressed: () async {
                Navigator.pop(ctx);
                const String message =
                    "Hello Trideta Support, I need help safely deleting a subject that contains past records for my school.";
                final Uri whatsappUrl = Uri.parse("https://wa.me/2347015339793?text=${Uri.encodeComponent(message)}");
                if (await canLaunchUrl(whatsappUrl)) {
                  await launchUrl(whatsappUrl, mode: LaunchMode.externalApplication);
                } else {
                  final Uri smsUrl = Uri.parse("sms:+2347015339793?body=${Uri.encodeComponent(message)}");
                  if (await canLaunchUrl(smsUrl)) await launchUrl(smsUrl);
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _editClass(Map<String, dynamic> cls) async {
    final oldName = cls['name'];
    List<String> availableSubjects = _classSubjects
        .where((s) => s['class_name'] == oldName)
        .map((s) => s['subject_name'].toString())
        .toList();

    Map<String, dynamic>? result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => EditClassDialog(
        schoolClass: cls,
        availableSubjects: availableSubjects,
        primaryColor: Theme.of(context).primaryColor,
        isDark: Theme.of(context).brightness == Brightness.dark,
      ),
    );

    if (result != null) {
      String newName = result['newName'];
      if (newName.isNotEmpty &&
          newName != oldName &&
          _classes.any((c) => c['name'] == newName)) {
        _showDuplicateAlert("'$newName' already exists.");
        return;
      }

      setState(() {
        if (newName.isNotEmpty) {
          cls['name'] = newName;
          if (newName != oldName) _renamedClasses[oldName] = newName;
          for (var s in _classSubjects) {
            if (s['class_name'] == oldName) s['class_name'] = newName;
          }
          if (_selectedClassName == oldName) _selectedClassName = newName;
        }

        cls['promotion_criteria'] = result['promo_criteria'];
      });
    }
  }

  void _addClass() {
    final clsName = _classController.text.trim().toUpperCase();
    if (clsName.isEmpty) return;
    if (_classes.any((c) => c['name'].toString().toUpperCase() == clsName)) {
      _showDuplicateAlert("'$clsName' already exists.");
      return;
    }
    setState(() {
      _classes.add({
        'id': null,
        'name': clsName,
        'promotion_criteria': {'pass_mark': 40, 'core_subjects': []},
        'list_order': _classes.length,
      });
      _selectedClassName ??= clsName;
      _classController.clear();
    });
  }

  void _removeClass(Map<String, dynamic> cls) {
    setState(() {
      if (cls['id'] != null) _deletedClassIds.add(cls['id']);
      _classes.remove(cls);

      final subsToRemove = _classSubjects
          .where((s) => s['class_name'] == cls['name'])
          .toList();
      for (var s in subsToRemove) {
        if (s['id'] != null) _deletedSubjectIds.add(s['id']);
        _classSubjects.remove(s);
      }

      if (_selectedClassName == cls['name']) {
        _selectedClassName = _classes.isNotEmpty
            ? _classes.first['name']
            : null;
      }
    });
  }

  void _addSubject() {
    final subName = _subjectController.text.trim().toUpperCase();
    if (subName.isEmpty || _selectedClassName == null) return;

    bool exists = _classSubjects.any(
      (s) =>
          s['class_name'] == _selectedClassName &&
          s['subject_name'].toString().toUpperCase() == subName,
    );
    if (exists) {
      _showDuplicateAlert("'$subName' is already in $_selectedClassName.");
      return;
    }

    setState(() {
      _classSubjects.add({
        'id': null,
        'subject_name': subName,
        'type': _subjectType,
        'class_name': _selectedClassName,
      });
      _subjectController.clear();
    });
  }

  void _removeSubject(Map<String, dynamic> subject) {
    setState(() {
      if (subject['id'] != null) _deletedSubjectIds.add(subject['id']);
      _classSubjects.remove(subject);
    });
  }

  Future<void> _editSubject(Map<String, dynamic> subject) async {
    String? newName = await showDialog<String>(
      context: context,
      builder: (ctx) => EditSubjectDialog(
        initialName: subject['subject_name'],
        primaryColor: Theme.of(context).primaryColor,
        isDark: Theme.of(context).brightness == Brightness.dark,
      ),
    );

    if (newName != null &&
        newName.isNotEmpty &&
        newName != subject['subject_name']) {
      bool exists = _classSubjects.any(
        (s) =>
            s != subject &&
            s['class_name'] == subject['class_name'] &&
            s['subject_name'].toString().toUpperCase() == newName,
      );
      if (exists) {
        _showDuplicateAlert("'$newName' already exists in this class.");
        return;
      }
      setState(() => subject['subject_name'] = newName);
    }
  }

  void _showDuplicateAlert(String message) {
    showTNotice(context, title: "Note", message: message, icon: Icons.info_outline_rounded);
  }

  void _applySubjectsToMultipleClasses(List<String> targetClasses) {
    if (_selectedClassName == null) return;

    List<Map<String, dynamic>> sourceSubjects = _classSubjects
        .where((s) => s['class_name'] == _selectedClassName)
        .toList();
    if (sourceSubjects.isEmpty) {
      _showDuplicateAlert(
        "There are no subjects to copy from $_selectedClassName",
      );
      return;
    }

    setState(() {
      for (String targetClass in targetClasses) {
        for (var sub in sourceSubjects) {
          bool exists = _classSubjects.any(
            (s) =>
                s['class_name'] == targetClass &&
                s['subject_name'] == sub['subject_name'],
          );
          if (!exists) {
            _classSubjects.add({
              'id': null,
              'class_name': targetClass,
              'subject_name': sub['subject_name'],
              'type': sub['type'],
            });
          }
        }
      }
    });

    // 🚨 UI UPGRADE: Custom Popup instead of Native SnackBar
    showSuccessDialog(
      "Subjects Copied",
      "Subjects successfully copied! Remember to save changes.",
    );
  }

  void _showDuplicateDialog() async {
    if (_classes.length <= 1) {
      _showDuplicateAlert("No other classes available to copy to.");
      return;
    }

    List<String> availableClasses = _classes
        .map((c) => c['name'] as String)
        .where((name) => name != _selectedClassName)
        .toList();

    List<String>? selectedTargets = await showDialog<List<String>>(
      context: context,
      builder: (ctx) => CopySubjectsDialog(
        sourceClassName: _selectedClassName!,
        availableClasses: availableClasses,
        primaryColor: Theme.of(context).primaryColor,
        isDark: Theme.of(context).brightness == Brightness.dark,
      ),
    );

    if (selectedTargets != null && selectedTargets.isNotEmpty) {
      _applySubjectsToMultipleClasses(selectedTargets);
    }
  }

  // ===========================================================================
  // 🚨 CARDLESS, LINELESS, ZERO-COLOR-BREAK UI
  // ===========================================================================

  Widget _buildOffDaysSelector(bool isDark, Color primaryColor) {
    final String summaryText = _selectedOffDays.isEmpty
        ? "Open all 7 days"
        : "Closed on ${_selectedOffDays.map((d) => d.substring(0, 3)).join(', ')}";

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
      child: TCard(
        color: TD.yellow(isDark),
        margin: EdgeInsets.zero,
        onTap: () => setState(() => _isOffDaysExpanded = !_isOffDaysExpanded),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const TChip(icon: Icons.calendar_today_rounded, size: 44),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("School days", style: TD.t(isDark).copyWith(fontSize: 15.5)),
                      const SizedBox(height: 2),
                      Text(summaryText, style: TD.u(isDark, size: 13).copyWith(color: TD.ink(isDark).withValues(alpha: 0.7))),
                    ],
                  ),
                ),
                Icon(
                  _isOffDaysExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                  color: TD.ink(isDark),
                ),
              ],
            ),
            if (_isOffDaysExpanded) ...[
              const SizedBox(height: 12),
              Text(
                "Pick the days the school is closed. Teachers cannot take attendance on those days.",
                style: TD.u(isDark, size: 13).copyWith(color: TD.ink(isDark).withValues(alpha: 0.7)),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final day in _daysOfWeek)
                    TPill(
                      day.substring(0, 3),
                      small: true,
                      background: _selectedOffDays.contains(day) ? TD.ink(isDark) : TD.card(isDark),
                      color: _selectedOffDays.contains(day) ? TD.onInk(isDark) : TD.ink(isDark),
                      leading: _selectedOffDays.contains(day)
                          ? Icon(Icons.close_rounded, size: 14, color: TD.onInk(isDark))
                          : null,
                      onTap: () => setState(() {
                        if (_selectedOffDays.contains(day)) {
                          _selectedOffDays.remove(day);
                        } else {
                          _selectedOffDays.add(day);
                        }
                      }),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = TD.dark(context);
    final Color primaryColor = TD.ink(isDark);
    if (_isLoading) return const TLoading(title: "School setup");

    final classes = ClassesPanel(
      classes: _classes,
      classController: _classController,
      isDark: isDark,
      primaryColor: primaryColor,
      onAddClass: _addClass,
      onEditClass: _editClass,
      onRemoveClass: _removeClass,
      onReorder: (oldIdx, newIdx) {
        setState(() {
          if (newIdx > oldIdx) newIdx -= 1;
          _classes.insert(newIdx, _classes.removeAt(oldIdx));
        });
      },
    );
    final subjects = SubjectsPanel(
      classes: _classes,
      classSubjects: _classSubjects,
      subjectController: _subjectController,
      selectedClassName: _selectedClassName,
      subjectType: _subjectType,
      isDark: isDark,
      primaryColor: primaryColor,
      onTargetClassChanged: (val) => setState(() => _selectedClassName = val),
      onSubjectTypeChanged: (val) => setState(() => _subjectType = val!),
      onAddSubject: _addSubject,
      onEditSubject: _editSubject,
      onRemoveSubject: _removeSubject,
      onCopySubjects: _showDuplicateDialog,
    );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
              child: THeader(
                title: "School setup",
                trailing: TRoundButton(
                  icon: Icons.calculate_rounded,
                  tooltip: 'Result method',
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ResultMethodScreen())),
                ),
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth > 900) {
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1200),
                        child: Column(
                          children: [
                            _buildOffDaysSelector(isDark, primaryColor),
                            Expanded(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(flex: 4, child: classes),
                                  const SizedBox(width: 24),
                                  Expanded(flex: 6, child: subjects),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  return DefaultTabController(
                    length: 2,
                    child: NestedScrollView(
                      headerSliverBuilder: (context, innerBoxIsScrolled) => [
                        SliverToBoxAdapter(child: _buildOffDaysSelector(isDark, primaryColor)),
                        SliverPersistentHeader(
                          pinned: true,
                          delegate: _StickyTabBarDelegate(
                            backgroundColor: TD.bg(isDark),
                            child: Container(
                              height: 48,
                              margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
                              decoration: BoxDecoration(color: TD.chip(isDark), borderRadius: BorderRadius.circular(24)),
                              child: const TabBar(
                                tabs: [
                                  Tab(text: "Classes", iconMargin: EdgeInsets.zero),
                                  Tab(text: "Subjects", iconMargin: EdgeInsets.zero),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                      body: TabBarView(children: [classes, subjects]),
                    ),
                  );
                },
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: TMaxWidth(
                  maxWidth: 800,
                  child: TButton(
                    _isSaving ? "Saving…" : "Save setup",
                    icon: Icons.check_rounded,
                    loading: _isSaving,
                    onPressed: _isSaving ? null : _saveConfig,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// 🚨 DELEGATE FOR THE STICKY TABS
class _StickyTabBarDelegate extends SliverPersistentHeaderDelegate {
  final Widget child;
  final Color backgroundColor;

  _StickyTabBarDelegate({required this.child, required this.backgroundColor});

  @override
  double get minExtent => 66.0;

  @override
  double get maxExtent => 66.0;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Container(color: backgroundColor, child: child);
  }

  @override
  bool shouldRebuild(_StickyTabBarDelegate oldDelegate) {
    return oldDelegate.child != child ||
        oldDelegate.backgroundColor != backgroundColor;
  }
}
