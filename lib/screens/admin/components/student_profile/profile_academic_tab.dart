import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

class ProfileAcademicTab extends StatelessWidget {
  final bool isFetchingAcademics;
  final String attendancePercentage;
  final String gradeAverage;
  final List<Map<String, dynamic>> subjectGrades;
  final Color primaryColor;
  final Color cardColor;
  final Color textColor;
  final bool isDark;

  const ProfileAcademicTab({
    super.key,
    required this.isFetchingAcademics,
    required this.attendancePercentage,
    required this.gradeAverage,
    required this.subjectGrades,
    required this.primaryColor,
    required this.cardColor,
    required this.textColor,
    required this.isDark,
  });

  /// Grade colour: A green, B blue, C amber, P purple, F red.
  static Color gradeColor(String grade, bool d) {
    switch (grade) {
      case 'A':
        return TD.success(d);
      case 'B':
        return TD.info(d);
      case 'C':
        return TD.warning(d);
      case 'P':
        return TD.toneFg(TTone.purple, d);
      case 'F':
        return TD.danger(d);
      default:
        return TD.muted(d);
    }
  }

  static Color gradeBg(String grade, bool d) {
    switch (grade) {
      case 'A':
        return TD.mint(d);
      case 'B':
        return TD.blue(d);
      case 'C':
        return TD.yellow(d);
      case 'P':
        return TD.purple(d);
      case 'F':
        return TD.red(d);
      default:
        return TD.chip(d);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    if (isFetchingAcademics) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 60),
        child: Center(
          child: SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(strokeWidth: 2.6, color: TD.ink(d)),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _stat(d, "Attendance", attendancePercentage,
                    Icons.calendar_month_rounded, TD.blue(d)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _stat(d, "Average", gradeAverage,
                    Icons.trending_up_rounded, TD.purple(d)),
              ),
            ],
          ),
        ),
        const TLabel("Subject grades"),
        if (subjectGrades.isEmpty)
          const TEmpty(
            icon: Icons.menu_book_rounded,
            title: "No scores yet",
            message: "Scores appear here once teachers enter them.",
          )
        else
          TGroup(
            children: [for (final g in subjectGrades) _gradeRow(d, g)],
          ),
      ],
    );
  }

  // "92.5% (37/40 Days)" is shown as a big value with a small caption.
  Widget _stat(bool d, String title, String val, IconData icon, Color bg) {
    String main = val;
    String? sub;
    final int cut = val.indexOf(' (');
    if (cut > 0 && val.endsWith(')')) {
      main = val.substring(0, cut);
      sub = val.substring(cut + 2, val.length - 1);
    }
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(TD.rCard)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TChip(icon: icon, size: 40),
          const SizedBox(height: 14),
          Text(title, style: TD.u(d, size: 13)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(main, style: TD.h(d, size: main.length > 6 ? 18 : 26)),
          ),
          if (sub != null) Text(sub, style: TD.u(d, size: 12)),
        ],
      ),
    );
  }

  Widget _gradeRow(bool d, Map<String, dynamic> g) {
    final grade = (g['grade'] ?? '').toString();
    final c = gradeColor(grade, d);
    final v = (double.tryParse(g['score'].toString()) ?? 0).clamp(0, 100).toDouble();
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  (g['subject'] ?? '').toString(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TD.t(d).copyWith(fontSize: 15),
                ),
              ),
              const SizedBox(width: 10),
              Text("${g['score']}", style: TD.h(d, size: 16)),
              const SizedBox(width: 8),
              Container(
                width: 34,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: gradeBg(grade, d),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  grade,
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: c),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: v / 100,
              minHeight: 6,
              backgroundColor: TD.chip(d),
              valueColor: AlwaysStoppedAnimation<Color>(c),
            ),
          ),
        ],
      ),
    );
  }
}
