import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/services/docs_storage.dart';

const List<String> kMonthsShort = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String formatShortDate(dynamic iso) {
  final d = DateTime.tryParse('$iso')?.toLocal();
  if (d == null) return '';
  return '${d.day} ${kMonthsShort[d.month - 1]} ${d.year}';
}

String kindLabel(String kind) =>
    kind == 'syllabus' ? 'Syllabus' : 'Scheme of work';

String friendlyDocError(Object e) {
  if (e is DocsStorageException) return e.message;
  final s = e.toString();
  if (s.contains('NOTE_COMMENT')) {
    return 'Please add a comment when returning a note.';
  }
  if (s.contains('NOTE_STATE')) {
    return 'This note cannot be changed in its current state. Refresh and try again.';
  }
  if (s.contains('NOTE_LOCKED')) {
    return 'This note is locked and cannot be changed.';
  }
  if (s.contains('23505') || s.contains('duplicate key')) {
    return 'A lesson note for that week already exists for this subject. Open it from your list to replace the file.';
  }
  return 'Something went wrong. Please check your connection and try again.';
}

/// Result message for the document screens. A dialog, so it also shows
/// above an open bottom sheet.
void showDocSnack(BuildContext context, String message, {bool error = false}) {
  showTNotice(
    context,
    title: error ? "Something went wrong" : "Done",
    message: message,
    icon: error ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
  );
}

class NoteStatusChip extends StatelessWidget {
  final String status;
  const NoteStatusChip({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    switch (status) {
      case 'submitted':
        return const TTag('Waiting for review', tone: TTone.warning);
      case 'approved':
        return const TTag('Approved', tone: TTone.success);
      case 'returned':
        return const TTag('Returned', tone: TTone.danger);
      default:
        return const TTag('Draft');
    }
  }
}

class LabeledDropdown<T> extends StatelessWidget {
  final String label;
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  const LabeledDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          isExpanded: true,
          value: value,
          items: items,
          onChanged: onChanged,
          borderRadius: BorderRadius.circular(20),
          dropdownColor: TD.card(d),
          style: TextStyle(color: TD.ink(d), fontSize: 15, fontWeight: FontWeight.w500),
          icon: Icon(Icons.expand_more_rounded, color: TD.muted(d)),
        ),
      ),
    );
  }
}

class PdfPickerTile extends StatelessWidget {
  final PickedPdf? pdf;
  final VoidCallback? onPick;
  const PdfPickerTile({super.key, required this.pdf, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final has = pdf != null;
    return TCard(
      color: has ? TD.mint(d) : TD.chip(d),
      margin: EdgeInsets.zero,
      onTap: onPick,
      child: Row(
        children: [
          TChip(icon: has ? Icons.picture_as_pdf_rounded : Icons.attach_file_rounded, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  has ? pdf!.name : 'Choose a PDF file',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TD.t(d).copyWith(fontSize: 15),
                ),
                Text(has ? '${(pdf!.size / 1024).round()} KB · tap to change' : 'Tap to pick from your device', style: TD.u(d, size: 12.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
