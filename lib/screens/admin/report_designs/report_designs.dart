import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'report_card_data.dart';

/// The report sheet layouts. Classic is free; the others are Premium
/// (feature `report_designs`, enforced by the database when saving).
/// A school's choice lives in `schools.report_designs`:
/// `{"default": "modern", "<class id>": "bright", ...}`.
class ReportDesigns {
  static const classic = 'classic';
  static const modern = 'modern';
  static const royal = 'royal';
  static const detailed = 'detailed';
  static const bright = 'bright';
  static const minimal = 'minimal';

  static const all = [classic, modern, royal, detailed, bright, minimal];

  static String normalize(dynamic id) =>
      all.contains(id?.toString()) ? id.toString() : classic;

  static bool isPremium(String id) => id != classic;

  static String label(String id) => switch (id) {
        modern => 'Modern',
        royal => 'Royal',
        detailed => 'Score Breakdown',
        bright => 'Bright',
        minimal => 'Minimal',
        _ => 'Classic',
      };

  static String description(String id) => switch (id) {
        modern =>
          'Bold colour header, summary tiles for average and position, and bar charts for behaviour.',
        royal =>
          'Formal framed certificate style with serif lettering and a faint school crest behind the scores.',
        detailed =>
          'Shows every score part (for example 1st CA, 2nd CA, Exam), the total out of the maximum, and the grading key.',
        bright =>
          'Friendly and colourful, made for nursery and primary pupils. Behaviour is shown as dots.',
        minimal =>
          'Clean black and white. Uses little ink, so it photocopies and prints cheaply.',
        _ => 'The standard Trideta report sheet.',
      };

  /// The design for a class: its own choice, else the school default, else
  /// Classic.
  static String forClass(dynamic designs, String? classId) {
    if (designs is! Map) return classic;
    if (classId != null && designs[classId] != null) {
      return normalize(designs[classId]);
    }
    return normalize(designs['default']);
  }
}

/// The fonts a report sheet uses. Loaded once per app run.
class ReportFonts {
  final pw.Font base, bold, italic, serif, serifBold, arabic, arabicBold;

  const ReportFonts({
    required this.base,
    required this.bold,
    required this.italic,
    required this.serif,
    required this.serifBold,
    required this.arabic,
    required this.arabicBold,
  });

  static Future<ReportFonts>? _google;

  /// Google fonts (downloaded and cached by the printing package).
  static Future<ReportFonts> google() async {
    try {
      return await (_google ??= _loadGoogle());
    } catch (_) {
      _google = null; // a failed download is retried next time
      rethrow;
    }
  }

  static Future<ReportFonts> _loadGoogle() async => ReportFonts(
        base: await PdfGoogleFonts.openSansRegular(),
        bold: await PdfGoogleFonts.openSansBold(),
        italic: await PdfGoogleFonts.openSansItalic(),
        serif: await PdfGoogleFonts.merriweatherRegular(),
        serifBold: await PdfGoogleFonts.merriweatherBold(),
        arabic: await PdfGoogleFonts.notoSansArabicRegular(),
        arabicBold: await PdfGoogleFonts.notoSansArabicBold(),
      );
}

/// Builds the report sheet PDF for one student in the given design.
Future<Uint8List> buildReportSheet(
  ReportCardData d,
  String design,
  ReportFonts fonts, {
  PdfPageFormat format = PdfPageFormat.a4,
}) =>
    reportSheetDocument(d, design, fonts, format: format).save();

/// The laid-out document (tests use it to count pages).
pw.Document reportSheetDocument(
  ReportCardData d,
  String design,
  ReportFonts fonts, {
  PdfPageFormat format = PdfPageFormat.a4,
}) {
  final k = _Kit(d, fonts);
  final doc = pw.Document(
    title: '${d.studentName} - ${d.term} ${d.session}',
    creator: 'Trideta',
  );
  switch (ReportDesigns.normalize(design)) {
    case ReportDesigns.modern:
      _modern(doc, k, format);
    case ReportDesigns.royal:
      _royal(doc, k, format);
    case ReportDesigns.detailed:
      _detailed(doc, k, format);
    case ReportDesigns.bright:
      _bright(doc, k, format);
    case ReportDesigns.minimal:
      _minimal(doc, k, format);
    default:
      _classic(doc, k, format);
  }
  return doc;
}

// =============================================================================
// Shared pieces
// =============================================================================
class _Kit {
  final ReportCardData d;
  final ReportFonts f;
  PdfColor primary = PdfColors.blue900;
  PdfColor accent = PdfColors.blue800;
  PdfColor light = PdfColors.blue100;

  _Kit(this.d, this.f) {
    final hex = (d.brandColorHex ?? '').replaceAll('#', '');
    if (hex.length == 6) {
      final v = int.tryParse(hex, radix: 16);
      if (v != null) {
        final r = (v >> 16) & 0xFF, g = (v >> 8) & 0xFF, b = v & 0xFF;
        primary = PdfColor(r / 255, g / 255, b / 255);
        accent = PdfColor(r * .85 / 255, g * .85 / 255, b * .85 / 255);
        light = PdfColor(
          (r + (255 - r) * .9) / 255,
          (g + (255 - g) * .9) / 255,
          (b + (255 - b) * .9) / 255,
        );
      }
    }
  }

  pw.ThemeData theme({bool serif = false}) => pw.ThemeData.withFont(
        base: serif ? f.serif : f.base,
        bold: serif ? f.serifBold : f.bold,
        italic: serif ? f.serif : f.italic,
        boldItalic: serif ? f.serifBold : f.bold,
        fontFallback: [f.arabic],
      );

  static final _arabic = RegExp(r'[؀-ۿݐ-ݿࢠ-ࣿ]');

  /// Text that switches to the Arabic font and right-to-left when needed.
  pw.Widget t(
    String text, {
    double size = 9,
    bool bold = false,
    bool italic = false,
    PdfColor? color,
    pw.TextAlign? align,
    double? spacing,
    pw.Font? font,
    int? maxLines,
  }) {
    final rtl = _arabic.hasMatch(text);
    return pw.Text(
      text,
      maxLines: maxLines,
      style: pw.TextStyle(
        fontSize: size,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        fontStyle: italic ? pw.FontStyle.italic : pw.FontStyle.normal,
        color: color,
        letterSpacing: spacing,
        font: rtl ? (bold ? f.arabicBold : f.arabic) : font,
        fontFallback: rtl ? [f.base] : [f.arabic],
      ),
      textAlign: align ?? (rtl ? pw.TextAlign.right : null),
      textDirection: rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
    );
  }

  static String n(num? v) {
    if (v == null) return '-';
    return v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);
  }

  static PdfColor gradeColor(String? grade) {
    switch ((grade ?? '').trim().toUpperCase().characters1) {
      case 'A':
        return PdfColor.fromHex('#1B8A4B');
      case 'B':
        return PdfColor.fromHex('#1E6FB8');
      case 'C':
        return PdfColor.fromHex('#B7791F');
      case 'D':
        return PdfColor.fromHex('#D9622B');
      case 'E':
      case 'F':
        return PdfColor.fromHex('#C53030');
      default:
        return PdfColors.grey700;
    }
  }

  pw.Widget logo(double size, {bool circle = false, PdfColor? bg}) {
    if (d.logo == null) return pw.SizedBox(width: size, height: size);
    return pw.Container(
      width: size,
      height: size,
      padding: pw.EdgeInsets.all(bg == null ? 0 : size * .1),
      decoration: pw.BoxDecoration(
        color: bg,
        shape: circle ? pw.BoxShape.circle : pw.BoxShape.rectangle,
      ),
      child: pw.Image(d.logo!, fit: pw.BoxFit.contain),
    );
  }

  pw.Widget photo(double w, double h,
      {PdfColor? border, double radius = 6, bool circle = false}) {
    final deco = pw.BoxDecoration(
      color: PdfColors.grey200,
      border: border == null ? null : pw.Border.all(color: border, width: 2),
      borderRadius: circle ? null : pw.BorderRadius.circular(radius),
      shape: circle ? pw.BoxShape.circle : pw.BoxShape.rectangle,
      image: d.photo == null
          ? null
          : pw.DecorationImage(image: d.photo!, fit: pw.BoxFit.cover),
    );
    return pw.Container(
      width: w,
      height: h,
      decoration: deco,
      alignment: pw.Alignment.center,
      child: d.photo == null
          ? t('PHOTO', size: 7, color: PdfColors.grey500, bold: true)
          : null,
    );
  }

  /// 1 for a normal class; smaller when there are many subjects.
  double get density {
    final n = d.subjects.length;
    if (n <= 12) return 1;
    if (n <= 15) return .75;
    return .5;
  }

  String remarkOr(String? r) =>
      (r == null || r.trim().isEmpty) ? 'Awaiting remark.' : r.trim();

  /// A table cell.
  pw.Widget cell(
    String text, {
    double size = 9,
    bool bold = false,
    bool italic = false,
    PdfColor? color,
    bool left = false,
    double v = 4,
    double h = 6,
  }) =>
      pw.Padding(
        padding: pw.EdgeInsets.symmetric(vertical: v, horizontal: h),
        child: t(
          text,
          size: size,
          bold: bold,
          italic: italic,
          color: color,
          align: left ? null : pw.TextAlign.center,
        ),
      );

  /// Subject table: Subject | CA | Exam | Total | Grade | Remark.
  pw.Widget scoreTable({
    required PdfColor headBg,
    required PdfColor headText,
    PdfColor? stripe,
    PdfColor line = PdfColors.grey300,
    bool verticalLines = true,
    bool gradePills = false,
    PdfColor? totalColor,
    double size = 9,
    double rowPad = 4,
    pw.BoxBorder? outer,
    double radius = 0,
    bool upper = true,
    bool clearRows = false,
  }) {
    String hd(String s) => upper ? s.toUpperCase() : s;
    // Many subjects: tighter rows so the sheet stays on one page.
    rowPad = rowPad * density;
    if (d.subjects.length > 15) size = size - .5;
    final rows = <pw.TableRow>[
      pw.TableRow(
        decoration: pw.BoxDecoration(color: headBg),
        children: [
          cell(hd('Subject'), bold: true, color: headText, left: true, size: size, v: rowPad + 1),
          cell(hd('CA'), bold: true, color: headText, size: size, v: rowPad + 1),
          cell(hd('Exam'), bold: true, color: headText, size: size, v: rowPad + 1),
          cell(hd('Total'), bold: true, color: headText, size: size, v: rowPad + 1),
          cell(hd('Grade'), bold: true, color: headText, size: size, v: rowPad + 1),
          cell(hd('Remark'), bold: true, color: headText, size: size, v: rowPad + 1),
        ],
      ),
    ];
    for (var i = 0; i < d.subjects.length; i++) {
      final s = d.subjects[i];
      rows.add(
        pw.TableRow(
          decoration: clearRows
              ? null
              : pw.BoxDecoration(
                  color: stripe != null && i.isOdd ? stripe : PdfColors.white,
                ),
          verticalAlignment: pw.TableCellVerticalAlignment.middle,
          children: [
            cell(s.name, left: true, size: size, v: rowPad),
            cell(n(s.caTotal), size: size, v: rowPad),
            cell(n(s.exam), size: size, v: rowPad),
            cell(n(s.total), bold: true, color: totalColor ?? primary, size: size, v: rowPad),
            gradePills
                ? pw.Center(child: gradePill(s.grade, size))
                : cell(s.grade ?? '-', bold: true, size: size, v: rowPad),
            cell(s.remark ?? '-', italic: true, size: size - 1, v: rowPad),
          ],
        ),
      );
    }
    if (d.subjects.isEmpty) {
      rows.add(pw.TableRow(children: [
        cell('No scores recorded', italic: true, left: true, size: size),
        for (var i = 0; i < 5; i++) cell('', size: size),
      ]));
    }
    final table = pw.Table(
      border: pw.TableBorder(
        horizontalInside: pw.BorderSide(color: line, width: .5),
        verticalInside: verticalLines
            ? pw.BorderSide(color: line, width: .5)
            : pw.BorderSide.none,
      ),
      columnWidths: const {
        0: pw.FlexColumnWidth(3.2),
        1: pw.FlexColumnWidth(1),
        2: pw.FlexColumnWidth(1),
        3: pw.FlexColumnWidth(1.1),
        4: pw.FlexColumnWidth(1),
        5: pw.FlexColumnWidth(1.9),
      },
      children: rows,
    );
    if (outer == null) return table;
    return pw.Container(
      decoration: pw.BoxDecoration(
        border: outer,
        borderRadius: radius > 0 ? pw.BorderRadius.circular(radius) : null,
      ),
      child: radius > 0
          ? pw.ClipRRect(horizontalRadius: radius, verticalRadius: radius, child: table)
          : table,
    );
  }

  pw.Widget gradePill(String? grade, [double size = 9]) => pw.Container(
        margin: const pw.EdgeInsets.symmetric(vertical: 2),
        padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
        decoration: pw.BoxDecoration(
          color: gradeColor(grade),
          borderRadius: pw.BorderRadius.circular(8),
        ),
        child: t(grade ?? '-', size: size - .5, bold: true, color: PdfColors.white),
      );

  /// Signature line with a caption.
  pw.Widget signature(String caption,
      {PdfColor line = PdfColors.grey700, double width = 150, bool date = true}) {
    return pw.Column(
      children: [
        pw.Container(
          width: width,
          height: 26,
          decoration: pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(color: line, width: 1)),
          ),
        ),
        pw.SizedBox(height: 4),
        t(caption, size: 8, bold: true, color: PdfColors.grey700),
        if (date) ...[
          pw.SizedBox(height: 2),
          t('Date: _______________', size: 7, color: PdfColors.grey600),
        ],
      ],
    );
  }

  pw.Widget footer(PdfColor color) => pw.Center(
        child: t(
          'This is an official document generated by the school management system',
          size: 7,
          italic: true,
          color: color,
        ),
      );

  List<MapEntry<String, int?>> get traits => [
        for (final e in ReportCardData.traitLabels.entries)
          MapEntry(e.value, d.traits[e.key]),
      ];

  /// A label over a value (used for the details grids).
  pw.Widget field(String label, String value,
      {PdfColor? valueColor, double size = 9, bool upperLabel = false}) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        t(upperLabel ? label.toUpperCase() : label,
            size: size - 2, color: PdfColors.grey600, spacing: upperLabel ? .6 : null),
        pw.SizedBox(height: 1.5),
        t(value, size: size, bold: true, color: valueColor, maxLines: 2),
      ],
    );
  }
}

extension on String {
  String get characters1 => isEmpty ? '' : substring(0, 1);
}

// =============================================================================
// 1. Classic (free): the original Trideta report sheet
// =============================================================================
void _classic(pw.Document doc, _Kit k, PdfPageFormat format) {
  final d = k.d;
  pw.Widget kv(String label, String value, {bool brand = false}) => pw.Row(
        mainAxisSize: pw.MainAxisSize.min,
        children: [
          k.t('$label: ', size: 9, color: PdfColors.grey700),
          k.t(value, size: 9, bold: true, color: brand ? k.primary : null),
        ],
      );

  doc.addPage(
    pw.MultiPage(
      pageFormat: format,
      theme: k.theme(),
      margin: const pw.EdgeInsets.symmetric(vertical: 24, horizontal: 30),
      build: (_) => [
        pw.Container(
          height: 3,
          decoration: pw.BoxDecoration(
            gradient: pw.LinearGradient(colors: [k.primary, k.accent, k.primary]),
          ),
        ),
        pw.SizedBox(height: 12),
        pw.Center(
          child: pw.Column(
            children: [
              if (d.logo != null)
                pw.Padding(padding: const pw.EdgeInsets.only(bottom: 6), child: k.logo(50)),
              k.t(d.schoolName.toUpperCase(),
                  size: 20, bold: true, color: k.primary, spacing: 1.2, align: pw.TextAlign.center),
              pw.SizedBox(height: 4),
              if (d.schoolAddress != null)
                k.t(d.schoolAddress!, size: 9, color: PdfColors.grey800, align: pw.TextAlign.center),
              if (d.schoolPhone != null)
                k.t('Tel: ${d.schoolPhone}', size: 9, color: PdfColors.grey700),
            ],
          ),
        ),
        pw.SizedBox(height: 12),
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.symmetric(vertical: 8, horizontal: 20),
          decoration: pw.BoxDecoration(
            gradient: pw.LinearGradient(colors: [k.primary, k.accent]),
            borderRadius: pw.BorderRadius.circular(6),
          ),
          child: k.t('OFFICIAL TERMINAL REPORT CARD',
              size: 13, bold: true, color: PdfColors.white, spacing: 1.5, align: pw.TextAlign.center),
        ),
        pw.SizedBox(height: 8),
        pw.Container(height: 2, color: k.light),
        pw.SizedBox(height: 10),
        pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            color: k.light,
            border: pw.Border.all(color: k.primary, width: 1.5),
            borderRadius: pw.BorderRadius.circular(8),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Row(
                  children: [
                    if (d.photo != null)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(right: 12),
                        child: k.photo(50, 50, border: k.primary),
                      ),
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          kv('Name', d.studentName, brand: true),
                          pw.SizedBox(height: 3),
                          kv('Admission No', d.admissionNo),
                          pw.SizedBox(height: 3),
                          kv('Class', d.className),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  kv('Session', d.session),
                  pw.SizedBox(height: 3),
                  kv('Term', d.term),
                  pw.SizedBox(height: 3),
                  kv('Position', d.positionText, brand: true),
                  pw.SizedBox(height: 3),
                  kv('Average', d.averageText, brand: true),
                ],
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 10),
        k.scoreTable(
          headBg: k.primary,
          headText: PdfColors.white,
          stripe: k.light,
          outer: pw.Border.all(color: k.primary, width: 1.5),
          radius: 6,
        ),
        pw.SizedBox(height: 10),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              flex: 2,
              child: pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: k.primary, width: 1.5),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    k.t('AFFECTIVE DOMAIN (1-5)', size: 9, bold: true, color: k.primary),
                    pw.SizedBox(height: 8),
                    for (final e in k.traits)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(bottom: 4),
                        child: pw.Row(
                          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                          children: [
                            k.t(e.key, size: 9),
                            pw.Container(
                              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                              decoration: pw.BoxDecoration(
                                color: k.light,
                                borderRadius: pw.BorderRadius.circular(4),
                                border: pw.Border.all(color: k.primary, width: .5),
                              ),
                              child: k.t(e.value?.toString() ?? '-',
                                  size: 9, bold: true, color: k.primary),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            pw.SizedBox(width: 15),
            pw.Expanded(
              flex: 3,
              child: pw.Column(
                children: [
                  _remarkBox(k, "Form Master's Remark", d.teacherRemark, k.primary),
                  pw.SizedBox(height: 8),
                  _remarkBox(k, "${d.headTitle}'s Remark", d.principalRemark, k.primary),
                ],
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Container(
          padding: const pw.EdgeInsets.fromLTRB(20, 4, 20, 8),
          decoration: pw.BoxDecoration(color: k.light, borderRadius: pw.BorderRadius.circular(6)),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              k.signature("Class Teacher's Signature"),
              k.signature("${d.headTitle}'s Signature"),
            ],
          ),
        ),
        pw.SizedBox(height: 10),
        k.footer(PdfColors.grey500),
      ],
    ),
  );
}

pw.Widget _remarkBox(_Kit k, String title, String? remark, PdfColor color,
    {PdfColor bg = PdfColors.grey50, double radius = 6}) {
  return pw.Container(
    width: double.infinity,
    padding: const pw.EdgeInsets.all(8),
    decoration: pw.BoxDecoration(
      color: bg,
      border: pw.Border.all(color: color, width: 1),
      borderRadius: pw.BorderRadius.circular(radius),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        k.t(title, size: 9, bold: true, color: color),
        pw.SizedBox(height: 4),
        k.t(k.remarkOr(remark), size: 9, italic: true, color: PdfColors.grey800),
      ],
    ),
  );
}

// =============================================================================
// 2. Modern: colour header band, summary tiles, behaviour bars
// =============================================================================
void _modern(pw.Document doc, _Kit k, PdfPageFormat format) {
  final d = k.d;

  pw.Widget tile(String label, String value) => pw.Expanded(
        child: pw.Container(
          margin: const pw.EdgeInsets.symmetric(horizontal: 4),
          padding: const pw.EdgeInsets.symmetric(vertical: 8, horizontal: 10),
          decoration: pw.BoxDecoration(
            color: k.light,
            borderRadius: pw.BorderRadius.circular(10),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              k.t(label.toUpperCase(), size: 6.5, color: PdfColors.grey700, spacing: .8, bold: true),
              pw.SizedBox(height: 3),
              k.t(value, size: 14, bold: true, color: k.primary),
            ],
          ),
        ),
      );

  pw.Widget bar(String label, int? v) {
    final filled = (v ?? 0).clamp(0, 5);
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 6),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              k.t(label, size: 8),
              k.t(v == null ? '-' : '$v/5', size: 8, bold: true, color: k.primary),
            ],
          ),
          pw.SizedBox(height: 2),
          pw.ClipRRect(
            horizontalRadius: 2,
            verticalRadius: 2,
            child: pw.Row(children: [
              if (filled > 0)
                pw.Expanded(flex: filled, child: pw.Container(height: 4, color: k.primary)),
              if (filled < 5)
                pw.Expanded(
                    flex: 5 - filled, child: pw.Container(height: 4, color: PdfColors.grey200)),
            ]),
          ),
        ],
      ),
    );
  }

  doc.addPage(
    pw.MultiPage(
      pageTheme: pw.PageTheme(
        pageFormat: format,
        theme: k.theme(),
        margin: const pw.EdgeInsets.fromLTRB(28, 0, 28, 22),
      ),
      build: (_) => [
        // Header band
        pw.Container(
          padding: const pw.EdgeInsets.fromLTRB(18, 20, 18, 16),
          decoration: pw.BoxDecoration(
            gradient: pw.LinearGradient(
              colors: [k.primary, k.accent],
              begin: pw.Alignment.topLeft,
              end: pw.Alignment.bottomRight,
            ),
            borderRadius: const pw.BorderRadius.only(
              bottomLeft: pw.Radius.circular(18),
              bottomRight: pw.Radius.circular(18),
            ),
          ),
          child: pw.Row(
            children: [
              if (d.logo != null) ...[
                k.logo(52, circle: true, bg: PdfColors.white),
                pw.SizedBox(width: 12),
              ],
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    k.t(d.schoolName, size: 17, bold: true, color: PdfColors.white, maxLines: 2),
                    if (d.schoolAddress != null) ...[
                      pw.SizedBox(height: 2),
                      k.t(d.schoolAddress!, size: 8, color: PdfColors.white),
                    ],
                    if (d.schoolPhone != null)
                      k.t('Tel: ${d.schoolPhone}', size: 8, color: PdfColors.white),
                  ],
                ),
              ),
              pw.SizedBox(width: 10),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  k.t('REPORT CARD', size: 11, bold: true, color: PdfColors.white, spacing: 2),
                  pw.SizedBox(height: 3),
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: pw.BoxDecoration(
                      color: PdfColors.white,
                      borderRadius: pw.BorderRadius.circular(8),
                    ),
                    child: k.t('${d.term}  |  ${d.session}', size: 8, bold: true, color: k.primary),
                  ),
                ],
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 14),
        // Student
        pw.Row(
          children: [
            k.photo(58, 58, border: k.primary, radius: 12),
            pw.SizedBox(width: 12),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  k.t(d.studentName, size: 15, bold: true, maxLines: 2),
                  pw.SizedBox(height: 4),
                  pw.Row(children: [
                    _chip(k, 'Adm. No: ${d.admissionNo}'),
                    pw.SizedBox(width: 6),
                    _chip(k, 'Class: ${d.className}'),
                  ]),
                ],
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 12),
        pw.Row(children: [
          tile('Average', d.averageText),
          tile('Position', d.position == null || d.position! <= 0
              ? 'N/A'
              : '${d.position}${d.positionSuffix}'),
          tile('In class', d.classTotal > 0 ? '${d.classTotal}' : '-'),
          tile('Subjects', '${d.subjects.length}'),
        ]),
        pw.SizedBox(height: 12),
        k.scoreTable(
          headBg: k.light,
          headText: k.primary,
          stripe: PdfColor.fromHex('#F7F8FA'),
          line: PdfColors.grey200,
          verticalLines: false,
          gradePills: true,
          rowPad: 4.5,
          outer: pw.Border.all(color: PdfColors.grey300, width: .8),
          radius: 10,
        ),
        pw.SizedBox(height: 12),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              flex: 2,
              child: pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300, width: .8),
                  borderRadius: pw.BorderRadius.circular(10),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    k.t('BEHAVIOUR', size: 8, bold: true, color: k.primary, spacing: 1),
                    pw.SizedBox(height: 8),
                    for (final e in k.traits) bar(e.key, e.value),
                  ],
                ),
              ),
            ),
            pw.SizedBox(width: 12),
            pw.Expanded(
              flex: 3,
              child: pw.Column(children: [
                _accentRemark(k, "Class teacher's remark", d.teacherRemark),
                pw.SizedBox(height: 8),
                _accentRemark(k, "${d.headTitle}'s remark", d.principalRemark),
              ]),
            ),
          ],
        ),
        pw.SizedBox(height: 18),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
          children: [
            k.signature('Class Teacher', line: k.primary),
            k.signature(d.headTitle, line: k.primary),
          ],
        ),
        pw.SizedBox(height: 10),
        k.footer(PdfColors.grey500),
      ],
    ),
  );
}

pw.Widget _chip(_Kit k, String text) => pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: pw.BoxDecoration(
        color: k.light,
        borderRadius: pw.BorderRadius.circular(10),
      ),
      child: k.t(text, size: 8, bold: true, color: k.primary),
    );

pw.Widget _accentRemark(_Kit k, String title, String? remark) => pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: pw.BoxDecoration(
        color: PdfColor.fromHex('#F7F8FA'),
        border: pw.Border(left: pw.BorderSide(color: k.primary, width: 3)),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          k.t(title.toUpperCase(), size: 7, bold: true, color: k.primary, spacing: .8),
          pw.SizedBox(height: 4),
          k.t(k.remarkOr(remark), size: 9, italic: true, color: PdfColors.grey800),
        ],
      ),
    );

// =============================================================================
// 3. Royal: framed, serif, formal certificate look
// =============================================================================
void _royal(pw.Document doc, _Kit k, PdfPageFormat format) {
  final d = k.d;
  final gold = PdfColor.fromHex('#B08D3C');
  final ink = PdfColor.fromHex('#2B2B2B');

  pw.Widget ornament() => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.center,
        children: [
          pw.Container(width: 70, height: .8, color: gold),
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(horizontal: 6),
            child: pw.Transform.rotate(
              angle: 0.785,
              child: pw.Container(width: 5, height: 5, color: gold),
            ),
          ),
          pw.Container(width: 70, height: .8, color: gold),
        ],
      );

  pw.Widget infoRow(String a, String av, String b, String bv, {bool last = false}) =>
      pw.Container(
        decoration: pw.BoxDecoration(
          border: last
              ? null
              : const pw.Border(bottom: pw.BorderSide(color: PdfColors.grey400, width: .5)),
        ),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(flex: 11, child: k.cell(a, left: true, size: 8, color: PdfColors.grey700)),
            pw.Expanded(flex: 20, child: k.cell(av, left: true, size: 9, bold: true, color: ink)),
            pw.Expanded(flex: 10, child: k.cell(b, left: true, size: 8, color: PdfColors.grey700)),
            pw.Expanded(flex: 13, child: k.cell(bv, left: true, size: 9, bold: true, color: ink)),
          ],
        ),
      );

  doc.addPage(
    pw.MultiPage(
      pageTheme: pw.PageTheme(
        pageFormat: format,
        theme: k.theme(serif: true),
        margin: const pw.EdgeInsets.fromLTRB(42, 36, 42, 34),
        buildBackground: (ctx) => pw.FullPage(
          ignoreMargins: true,
          child: pw.Stack(children: [
            pw.Positioned.fill(
              child: pw.Container(
                margin: const pw.EdgeInsets.all(16),
                decoration: pw.BoxDecoration(border: pw.Border.all(color: k.primary, width: 2.5)),
              ),
            ),
            pw.Positioned.fill(
              child: pw.Container(
                margin: const pw.EdgeInsets.all(22),
                decoration: pw.BoxDecoration(border: pw.Border.all(color: gold, width: .8)),
              ),
            ),
            if (d.logo != null)
              pw.Center(
                child: pw.Opacity(opacity: .06, child: k.logo(300)),
              ),
          ]),
        ),
      ),
      build: (_) => [
        pw.Center(
          child: pw.Column(children: [
            if (d.logo != null) k.logo(48),
            pw.SizedBox(height: 6),
            k.t(d.schoolName.toUpperCase(),
                size: 18, bold: true, color: k.primary, spacing: 1.5, align: pw.TextAlign.center),
            if (d.schoolAddress != null) ...[
              pw.SizedBox(height: 3),
              k.t(d.schoolAddress!, size: 8.5, color: PdfColors.grey800, italic: true, align: pw.TextAlign.center),
            ],
            if (d.schoolPhone != null)
              k.t('Tel: ${d.schoolPhone}', size: 8.5, color: PdfColors.grey800),
            pw.SizedBox(height: 8),
            ornament(),
            pw.SizedBox(height: 6),
            k.t('STATEMENT OF RESULT', size: 13, bold: true, color: gold, spacing: 3),
            k.t('${d.term}, ${d.session} Academic Session', size: 9, italic: true, color: ink),
          ]),
        ),
        pw.SizedBox(height: 10),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Container(
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey400, width: .5),
                ),
                child: pw.Column(
                  children: [
                    infoRow('Name', d.studentName, 'Position', d.positionText),
                    infoRow('Admission No', d.admissionNo, 'Average', d.averageText),
                    infoRow('Class', d.className, 'Total Score', _Kit.n(d.totalScore),
                        last: true),
                  ],
                ),
              ),
            ),
            pw.SizedBox(width: 10),
            k.photo(62, 72, border: gold, radius: 2),
          ],
        ),
        pw.SizedBox(height: 12),
        k.scoreTable(
          headBg: k.primary,
          headText: PdfColors.white,
          line: PdfColors.grey400,
          totalColor: ink,
          outer: pw.Border.all(color: k.primary, width: 1),
          upper: true,
          clearRows: true, // the crest watermark shows through
        ),
        pw.SizedBox(height: 10),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              flex: 2,
              child: pw.Table(
                border: pw.TableBorder.all(color: PdfColors.grey400, width: .5),
                columnWidths: const {
                  0: pw.FlexColumnWidth(1.6),
                  1: pw.FlexColumnWidth(1),
                },
                children: [
                  pw.TableRow(
                    decoration: pw.BoxDecoration(color: k.light),
                    children: [
                      k.cell('Conduct', left: true, bold: true, size: 8.5, color: k.primary),
                      k.cell('Rating (1-5)', bold: true, size: 8.5, color: k.primary),
                    ],
                  ),
                  for (final e in k.traits)
                    pw.TableRow(children: [
                      k.cell(e.key, left: true, size: 8.5, v: 2.5),
                      k.cell(e.value?.toString() ?? '-', bold: true, size: 8.5, v: 2.5),
                    ]),
                ],
              ),
            ),
            pw.SizedBox(width: 12),
            pw.Expanded(
              flex: 3,
              child: pw.Column(children: [
                _remarkBox(k, "Form Master's Remark", d.teacherRemark, k.primary,
                    bg: PdfColors.white, radius: 0),
                pw.SizedBox(height: 8),
                _remarkBox(k, "${d.headTitle}'s Remark", d.principalRemark, k.primary,
                    bg: PdfColors.white, radius: 0),
              ]),
            ),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            k.signature("Form Master", line: ink, width: 130),
            pw.Container(
              width: 54,
              height: 54,
              alignment: pw.Alignment.center,
              decoration: pw.BoxDecoration(
                shape: pw.BoxShape.circle,
                border: pw.Border.all(color: gold, width: 1),
              ),
              child: k.t('SCHOOL\nSTAMP', size: 6.5, color: gold, align: pw.TextAlign.center, spacing: 1),
            ),
            k.signature(d.headTitle, line: ink, width: 130),
          ],
        ),
        pw.SizedBox(height: 10),
        k.footer(PdfColors.grey600),
      ],
    ),
  );
}

// =============================================================================
// 4. Score Breakdown: every score part, total out of maximum, grading key
// =============================================================================
void _detailed(pw.Document doc, _Kit k, PdfPageFormat format) {
  final d = k.d;
  final parts = d.parts;
  final maxTotal = d.subjects.length * 100;
  final obtained = d.subjects.fold<num>(0, (a, s) => a + (s.total ?? 0));

  final head = <pw.Widget>[
    k.cell('SUBJECT', bold: true, color: PdfColors.white, left: true, size: 8),
    for (final p in parts)
      k.cell('${p.label.toUpperCase()}\n(${_Kit.n(p.max)})',
          bold: true, color: PdfColors.white, size: 6.5, h: 1.5),
    k.cell('TOTAL\n(100)', bold: true, color: PdfColors.white, size: 7),
    k.cell('GRADE', bold: true, color: PdfColors.white, size: 7),
    k.cell('REMARK', bold: true, color: PdfColors.white, size: 7),
  ];
  final widths = <int, pw.TableColumnWidth>{0: const pw.FlexColumnWidth(3)};
  for (var i = 0; i < parts.length; i++) {
    widths[i + 1] = const pw.FlexColumnWidth(1);
  }
  widths[parts.length + 1] = const pw.FlexColumnWidth(1.1);
  widths[parts.length + 2] = const pw.FlexColumnWidth(.9);
  widths[parts.length + 3] = const pw.FlexColumnWidth(1.6);

  final rows = <pw.TableRow>[
    pw.TableRow(
      decoration: pw.BoxDecoration(color: k.primary),
      verticalAlignment: pw.TableCellVerticalAlignment.middle,
      children: head,
    ),
    for (var i = 0; i < d.subjects.length; i++)
      pw.TableRow(
        decoration: pw.BoxDecoration(color: i.isOdd ? k.light : PdfColors.white),
        verticalAlignment: pw.TableCellVerticalAlignment.middle,
        children: [
          k.cell(d.subjects[i].name, left: true, size: 8.5, v: 3.5),
          for (final p in parts) k.cell(_Kit.n(d.subjects[i].parts[p.key]), size: 8.5, v: 3.5),
          k.cell(_Kit.n(d.subjects[i].total), bold: true, color: k.primary, size: 8.5, v: 3.5),
          k.cell(d.subjects[i].grade ?? '-', bold: true,
              color: _Kit.gradeColor(d.subjects[i].grade), size: 8.5, v: 3.5),
          k.cell(d.subjects[i].remark ?? '-', italic: true, size: 7.5, v: 3.5),
        ],
      ),
    pw.TableRow(
      decoration: pw.BoxDecoration(color: PdfColors.grey200),
      children: [
        k.cell('TOTAL OBTAINED', bold: true, left: true, size: 8),
        for (final _ in parts) k.cell('', size: 8),
        k.cell(_Kit.n(obtained), bold: true, color: k.primary, size: 8.5),
        k.cell('of', size: 7.5, color: PdfColors.grey700),
        k.cell(_Kit.n(maxTotal), bold: true, size: 8.5),
      ],
    ),
  ];

  const scale = [
    ('A', '75 - 100', 'Excellent'),
    ('B', '65 - 74', 'Very Good'),
    ('C', '50 - 64', 'Credit'),
    ('D', '40 - 49', 'Pass'),
    ('E', '35 - 39', 'Poor'),
    ('F', '0 - 34', 'Fail'),
  ];

  doc.addPage(
    pw.MultiPage(
      pageFormat: format,
      theme: k.theme(),
      margin: const pw.EdgeInsets.symmetric(vertical: 22, horizontal: 26),
      build: (_) => [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            if (d.logo != null) ...[k.logo(46), pw.SizedBox(width: 10)],
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  k.t(d.schoolName.toUpperCase(), size: 15, bold: true, color: k.primary, maxLines: 2),
                  if (d.schoolAddress != null) k.t(d.schoolAddress!, size: 8, color: PdfColors.grey700),
                  if (d.schoolPhone != null) k.t('Tel: ${d.schoolPhone}', size: 8, color: PdfColors.grey700),
                ],
              ),
            ),
            pw.SizedBox(width: 10),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: k.primary, width: 1.2),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  k.t('TERMINAL REPORT', size: 9, bold: true, color: k.primary, spacing: 1),
                  k.t('${d.term}  ${d.session}', size: 8, color: PdfColors.grey800),
                ],
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 8),
        pw.Container(height: 2, color: k.primary),
        pw.SizedBox(height: 8),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            k.photo(52, 60, border: k.primary, radius: 3),
            pw.SizedBox(width: 10),
            pw.Expanded(
              child: pw.Table(
                children: [
                  pw.TableRow(children: [
                    k.field('Student', d.studentName, upperLabel: true),
                    k.field('Admission No', d.admissionNo, upperLabel: true),
                    k.field('Class', d.className, upperLabel: true),
                  ]),
                  pw.TableRow(children: [pw.SizedBox(height: 6), pw.SizedBox(), pw.SizedBox()]),
                  pw.TableRow(children: [
                    k.field('Position', d.positionText, valueColor: k.primary, upperLabel: true),
                    k.field('Average', d.averageText, valueColor: k.primary, upperLabel: true),
                    k.field('Total Score', '${_Kit.n(obtained)} / ${_Kit.n(maxTotal)}',
                        valueColor: k.primary, upperLabel: true),
                  ]),
                ],
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey400, width: .5),
          columnWidths: widths,
          children: rows,
        ),
        pw.SizedBox(height: 10),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              flex: 5,
              child: pw.Table(
                border: pw.TableBorder.all(color: PdfColors.grey400, width: .5),
                children: [
                  pw.TableRow(
                    decoration: pw.BoxDecoration(color: k.light),
                    children: [
                      for (final e in k.traits) k.cell(e.key, size: 7, bold: true, color: k.primary),
                    ],
                  ),
                  pw.TableRow(children: [
                    for (final e in k.traits) k.cell(e.value?.toString() ?? '-', bold: true, size: 9),
                  ]),
                ],
              ),
            ),
            pw.SizedBox(width: 10),
            pw.Expanded(
              flex: 3,
              child: pw.Table(
                border: pw.TableBorder.all(color: PdfColors.grey400, width: .5),
                children: [
                  pw.TableRow(
                    decoration: pw.BoxDecoration(color: k.light),
                    children: [
                      k.cell('Grade', size: 7, bold: true, color: k.primary),
                      k.cell('Score', size: 7, bold: true, color: k.primary),
                      k.cell('Meaning', size: 7, bold: true, color: k.primary),
                    ],
                  ),
                  for (final g in scale)
                    pw.TableRow(children: [
                      k.cell(g.$1, size: 7, bold: true, color: _Kit.gradeColor(g.$1), v: 1.5),
                      k.cell(g.$2, size: 7, v: 1.5),
                      k.cell(g.$3, size: 7, v: 1.5),
                    ]),
                ],
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 8),
        _remarkBox(k, "Form Master's Remark", d.teacherRemark, k.primary, radius: 3),
        pw.SizedBox(height: 6),
        _remarkBox(k, "${d.headTitle}'s Remark", d.principalRemark, k.primary, radius: 3),
        pw.SizedBox(height: 16),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            k.signature("Form Master's Signature", width: 140),
            k.signature("${d.headTitle}'s Signature", width: 140),
          ],
        ),
        pw.SizedBox(height: 8),
        k.footer(PdfColors.grey500),
      ],
    ),
  );
}

// =============================================================================
// 5. Bright: friendly and colourful, for nursery and primary pupils
// =============================================================================
void _bright(pw.Document doc, _Kit k, PdfPageFormat format) {
  final d = k.d;
  final sun = PdfColor.fromHex('#FFB703');
  final sky = PdfColor.fromHex('#E8F4FD');
  final mint = PdfColor.fromHex('#E6F7EE');
  final peach = PdfColor.fromHex('#FFF1E6');
  final dotColors = [
    PdfColor.fromHex('#EF476F'),
    PdfColor.fromHex('#F78C6B'),
    PdfColor.fromHex('#FFD166'),
    PdfColor.fromHex('#06D6A0'),
    PdfColor.fromHex('#118AB2'),
  ];

  pw.Widget dots(int? v) => pw.Row(
        mainAxisSize: pw.MainAxisSize.min,
        children: [
          for (var i = 0; i < 5; i++)
            pw.Container(
              width: 8,
              height: 8,
              margin: const pw.EdgeInsets.only(left: 2.5),
              decoration: pw.BoxDecoration(
                shape: pw.BoxShape.circle,
                color: (v ?? 0) > i ? dotColors[i] : PdfColors.grey200,
              ),
            ),
        ],
      );

  pw.Widget bubble(String label, String value, PdfColor bg) => pw.Expanded(
        child: pw.Container(
          margin: const pw.EdgeInsets.symmetric(horizontal: 3),
          padding: const pw.EdgeInsets.symmetric(vertical: 7, horizontal: 8),
          decoration: pw.BoxDecoration(color: bg, borderRadius: pw.BorderRadius.circular(14)),
          child: pw.Column(children: [
            k.t(value, size: 13, bold: true, color: k.primary, align: pw.TextAlign.center),
            k.t(label, size: 7.5, color: PdfColors.grey700, align: pw.TextAlign.center),
          ]),
        ),
      );

  doc.addPage(
    pw.MultiPage(
      pageTheme: pw.PageTheme(
        pageFormat: format,
        theme: k.theme(),
        margin: const pw.EdgeInsets.fromLTRB(28, 26, 28, 22),
        buildBackground: (ctx) => pw.FullPage(
          ignoreMargins: true,
          child: pw.Stack(children: [
            pw.Positioned(
              right: -40,
              top: -40,
              child: pw.Container(
                width: 150,
                height: 150,
                decoration: pw.BoxDecoration(shape: pw.BoxShape.circle, color: sky),
              ),
            ),
            pw.Positioned(
              left: -30,
              bottom: -30,
              child: pw.Container(
                width: 110,
                height: 110,
                decoration: pw.BoxDecoration(shape: pw.BoxShape.circle, color: peach),
              ),
            ),
          ]),
        ),
      ),
      build: (_) => [
        pw.Row(
          children: [
            if (d.logo != null) ...[k.logo(48), pw.SizedBox(width: 10)],
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  k.t(d.schoolName, size: 16, bold: true, color: k.primary, maxLines: 2),
                  if (d.schoolAddress != null) k.t(d.schoolAddress!, size: 8, color: PdfColors.grey700),
                  if (d.schoolPhone != null) k.t('Tel: ${d.schoolPhone}', size: 8, color: PdfColors.grey700),
                ],
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Container(
          padding: const pw.EdgeInsets.all(12),
          decoration: pw.BoxDecoration(
            color: k.primary,
            borderRadius: pw.BorderRadius.circular(18),
          ),
          child: pw.Row(
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.all(3),
                decoration: pw.BoxDecoration(shape: pw.BoxShape.circle, color: sun),
                child: k.photo(62, 62, circle: true),
              ),
              pw.SizedBox(width: 12),
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    k.t('MY REPORT CARD', size: 9, bold: true, color: sun, spacing: 2),
                    pw.SizedBox(height: 2),
                    k.t(d.studentName, size: 16, bold: true, color: PdfColors.white, maxLines: 2),
                    pw.SizedBox(height: 3),
                    k.t('${d.className}   |   Adm. No: ${d.admissionNo}', size: 8.5, color: PdfColors.white),
                    k.t('${d.term}, ${d.session}', size: 8.5, color: PdfColors.white),
                  ],
                ),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 10),
        pw.Row(children: [
          bubble('Average', d.averageText, sky),
          bubble('Position', d.position == null || d.position! <= 0 ? 'N/A' : '${d.position}${d.positionSuffix}', mint),
          bubble('Pupils in class', d.classTotal > 0 ? '${d.classTotal}' : '-', peach),
        ]),
        pw.SizedBox(height: 10),
        k.scoreTable(
          headBg: sun,
          headText: PdfColor.fromHex('#3D2C00'),
          stripe: PdfColor.fromHex('#FFFAEB'),
          line: PdfColor.fromHex('#F3E3B5'),
          verticalLines: false,
          gradePills: true,
          rowPad: 4.5,
          outer: pw.Border.all(color: sun, width: 1.2),
          radius: 14,
          upper: false,
        ),
        pw.SizedBox(height: 10),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              flex: 2,
              child: pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(color: mint, borderRadius: pw.BorderRadius.circular(14)),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    k.t('How I behave', size: 10, bold: true, color: k.primary),
                    pw.SizedBox(height: 6),
                    for (final e in k.traits)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(bottom: 4),
                        child: pw.Row(
                          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                          children: [k.t(e.key, size: 8.5), dots(e.value)],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            pw.SizedBox(width: 10),
            pw.Expanded(
              flex: 3,
              child: pw.Column(children: [
                _remarkBox(k, 'My teacher says', d.teacherRemark, k.primary, bg: sky, radius: 14),
                pw.SizedBox(height: 8),
                _remarkBox(k, 'My ${d.headTitle.toLowerCase()} says', d.principalRemark, k.primary,
                    bg: peach, radius: 14),
              ]),
            ),
          ],
        ),
        pw.SizedBox(height: 16),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
          children: [
            k.signature('Class Teacher', line: k.primary),
            k.signature(d.headTitle, line: k.primary),
          ],
        ),
        pw.SizedBox(height: 8),
        k.footer(PdfColors.grey500),
      ],
    ),
  );
}

// =============================================================================
// 6. Minimal: black and white, ink-saving
// =============================================================================
void _minimal(pw.Document doc, _Kit k, PdfPageFormat format) {
  final d = k.d;
  final ink = PdfColor.fromHex('#111111');

  pw.Widget rule([double w = .6]) => pw.Container(height: w, color: ink);

  doc.addPage(
    pw.MultiPage(
      pageFormat: format,
      theme: k.theme(),
      margin: const pw.EdgeInsets.symmetric(vertical: 30, horizontal: 36),
      build: (_) => [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  k.t(d.schoolName, size: 18, bold: true, color: ink, maxLines: 2),
                  pw.SizedBox(height: 2),
                  k.t(
                    [d.schoolAddress, if (d.schoolPhone != null) 'Tel: ${d.schoolPhone}']
                        .whereType<String>()
                        .join('   ·   '),
                    size: 8,
                    color: PdfColors.grey700,
                  ),
                ],
              ),
            ),
            if (d.logo != null) k.logo(40),
          ],
        ),
        pw.SizedBox(height: 8),
        rule(1.4),
        pw.SizedBox(height: 2),
        pw.Container(height: 2, color: k.primary),
        pw.SizedBox(height: 10),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            k.t('Report Sheet', size: 13, bold: true, color: ink),
            k.t('${d.term}  /  ${d.session}', size: 9, color: PdfColors.grey800),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Table(
                children: [
                  pw.TableRow(children: [
                    k.field('Student', d.studentName, upperLabel: true),
                    k.field('Admission No', d.admissionNo, upperLabel: true),
                    k.field('Class', d.className, upperLabel: true),
                  ]),
                  pw.TableRow(children: [pw.SizedBox(height: 8), pw.SizedBox(), pw.SizedBox()]),
                  pw.TableRow(children: [
                    k.field('Position', d.positionText, upperLabel: true),
                    k.field('Average', d.averageText, upperLabel: true),
                    k.field('Total Score', _Kit.n(d.totalScore), upperLabel: true),
                  ]),
                ],
              ),
            ),
            if (d.photo != null) k.photo(50, 58, radius: 0),
          ],
        ),
        pw.SizedBox(height: 12),
        rule(),
        k.scoreTable(
          headBg: PdfColors.white,
          headText: ink,
          line: PdfColors.grey400,
          verticalLines: false,
          totalColor: ink,
          rowPad: 4,
          upper: true,
        ),
        rule(),
        pw.SizedBox(height: 14),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              flex: 2,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  k.t('CONDUCT (1-5)', size: 7.5, bold: true, color: PdfColors.grey700, spacing: .8),
                  pw.SizedBox(height: 4),
                  for (final e in k.traits)
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(vertical: 3),
                      decoration: const pw.BoxDecoration(
                        border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey300, width: .5)),
                      ),
                      child: pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          k.t(e.key, size: 8.5),
                          k.t(e.value?.toString() ?? '-', size: 8.5, bold: true),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            pw.SizedBox(width: 20),
            pw.Expanded(
              flex: 3,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  k.t("CLASS TEACHER'S REMARK", size: 7.5, bold: true, color: PdfColors.grey700, spacing: .8),
                  pw.SizedBox(height: 3),
                  k.t(k.remarkOr(d.teacherRemark), size: 9, italic: true),
                  pw.SizedBox(height: 10),
                  k.t("${d.headTitle.toUpperCase()}'S REMARK", size: 7.5, bold: true, color: PdfColors.grey700, spacing: .8),
                  pw.SizedBox(height: 3),
                  k.t(k.remarkOr(d.principalRemark), size: 9, italic: true),
                ],
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 24),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            k.signature('Class Teacher', line: ink, width: 140),
            k.signature(d.headTitle, line: ink, width: 140),
          ],
        ),
        pw.SizedBox(height: 10),
        k.footer(PdfColors.grey600),
      ],
    ),
  );
}
