import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/screens/admin/student_profile_screen.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// One student row inside the class list (a [TGroup] row).
class StudentListCard extends StatelessWidget {
  final dynamic student;
  final bool isDark;
  final Color primaryColor;
  final bool isSelected;
  final bool isSelecting;
  final ValueChanged<String> onToggleSelection;
  final VoidCallback onRefresh;

  const StudentListCard({
    super.key,
    required this.student,
    required this.isDark,
    required this.primaryColor,
    required this.isSelected,
    required this.isSelecting,
    required this.onToggleSelection,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final String sId = student['id'].toString();
    final String fName = student['first_name']?.toString() ?? "";
    final String lName = student['last_name']?.toString() ?? "";
    final String admNo = student['admission_no']?.toString() ?? "No ID";
    final String gender = student['gender']?.toString() ?? "";
    final String classLevel = student['class_level']?.toString() ?? "Unassigned";
    final String displayFullName = "$lName $fName".trim();
    final String avatarUrl = student['passport_url']?.toString() ?? "";

    return Material(
      color: isSelected ? TD.blue(d) : Colors.transparent,
      child: InkWell(
        onLongPress: () {
          if (!isSelecting) onToggleSelection(sId);
        },
        onTap: () {
          if (isSelecting) {
            onToggleSelection(sId);
            return;
          }
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => StudentProfileScreen(
                name: displayFullName,
                id: sId,
                studentClass: classLevel,
                imagePath: avatarUrl.isNotEmpty ? avatarUrl : null,
                parentPhone: student['parent_phone'],
                parentEmail: student['parent_email'],
              ),
            ),
          ).then((_) => onRefresh());
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(
            children: [
              Hero(
                tag: sId,
                child: TAvatar(imageUrl: avatarUrl, name: fName.isEmpty ? lName : fName, size: 46),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      displayFullName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TD.t(d).copyWith(fontSize: 15.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [admNo, if (gender.isNotEmpty) gender].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TD.u(d, size: 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isSelecting)
                Checkbox(
                  value: isSelected,
                  shape: const CircleBorder(),
                  onChanged: (_) => onToggleSelection(sId),
                )
              else
                Icon(Icons.chevron_right_rounded, color: TD.muted(d)),
            ],
          ),
        ),
      ),
    );
  }
}
