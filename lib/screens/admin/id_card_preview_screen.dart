import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:screenshot/screenshot.dart';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'components/id_card_widget.dart';

class IdCardPreviewScreen extends StatefulWidget {
  final Map<String, dynamic> student;
  final String schoolName;
  final String schoolAddress;
  final String schoolPhone;
  final String schoolEmail;
  final String brandColorHex;

  const IdCardPreviewScreen({
    super.key,
    required this.student,
    required this.schoolName,
    required this.schoolAddress,
    required this.schoolPhone,
    required this.schoolEmail,
    required this.brandColorHex,
    this.design = 'classic',
    this.logoUrl,
    this.session = '',
    this.roleLabel = 'Student',
  });

  final String design;
  final String? logoUrl;
  final String session;
  final String roleLabel;

  @override
  State<IdCardPreviewScreen> createState() => _IdCardPreviewScreenState();
}

class _IdCardPreviewScreenState extends State<IdCardPreviewScreen> {
  final ScreenshotController _screenshotController = ScreenshotController();
  bool _isSaving = false;

  Future<void> _downloadFullIdCard() async {
    setState(() => _isSaving = true);
    try {
      // 1. CAPTURE THE LIVE SCREEN WIDGET
      final Uint8List? imageBytes = await _screenshotController.capture(
        delay: const Duration(milliseconds: 100),
        // 🚨 PERFORMANCE FIX: Dropped to 1.5.
        // This generates a ~215 DPI image, which is perfectly crisp for a 54mm card
        // but stops the browser's CPU from choking.
        pixelRatio: 1.5,
      );

      if (imageBytes != null) {
        // 2. CONVERT TO A4 PDF
        final pdf = pw.Document();
        final pdfImage = pw.MemoryImage(imageBytes);

        pdf.addPage(
          pw.Page(
            pageFormat: PdfPageFormat.a4,
            margin: const pw.EdgeInsets.all(30),
            build: (pw.Context context) {
              return pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.SizedBox(height: 20 * PdfPageFormat.mm),

                  pw.Text(
                    "TRIDETA ID CARD - PRINT SHEET",
                    style: pw.TextStyle(
                      fontSize: 16,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 5),
                  pw.Text(
                    "Print this A4 document at exactly 100% scale (Do not select 'Fit to Page').",
                    style: const pw.TextStyle(
                      fontSize: 10,
                      color: PdfColors.grey700,
                    ),
                  ),
                  pw.Text(
                    "The cards below are strictly formatted to physical CR80 dimensions (54mm x 86mm).",
                    style: const pw.TextStyle(
                      fontSize: 10,
                      color: PdfColors.grey700,
                    ),
                  ),

                  pw.SizedBox(height: 40 * PdfPageFormat.mm),

                  pw.Container(
                    width: 111.6 * PdfPageFormat.mm,
                    height: 86 * PdfPageFormat.mm,
                    child: pw.Image(pdfImage, fit: pw.BoxFit.contain),
                  ),
                ],
              );
            },
          ),
        );

        final Uint8List pdfBytes = await pdf.save();
        final safeFileName = "${widget.student['first_name']}_ID_Card.pdf";

        // 3. SHARE / DOWNLOAD
        await Printing.sharePdf(bytes: pdfBytes, filename: safeFileName);

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text("PDF Downloaded successfully!"),
              backgroundColor: Colors.green,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Error: ${e.toString()}"),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 6),
              child: THeader(title: "ID card"),
            ),
            Expanded(
              child: Center(
                child: Container(
                  margin: const EdgeInsets.all(20),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(color: TD.card(d), borderRadius: BorderRadius.circular(32)),
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: Screenshot(
                      controller: _screenshotController,
                      child: TridetaIdCard(
                        student: widget.student,
                        schoolName: widget.schoolName,
                        schoolAddress: widget.schoolAddress,
                        schoolPhone: widget.schoolPhone,
                        schoolEmail: widget.schoolEmail,
                        brandColorHex: widget.brandColorHex,
                        design: widget.design,
                        logoUrl: widget.logoUrl,
                        session: widget.session,
                        roleLabel: widget.roleLabel,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: TMaxWidth(
                  maxWidth: 520,
                  child: TButton(
                    _isSaving ? "Making the PDF…" : "Download A4 print sheet",
                    icon: Icons.picture_as_pdf_rounded,
                    loading: _isSaving,
                    onPressed: _isSaving ? null : _downloadFullIdCard,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
