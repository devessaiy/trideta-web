import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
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
    premium =
        await supabase.rpc(
          'school_has_feature',
          params: {'p_school_id': schoolId, 'p_feature': 'report_designs'},
        ) ==
        true;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not load the report designs. Check your connection.',
          ),
        ),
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
  late bool _forClass =
      widget.classId != null && widget.designs[widget.classId] != null;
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: TD.success(TD.dark(context)),
          content: Text(
            _forClass
                ? '${widget.className} report sheets now use ${ReportDesigns.label(design)}.'
                : 'Report sheets now use ${ReportDesigns.label(design)}.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: TD.danger(TD.dark(context)),
          content: Text(
            isPremiumRequired(e)
                ? '${friendlyDbMessage(e)} Contact Trideta to upgrade your plan.'
                : e is PostgrestException
                ? friendlyDbMessage(e)
                : 'The design could not be saved. Check your connection and try again.',
          ),
        ),
      );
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is PostgrestException
                  ? friendlyDbMessage(e)
                  : 'Could not save. Try again.',
            ),
          ),
        );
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
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
                  child: THeader(
                    title: '${ReportDesigns.label(design)} sample',
                  ),
                ),
                Expanded(
                  child: PdfPreview(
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
              ],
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
            parts: {
              'ca_assignment': s.$2 ~/ 2,
              'ca_midterm': s.$2 - s.$2 ~/ 2,
              'exam_score': s.$3,
            },
            total: s.$2 + s.$3,
            grade: s.$4,
            remark: s.$5,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * .85,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Report sheet design', style: TD.h(d, size: 20)),
              const SizedBox(height: 6),
              Text(
                !widget.isAdmin
                    ? 'Only the school admin can change the design.'
                    : widget.premium
                    ? 'Tap a design to use it. Preview shows a sample student.'
                    : 'The new designs come with the Premium and Enterprise plans. Contact Trideta to upgrade.',
                style: TD.u(d, size: 13.5),
              ),
              if (widget.classId != null &&
                  widget.isAdmin &&
                  widget.premium) ...[
                const SizedBox(height: 14),
                TSegmented(
                  labels: ['Whole school', '${widget.className} only'],
                  index: _forClass ? 1 : 0,
                  onChanged: (i) {
                    if (!_saving) setState(() => _forClass = i == 1);
                  },
                ),
                if (_forClass && _designs[widget.classId] != null) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TPill(
                      'Use the school design for this class',
                      leading: const Icon(Icons.undo_rounded, size: 16),
                      onTap: _saving ? null : _clearClass,
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 12),
              if (_saving)
                LinearProgressIndicator(
                  minHeight: 2,
                  color: TD.ink(d),
                  backgroundColor: TD.chip(d),
                ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(top: 6),
                  children: [
                    for (final id in ReportDesigns.all) _option(id, d),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _option(String id, bool d) {
    final selected = id == _current;
    final locked = ReportDesigns.isPremium(id) && !widget.premium;
    final enabled = widget.isAdmin && !locked && !_saving && !selected;
    return TCard(
      color: selected ? TD.mint(d) : TD.card(d),
      onTap: enabled ? () => _choose(id) : null,
      child: Row(
        children: [
          TChip(
            icon: locked
                ? Icons.lock_outline_rounded
                : (selected ? Icons.check_rounded : Icons.description_outlined),
            size: 44,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      ReportDesigns.label(id),
                      style: TD.t(d).copyWith(fontSize: 15.5),
                    ),
                    if (ReportDesigns.isPremium(id))
                      const TTag('Premium', tone: TTone.warning),
                    if (selected) const TTag('In use', tone: TTone.success),
                  ],
                ),
                const SizedBox(height: 3),
                Text(ReportDesigns.description(id), style: TD.u(d, size: 12.5)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TPill('Preview', small: true, onTap: () => _preview(id)),
        ],
      ),
    );
  }
}
