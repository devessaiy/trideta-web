import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/services/read_through.dart';
import 'package:trideta_v2/utils/db_messages.dart';

import 'report_card_data.dart';
import 'report_designs.dart';

/// Lets the school admin pick the report sheet design, for the whole school
/// or for one class. Premium designs are checked again by the database.
Future<void> showReportDesignPicker(
  BuildContext context, {
  required String schoolId,
  required bool isAdmin,
  String? classId,
  String? className,
}) async {
  final supabase = Supabase.instance.client;
  Map<String, dynamic> designs = {};
  var premium = false;
  var schoolName = 'Your School';
  String? brand;
  try {
    final school = await supabase
        .from('schools')
        .select('name, brand_color, report_designs')
        .eq('id', schoolId)
        .single();
    schoolName = (school['name'] ?? schoolName).toString();
    brand = school['brand_color']?.toString();
    if (school['report_designs'] is Map) {
      designs = Map<String, dynamic>.from(school['report_designs']);
    }
    premium = await supabase.rpc(
          'school_has_feature',
          params: {'p_school_id': schoolId, 'p_feature': 'report_designs'},
        ) ==
        true;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not load the report designs. Check your connection.')),
      );
    }
    return;
  }
  if (!context.mounted) return;

  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 640),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _PickerSheet(
      schoolId: schoolId,
      schoolName: schoolName,
      brand: brand,
      designs: designs,
      premium: premium,
      isAdmin: isAdmin,
      classId: classId,
      className: className,
    ),
  );
}

class _PickerSheet extends StatefulWidget {
  final String schoolId, schoolName;
  final String? brand, classId, className;
  final Map<String, dynamic> designs;
  final bool premium, isAdmin;

  const _PickerSheet({
    required this.schoolId,
    required this.schoolName,
    required this.brand,
    required this.designs,
    required this.premium,
    required this.isAdmin,
    this.classId,
    this.className,
  });

  @override
  State<_PickerSheet> createState() => _PickerSheetState();
}

class _PickerSheetState extends State<_PickerSheet> {
  late Map<String, dynamic> _designs = Map.of(widget.designs);
  late bool _forClass = widget.classId != null && widget.designs[widget.classId] != null;
  bool _saving = false;

  String get _current => _forClass
      ? ReportDesigns.forClass(_designs, widget.classId)
      : ReportDesigns.normalize(_designs['default']);

  Future<void> _choose(String design) async {
    final next = Map<String, dynamic>.of(_designs);
    if (_forClass && widget.classId != null) {
      next[widget.classId!] = design;
    } else {
      next['default'] = design;
    }
    setState(() => _saving = true);
    try {
      await Supabase.instance.client
          .from('schools')
          .update({'report_designs': next})
          .eq('id', widget.schoolId)
          .timeout(const Duration(seconds: 20));
      ReadThrough.invalidateAll();
      if (!mounted) return;
      setState(() => _designs = next);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: Colors.green,
        content: Text(_forClass
            ? '${widget.className} report sheets now use ${ReportDesigns.label(design)}.'
            : 'Report sheets now use ${ReportDesigns.label(design)}.'),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: Colors.red,
        content: Text(isPremiumRequired(e)
            ? '${friendlyDbMessage(e)} Contact Trideta to upgrade your plan.'
            : e is PostgrestException
                ? friendlyDbMessage(e)
                : 'The design could not be saved. Check your connection and try again.'),
      ));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Back to the school's design for this class.
  Future<void> _clearClass() async {
    if (widget.classId == null) return;
    final next = Map<String, dynamic>.of(_designs)..remove(widget.classId);
    setState(() => _saving = true);
    try {
      await Supabase.instance.client
          .from('schools')
          .update({'report_designs': next})
          .eq('id', widget.schoolId)
          .timeout(const Duration(seconds: 20));
      ReadThrough.invalidateAll();
      if (mounted) {
        setState(() {
          _designs = next;
          _forClass = false;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e is PostgrestException ? friendlyDbMessage(e) : 'Could not save. Try again.'),
        ));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _preview(String design) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text('${ReportDesigns.label(design)} (sample)')),
          body: PdfPreview(
            canChangeOrientation: false,
            canChangePageFormat: false,
            allowPrinting: false,
            allowSharing: false,
            initialPageFormat: PdfPageFormat.a4,
            build: (format) async => buildReportSheet(
              _sample(),
              design,
              await ReportFonts.google(),
              format: format,
            ),
          ),
        ),
      ),
    );
  }

  ReportCardData _sample() {
    const subjects = [
      ('English Language', 32, 46, 'A', 'Excellent'),
      ('Mathematics', 28, 41, 'B', 'Very Good'),
      ('Basic Science', 25, 35, 'C', 'Credit'),
      ('Social Studies', 34, 48, 'A', 'Excellent'),
      ('Civic Education', 22, 30, 'C', 'Credit'),
      ('Computer Studies', 30, 44, 'B', 'Very Good'),
      ('Agricultural Science', 18, 26, 'D', 'Pass'),
      ('French', 27, 40, 'B', 'Very Good'),
    ];
    return ReportCardData(
      schoolName: widget.schoolName,
      brandColorHex: widget.brand,
      studentName: 'Bello Amina',
      admissionNo: 'ADM/0001',
      className: widget.className ?? 'JSS 1',
      session: '2026/2027',
      term: '1st Term',
      headTitle: ReportCardData.headTitleFor(widget.className ?? 'JSS 1'),
      position: 3,
      positionSuffix: 'rd',
      classTotal: 28,
      average: 71.6,
      totalScore: 573,
      teacherRemark: 'A hardworking and respectful student.',
      principalRemark: 'A good result. Keep it up.',
      traits: const {
        'punctuality': 5,
        'neatness': 4,
        'honesty': 5,
        'peer_relationship': 4,
        'manual_dexterity': 3,
      },
      subjects: [
        for (final s in subjects)
          ReportSubject(
            name: s.$1,
            parts: {'ca_assignment': s.$2 ~/ 2, 'ca_midterm': s.$2 - s.$2 ~/ 2, 'exam_score': s.$3},
            total: s.$2 + s.$3,
            grade: s.$4,
            remark: s.$5,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).primaryColor;
    final grey = Colors.grey.shade600;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .85),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Report Sheet Design',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
              const SizedBox(height: 4),
              Text(
                !widget.isAdmin
                    ? 'Only the school admin can change the design.'
                    : widget.premium
                        ? 'Tap a design to use it. Preview shows a sample student.'
                        : 'The new designs are available on the Premium and Enterprise plans. Contact Trideta to upgrade.',
                style: TextStyle(fontSize: 12, color: grey),
              ),
              if (widget.classId != null && widget.isAdmin && widget.premium) ...[
                const SizedBox(height: 12),
                SegmentedButton<bool>(
                  segments: [
                    const ButtonSegment(value: false, label: Text('Whole school')),
                    ButtonSegment(value: true, label: Text('${widget.className} only')),
                  ],
                  selected: {_forClass},
                  onSelectionChanged: _saving ? null : (s) => setState(() => _forClass = s.first),
                ),
                if (_forClass && _designs[widget.classId] != null)
                  TextButton(
                    onPressed: _saving ? null : _clearClass,
                    child: const Text('Use the school design for this class'),
                  ),
              ],
              const SizedBox(height: 8),
              if (_saving) const LinearProgressIndicator(minHeight: 2),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final id in ReportDesigns.all) _option(id, primary, grey),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _option(String id, Color primary, Color grey) {
    final selected = id == _current;
    final locked = ReportDesigns.isPremium(id) && !widget.premium;
    final enabled = widget.isAdmin && !locked && !_saving && !selected;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? primary : Colors.grey.withValues(alpha: .3),
          width: selected ? 2 : 1,
        ),
      ),
      child: ListTile(
        onTap: enabled ? () => _choose(id) : null,
        title: Row(
          children: [
            Text(ReportDesigns.label(id), style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(width: 8),
            if (ReportDesigns.isPremium(id))
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: .2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text('PREMIUM',
                    style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: Colors.brown)),
              ),
            if (selected) ...[
              const SizedBox(width: 8),
              Icon(Icons.check_circle, size: 18, color: primary),
            ],
          ],
        ),
        subtitle: Text(ReportDesigns.description(id), style: TextStyle(fontSize: 12, color: grey)),
        trailing: TextButton(onPressed: () => _preview(id), child: const Text('Preview')),
      ),
    );
  }
}
