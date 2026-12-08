import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/widgets.dart' as pw;
import 'package:trideta_v2/screens/admin/report_designs/report_card_data.dart';
import 'package:trideta_v2/screens/admin/report_designs/report_designs.dart';

/// Every report sheet design builds without layout errors, for a full class
/// (18 subjects, long names, Arabic text, photo and logo) and for an empty
/// one, with both the standard and the 1st CA + 2nd CA + Exam method.
/// Set REPORT_PREVIEWS=1 to write sample PDFs to docs/report-design-previews.
void main() {
  const fontDir = 'C:/flutter/bin/cache/artifacts/material_fonts';
  pw.Font font(String f) =>
      pw.Font.ttf(File('$fontDir/$f').readAsBytesSync().buffer.asByteData());

  late ReportFonts fonts;
  late pw.ImageProvider photo;
  late pw.ImageProvider logo;

  setUpAll(() {
    final regular = font('roboto-regular.ttf');
    final bold = font('roboto-bold.ttf');
    fonts = ReportFonts(
      base: regular,
      bold: bold,
      italic: font('roboto-italic.ttf'),
      serif: regular,
      serifBold: bold,
      arabic: regular,
      arabicBold: bold,
    );
    final face = img.Image(width: 120, height: 140);
    img.fill(face, color: img.ColorRgb8(190, 160, 130));
    img.fillCircle(face, x: 60, y: 55, radius: 30, color: img.ColorRgb8(90, 60, 40));
    photo = pw.MemoryImage(Uint8List.fromList(img.encodePng(face)));
    final crest = img.Image(width: 120, height: 120, numChannels: 4);
    img.fillCircle(crest, x: 60, y: 60, radius: 56, color: img.ColorRgb8(31, 42, 90));
    img.fillCircle(crest, x: 60, y: 60, radius: 30, color: img.ColorRgb8(240, 190, 60));
    logo = pw.MemoryImage(Uint8List.fromList(img.encodePng(crest)));
  });

  const subjects = [
    'English Language', 'Mathematics', 'Basic Science', 'Basic Technology',
    'Social Studies', 'Civic Education', 'Christian Religious Studies',
    'Cultural and Creative Arts', 'Computer Studies', 'Agricultural Science',
    'Home Economics', 'Business Studies', 'French', 'Yoruba Language',
    'Physical and Health Education', 'Security Education',
    'Islamic Religious Studies (التربية الإسلامية)', 'Music',
  ];

  ReportCardData sample({
    bool full = true,
    List<ReportPart> parts = ReportPart.standard,
  }) {
    String grade(num t) => t >= 75
        ? 'A'
        : t >= 65
            ? 'B'
            : t >= 50
                ? 'C'
                : t >= 40
                    ? 'D'
                    : t >= 35
                        ? 'E'
                        : 'F';
    const remarks = {
      'A': 'Excellent', 'B': 'Very Good', 'C': 'Credit',
      'D': 'Pass', 'E': 'Poor', 'F': 'Fail',
    };
    final list = <ReportSubject>[];
    if (full) {
      for (var i = 0; i < subjects.length; i++) {
        final values = <String, num?>{};
        num total = 0;
        for (final p in parts) {
          final v = (p.max * (0.35 + ((i * 7 + p.max) % 13) / 20)).clamp(0, p.max).round();
          values[p.key] = v;
          total += v;
        }
        final g = grade(total);
        list.add(ReportSubject(
          name: subjects[i],
          parts: values,
          total: total,
          grade: g,
          remark: remarks[g],
        ));
      }
    }
    return ReportCardData(
      schoolName: 'Greater Heights International Model College Abuja',
      schoolAddress: '12 Unity Road, Garki, Abuja, Federal Capital Territory',
      schoolPhone: '0803 000 0000',
      brandColorHex: '#1F2A5A',
      logo: full ? logo : null,
      photo: full ? photo : null,
      studentName: full ? 'Adebayo-Ogunleye Oluwaseyifunmi Grace' : 'Bello Amina',
      admissionNo: 'TRD/2026/00123',
      className: 'JSS 2 Gold',
      session: '2026/2027',
      term: '1st Term',
      headTitle: 'Principal',
      position: full ? 3 : null,
      positionSuffix: 'rd',
      classTotal: full ? 28 : 0,
      average: full ? 71.4 : null,
      totalScore: full ? 1285 : null,
      teacherRemark: full
          ? 'Grace is a hardworking and respectful student who participates actively in class. She should keep improving in Mathematics.'
          : null,
      principalRemark: full ? 'A good result. Keep it up.' : null,
      traits: full
          ? const {
              'punctuality': 5,
              'neatness': 4,
              'honesty': 5,
              'peer_relationship': 3,
              'manual_dexterity': 4,
            }
          : const {},
      subjects: list,
      parts: parts,
    );
  }

  const caMethod = [
    ReportPart('ca_assignment', '1st CA', 20),
    ReportPart('ca_midterm', '2nd CA', 20),
    ReportPart('exam_score', 'Exam', 60),
  ];

  final write = Platform.environment['REPORT_PREVIEWS'] == '1';

  for (final design in ReportDesigns.all) {
    test('$design: full class, standard method, fits one page', () async {
      final doc = reportSheetDocument(sample(), design, fonts);
      final bytes = await doc.save();
      if (write) {
        Directory('docs/report-design-previews').createSync(recursive: true);
        File('docs/report-design-previews/$design.pdf').writeAsBytesSync(bytes);
      }
      expect(bytes.length, greaterThan(1000));
      expect(doc.document.pdfPageList.pages.length, 1,
          reason: '18 subjects should fit on one A4 page');
    });
    test('$design: 1st CA + 2nd CA + Exam method', () async {
      final doc = reportSheetDocument(sample(parts: caMethod), design, fonts);
      expect((await doc.save()).length, greaterThan(1000));
      expect(doc.document.pdfPageList.pages.length, 1);
    });
    test('$design: nothing recorded yet', () async {
      final bytes = await buildReportSheet(sample(full: false), design, fonts);
      expect(bytes.length, greaterThan(1000));
    });
  }

  test('the design chosen for a class', () {
    final designs = {'default': 'modern', 'class-1': 'bright', 'class-2': 'unknown'};
    expect(ReportDesigns.forClass(designs, 'class-1'), 'bright');
    expect(ReportDesigns.forClass(designs, 'class-9'), 'modern');
    expect(ReportDesigns.forClass(designs, 'class-2'), 'classic');
    expect(ReportDesigns.forClass(null, 'class-1'), 'classic');
    expect(ReportDesigns.forClass({'default': 'royal'}, null), 'royal');
  });
}
