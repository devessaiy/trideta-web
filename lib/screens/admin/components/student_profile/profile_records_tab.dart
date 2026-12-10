import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

class ProfileRecordsTab extends StatelessWidget {
  final bool isGeneratingRecord;
  final VoidCallback onGenerateTap;
  final Color primaryColor;
  final Color cardColor;
  final bool isDark;

  const ProfileRecordsTab({
    super.key,
    required this.isGeneratingRecord,
    required this.onGenerateTap,
    required this.primaryColor,
    required this.cardColor,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TLabel("Documents & exports"),
        TCard(
          color: TD.blue(d),
          icon: Icons.picture_as_pdf_rounded,
          title: "Comprehensive dossier",
          subtitle: "Biodata and every past result, as a PDF",
          onTap: isGeneratingRecord ? null : onGenerateTap,
          trailing: isGeneratingRecord
              ? SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.4, color: TD.ink(d)),
                )
              : const TPill("Generate"),
        ),
      ],
    );
  }
}
