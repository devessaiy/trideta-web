import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import 'report_designs/report_card_data.dart';
import 'report_designs/report_designs.dart';

class ReportCardPDFGenerator extends StatefulWidget {
  final String studentId;
  final String schoolId;
  final String session;
  final String term;
  final String className;
  final String studentName;
  final String admissionNo;
  final Uint8List? precompiledPdfBytes;

  const ReportCardPDFGenerator({
    super.key,
    required this.studentId,
    required this.schoolId,
    required this.session,
    required this.term,
    required this.className,
    required this.studentName,
    required this.admissionNo,
    this.precompiledPdfBytes,
  });

  @override
  State<ReportCardPDFGenerator> createState() => _ReportCardPDFGeneratorState();

  static Future<Uint8List> generatePdfBytes({
    required SupabaseClient supabase,
    required String studentId,
    required String schoolId,
    required String session,
    required String term,
    required String className,
    required String studentName,
    required String admissionNo,
    required PdfPageFormat format,
  }) async {
    final (data, design) = await ReportCardData.fetch(
      supabase: supabase,
      studentId: studentId,
      schoolId: schoolId,
      session: session,
      term: term,
      className: className,
      studentName: studentName,
      admissionNo: admissionNo,
    );
    final fonts = await ReportFonts.google();
    return buildReportSheet(data, design, fonts, format: format);
  }
}
class _ReportCardPDFGeneratorState extends State<ReportCardPDFGenerator> {
  final _supabase = Supabase.instance.client;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          "${widget.studentName}'s Report",
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: Theme.of(context).primaryColor,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: PdfPreview(
        build: (format) async {
          if (widget.precompiledPdfBytes != null) {
            return widget.precompiledPdfBytes!;
          }
          return ReportCardPDFGenerator.generatePdfBytes(
            supabase: _supabase,
            studentId: widget.studentId,
            schoolId: widget.schoolId,
            session: widget.session,
            term: widget.term,
            className: widget.className,
            studentName: widget.studentName,
            admissionNo: widget.admissionNo,
            format: format,
          );
        },
        allowPrinting: true,
        allowSharing: true,
        canChangeOrientation: false,
        canChangePageFormat: false,
        initialPageFormat: PdfPageFormat.a4,
        pdfFileName:
            "${widget.studentName.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_')}_Report_Card_${widget.term.replaceAll(' ', '')}.pdf",
      ),
    );
  }
}
