import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/theme/t.dart';

class AcademicSetupWidget extends StatelessWidget {
  final List<String> activeClasses;
  final String? selectedClass;
  final String resolvedSession;
  final String resolvedTerm;
  final String? selectedDepartment;
  final String studentCategory;
  final String? selectedAdmissionYear;
  final Function(String?) onAdmissionYearChanged;
  final Color primaryColor;
  final bool isDark;
  final Color cardColor;
  final Function(String) onClassChanged;
  final Function(String?) onDepartmentChanged;
  final Function(String) onCategoryChanged;

  const AcademicSetupWidget({
    super.key,
    required this.activeClasses,
    required this.selectedClass,
    required this.resolvedSession,
    required this.resolvedTerm,
    required this.selectedDepartment,
    required this.studentCategory,
    required this.selectedAdmissionYear,
    required this.onAdmissionYearChanged,
    required this.primaryColor,
    required this.isDark,
    required this.cardColor,
    required this.onClassChanged,
    required this.onDepartmentChanged,
    required this.onCategoryChanged,
  });

  @override
  Widget build(BuildContext context) {
    // JSS classes have no departments.
    final bool isSeniorSecondary =
        (selectedClass ?? "").toUpperCase().contains("SS") &&
        !(selectedClass ?? "").toUpperCase().contains("JSS");
    final int currentYear = DateTime.now().year;
    final List<String> recentYears = List.generate(10, (i) => (currentYear - i).toString());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TLabel("Class"),
        TFieldPair(
          minFieldWidth: 150,
          firstFlex: 3,
          secondFlex: 2,
          first: TDropdown<String>(
            label: "Class",
            icon: Icons.class_rounded,
            items: activeClasses,
            value: selectedClass,
            onChanged: (v) => onClassChanged(v!),
          ),
          second: TDropdown<String>(
            label: "Admission year",
            items: recentYears,
            value: selectedAdmissionYear ?? currentYear.toString(),
            onChanged: onAdmissionYearChanged,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            TTag(resolvedSession, tone: TTone.info, icon: Icons.event_rounded),
            TTag(resolvedTerm, tone: TTone.info, icon: Icons.schedule_rounded),
          ],
        ),
        if (isSeniorSecondary) ...[
          const SizedBox(height: 12),
          TDropdown<String>(
            label: "Department (optional)",
            items: const ['Science', 'Art', 'Commercial'],
            value: selectedDepartment,
            onChanged: (v) => onDepartmentChanged(v),
          ),
        ],
        const SizedBox(height: 12),
        TDropdown<String>(
          label: "Admission type",
          items: const ['Regular', 'Transfer', 'Scholarship', 'Special'],
          value: studentCategory,
          onChanged: (v) => onCategoryChanged(v!),
        ),
      ],
    );
  }
}
