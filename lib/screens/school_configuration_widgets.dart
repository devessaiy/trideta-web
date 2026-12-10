import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

// ===========================================================================
// SHARED INPUT STYLING (the app theme supplies the fill and shape)
// ===========================================================================
InputDecoration buildConfigInputStyle(String label, IconData icon, bool isDark, Color primaryColor) {
  return InputDecoration(labelText: label, prefixIcon: Icon(icon, size: 20));
}

/// Title row at the top of a setup panel.
class _PanelTitle extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget? trailing;
  const _PanelTitle({required this.icon, required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Row(
      children: [
        TChip(icon: icon, size: 40),
        const SizedBox(width: 12),
        Expanded(child: Text(title, style: TD.t(d).copyWith(fontSize: 16))),
        ?trailing,
      ],
    );
  }
}

// ===========================================================================
// CLASSES PANEL
// ===========================================================================
class ClassesPanel extends StatelessWidget {
  final List<Map<String, dynamic>> classes;
  final TextEditingController classController;
  final bool isDark;
  final Color primaryColor;
  final VoidCallback onAddClass;
  final Function(int, int) onReorder;
  final Function(Map<String, dynamic>) onEditClass;
  final Function(Map<String, dynamic>) onRemoveClass;

  const ClassesPanel({
    super.key,
    required this.classes,
    required this.classController,
    required this.isDark,
    required this.primaryColor,
    required this.onAddClass,
    required this.onReorder,
    required this.onEditClass,
    required this.onRemoveClass,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _PanelTitle(icon: Icons.school_rounded, title: "Classes"),
          const SizedBox(height: 4),
          Text("Drag to set the class order. Promotion follows this order.", style: TD.u(isDark, size: 12.5)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: classController,
                  textCapitalization: TextCapitalization.characters,
                  decoration: buildConfigInputStyle("New class (e.g. JSS 1)", Icons.add_business_rounded, isDark, primaryColor),
                  onSubmitted: (_) => onAddClass(),
                ),
              ),
              const SizedBox(width: 10),
              TRoundButton(
                icon: Icons.add_rounded,
                size: 54,
                background: TD.ink(isDark),
                color: TD.onInk(isDark),
                tooltip: "Add class",
                onTap: onAddClass,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: classes.isEmpty
                ? const TEmpty(icon: Icons.school_outlined, title: "No classes yet", message: "Add your first class above.")
                : ReorderableListView.builder(
                    itemCount: classes.length,
                    onReorder: onReorder,
                    padding: const EdgeInsets.only(bottom: 20),
                    itemBuilder: (ctx, i) {
                      final cls = classes[i];
                      final Map<String, dynamic> promo = cls['promotion_criteria'] ?? {};
                      final List<dynamic> coreSubs = promo['core_subjects'] ?? [];
                      return Container(
                        key: ValueKey(cls['name']),
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(color: TD.card(isDark), borderRadius: BorderRadius.circular(20)),
                        child: TRow(
                          leading: Icon(Icons.drag_indicator_rounded, color: TD.muted(isDark)),
                          title: cls['name'],
                          subtitle: coreSubs.isEmpty
                              ? "Pass mark ${promo['pass_mark'] ?? 40}%"
                              : "Pass mark ${promo['pass_mark'] ?? 40}% · ${coreSubs.length} must-pass subject${coreSubs.length == 1 ? '' : 's'}",
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TRoundButton(icon: Icons.tune_rounded, size: 38, tooltip: "Configure", onTap: () => onEditClass(cls)),
                              const SizedBox(width: 6),
                              TRoundButton(
                                icon: Icons.delete_outline_rounded,
                                size: 38,
                                tooltip: "Remove",
                                background: TD.red(isDark),
                                color: TD.danger(isDark),
                                onTap: () => onRemoveClass(cls),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

// ===========================================================================
// SUBJECTS PANEL
// ===========================================================================
class SubjectsPanel extends StatelessWidget {
  final List<Map<String, dynamic>> classes;
  final List<Map<String, dynamic>> classSubjects;
  final TextEditingController subjectController;
  final String? selectedClassName;
  final String subjectType;
  final bool isDark;
  final Color primaryColor;
  final ValueChanged<String?> onTargetClassChanged;
  final ValueChanged<String?> onSubjectTypeChanged;
  final VoidCallback onAddSubject;
  final Function(Map<String, dynamic>) onEditSubject;
  final Function(Map<String, dynamic>) onRemoveSubject;
  final VoidCallback onCopySubjects;

  const SubjectsPanel({
    super.key,
    required this.classes,
    required this.classSubjects,
    required this.subjectController,
    required this.selectedClassName,
    required this.subjectType,
    required this.isDark,
    required this.primaryColor,
    required this.onTargetClassChanged,
    required this.onSubjectTypeChanged,
    required this.onAddSubject,
    required this.onEditSubject,
    required this.onRemoveSubject,
    required this.onCopySubjects,
  });

  @override
  Widget build(BuildContext context) {
    if (classes.isEmpty) {
      return const TEmpty(icon: Icons.library_books_outlined, title: "Add a class first", message: "Subjects belong to classes.");
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        _PanelTitle(
          icon: Icons.library_books_rounded,
          title: "Subjects",
          trailing: classSubjects.isNotEmpty
              ? TPill("Copy to…", small: true, leading: const Icon(Icons.copy_all_rounded, size: 15), onTap: onCopySubjects)
              : null,
        ),
        const SizedBox(height: 14),
        TDropdown<String>(
          label: "Class",
          icon: Icons.class_rounded,
          items: [for (final c in classes) c['name'].toString()],
          value: selectedClassName,
          onChanged: onTargetClassChanged,
        ),
        TextField(
          controller: subjectController,
          textCapitalization: TextCapitalization.characters,
          decoration: buildConfigInputStyle("New subject", Icons.add_task_rounded, isDark, primaryColor),
          onSubmitted: (_) => onAddSubject(),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TSegmented(
                labels: const ['Compulsory', 'Elective'],
                index: subjectType == 'Elective' ? 1 : 0,
                onChanged: (i) => onSubjectTypeChanged(i == 0 ? 'Compulsory' : 'Elective'),
              ),
            ),
            const SizedBox(width: 10),
            TRoundButton(
              icon: Icons.add_rounded,
              size: 50,
              background: TD.ink(isDark),
              color: TD.onInk(isDark),
              tooltip: "Add subject",
              onTap: onAddSubject,
            ),
          ],
        ),
        if (selectedClassName == null)
          const TEmpty(icon: Icons.touch_app_outlined, title: "Pick a class to see its subjects")
        else ...[
          _buildSubjectCategory("Compulsory", isDark),
          _buildSubjectCategory("Elective", isDark),
        ],
      ],
    );
  }

  Widget _buildSubjectCategory(String type, bool isDark) {
    final subs = classSubjects.where((s) => s['class_name'] == selectedClassName && s['type'] == type).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TLabel("$type · ${subs.length}"),
        if (subs.isEmpty)
          Text("No $type subjects yet.".replaceFirst(type, type.toLowerCase()), style: TD.u(isDark, size: 13))
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in subs)
                Material(
                  color: type == 'Compulsory' ? TD.mint(isDark) : TD.blue(isDark),
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => onEditSubject(s),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(s['subject_name'], style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: TD.ink(isDark))),
                          const SizedBox(width: 6),
                          InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => onRemoveSubject(s),
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(color: TD.card(isDark), shape: BoxShape.circle),
                              child: Icon(Icons.close_rounded, size: 13, color: TD.danger(isDark)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// Cancel + primary pair for the setup dialogs.
List<Widget> _dialogActions(BuildContext context, String label, VoidCallback onConfirm) => [
  Expanded(child: TButton("Cancel", secondary: true, height: 52, onPressed: () => Navigator.pop(context))),
  const SizedBox(width: 10),
  Expanded(child: TButton(label, height: 52, onPressed: onConfirm)),
];

// ===========================================================================
// EDIT CLASS DIALOG (PROMOTION STANDARDS ONLY)
// ===========================================================================
class EditClassDialog extends StatefulWidget {
  final Map<String, dynamic> schoolClass;
  final List<String> availableSubjects;
  final Color primaryColor;
  final bool isDark;

  const EditClassDialog({
    super.key,
    required this.schoolClass,
    required this.availableSubjects,
    required this.primaryColor,
    required this.isDark,
  });

  @override
  State<EditClassDialog> createState() => _EditClassDialogState();
}

class _EditClassDialogState extends State<EditClassDialog> {
  late TextEditingController editController;
  late double passMark;
  late List<String> coreSubjects;

  @override
  void initState() {
    super.initState();
    final cls = widget.schoolClass;
    editController = TextEditingController(text: cls['name']);

    Map<String, dynamic> promoCriteria = cls['promotion_criteria'] != null
        ? Map<String, dynamic>.from(cls['promotion_criteria'])
        : {'pass_mark': 40, 'core_subjects': []};

    passMark = (promoCriteria['pass_mark'] ?? 40).toDouble();
    coreSubjects = List<String>.from(promoCriteria['core_subjects'] ?? []);
    coreSubjects.removeWhere((s) => !widget.availableSubjects.contains(s));
  }

  @override
  void dispose() {
    editController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return TDialog(
      icon: Icons.tune_rounded,
      title: "Class settings",
      content: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.55),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: editController,
                textCapitalization: TextCapitalization.characters,
                decoration: buildConfigInputStyle("Class name", Icons.class_rounded, d, widget.primaryColor),
              ),
              const TLabel("Promotion"),
              Row(
                children: [
                  Expanded(child: Text("Pass mark", style: TD.t(d).copyWith(fontSize: 14))),
                  TTag("${passMark.toInt()}%", tone: TTone.info),
                ],
              ),
              Slider(
                value: passMark,
                min: 0,
                max: 100,
                divisions: 100,
                onChanged: (val) => setState(() => passMark = val),
              ),
              Text("Must-pass subjects", style: TD.t(d).copyWith(fontSize: 14)),
              const SizedBox(height: 8),
              if (widget.availableSubjects.isEmpty)
                Text("Add subjects to this class first.", style: TD.u(d, size: 12.5))
              else
                TMultiChips(
                  options: widget.availableSubjects,
                  selected: coreSubjects.toSet(),
                  onToggle: (sub) => setState(() {
                    if (coreSubjects.contains(sub)) {
                      coreSubjects.remove(sub);
                    } else {
                      coreSubjects.add(sub);
                    }
                  }),
                ),
            ],
          ),
        ),
      ),
      actions: _dialogActions(context, "Save", () {
        Navigator.pop(context, {
          'newName': editController.text.trim().toUpperCase(),
          'session': null,
          'term': null,
          'promo_criteria': {'pass_mark': passMark.toInt(), 'core_subjects': coreSubjects},
        });
      }),
    );
  }
}

// ===========================================================================
// EDIT SUBJECT DIALOG
// ===========================================================================
class EditSubjectDialog extends StatefulWidget {
  final String initialName;
  final Color primaryColor;
  final bool isDark;

  const EditSubjectDialog({
    super.key,
    required this.initialName,
    required this.primaryColor,
    required this.isDark,
  });

  @override
  State<EditSubjectDialog> createState() => _EditSubjectDialogState();
}

class _EditSubjectDialogState extends State<EditSubjectDialog> {
  late TextEditingController editController;

  @override
  void initState() {
    super.initState();
    editController = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    editController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TDialog(
      icon: Icons.edit_rounded,
      title: "Rename subject",
      content: TextField(
        controller: editController,
        textCapitalization: TextCapitalization.characters,
        autofocus: true,
        decoration: buildConfigInputStyle("Subject name", Icons.book_rounded, widget.isDark, widget.primaryColor),
      ),
      actions: _dialogActions(context, "Save", () => Navigator.pop(context, editController.text.trim().toUpperCase())),
    );
  }
}

// ===========================================================================
// COPY SUBJECTS DIALOG
// ===========================================================================
class CopySubjectsDialog extends StatefulWidget {
  final String sourceClassName;
  final List<String> availableClasses;
  final Color primaryColor;
  final bool isDark;

  const CopySubjectsDialog({
    super.key,
    required this.sourceClassName,
    required this.availableClasses,
    required this.primaryColor,
    required this.isDark,
  });

  @override
  State<CopySubjectsDialog> createState() => _CopySubjectsDialogState();
}

class _CopySubjectsDialogState extends State<CopySubjectsDialog> {
  List<String> selectedTargets = [];

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return TDialog(
      icon: Icons.copy_all_rounded,
      title: "Copy subjects",
      message: "From ${widget.sourceClassName} to the classes you pick.",
      content: Container(
        constraints: const BoxConstraints(maxHeight: 300),
        decoration: BoxDecoration(color: TD.bg(d), borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final cls in widget.availableClasses)
              CheckboxListTile(
                title: Text(cls, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: TD.ink(d))),
                value: selectedTargets.contains(cls),
                onChanged: (val) => setState(() {
                  if (val == true) {
                    selectedTargets.add(cls);
                  } else {
                    selectedTargets.remove(cls);
                  }
                }),
              ),
          ],
        ),
      ),
      actions: _dialogActions(context, "Copy", () => Navigator.pop(context, selectedTargets)),
    );
  }
}
