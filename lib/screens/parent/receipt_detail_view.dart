import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';
import 'package:trideta_v2/screens/parent/parent_ui_kit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/utils/student_finance.dart';
import 'package:intl/intl.dart';
import 'dart:io';
import 'package:screenshot/screenshot.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:pdf/widgets.dart' as pw;

// 🚨 CORRECTED IMPORTS
import 'package:trideta_v2/screens/parent/parent_financial_service.dart'; // Solves the Service!

class ReceiptDetailView extends StatefulWidget {
  final Map<String, dynamic> tx;
  const ReceiptDetailView({super.key, required this.tx});

  @override
  State<ReceiptDetailView> createState() => _ReceiptDetailViewState();
}

class _ReceiptDetailViewState extends State<ReceiptDetailView>
    with AuthErrorHandler {
  final _screenCtrl = ScreenshotController();
  final _supabase = Supabase.instance.client;
  final _financialService = ParentFinancialService(); // 🚨 NEW MODULAR SERVICE

  bool _busy = false;
  bool _loading = true;

  String _schName = "SCHOOL";
  String _schAddr = "Address";
  String? _logo;
  double _currBal = 0.0;
  double _prevBal = 0.0;
  ReceiptFinance?
  _fin; // before / paid / after, split into previous terms and this term

  @override
  void initState() {
    super.initState();
    _fetchAccounting();
  }

  Future<void> _fetchAccounting() async {
    try {
      final sId = widget.tx['school_id'];
      final stuId = widget.tx['student_id'];
      String targetSession = widget.tx['academic_session'] ?? "";

      if (sId != null) {
        final s = await _supabase
            .from('schools')
            .select('name, address, logo_url, current_session')
            .eq('id', sId)
            .single();
        if (targetSession.isEmpty) targetSession = s['current_session'] ?? "";

        setState(() {
          _schName = s['name'] ?? "SCHOOL";
          _schAddr = s['address'] ?? "Address Unavailable";
          _logo = s['logo_url'];
        });

        // What was owed before this payment, what was paid, and what is left,
        // split into previous terms and this term (one shared calculation).
        if (stuId != null) {
          final fin = await StudentFinanceCalculator.forReceipt(
            _supabase,
            Map<String, dynamic>.from(widget.tx),
          );
          _fin = fin;
          _currBal = fin.after.totalOwed;
          _prevBal = fin.before.totalOwed;
        }
      }
    } catch (e) {
      if (mounted) showAuthErrorDialog("Could not calculate receipt balance.");
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _share(bool isPdf) async {
    setState(() => _busy = true);
    try {
      final bytes = await _screenCtrl.capture(
        delay: const Duration(milliseconds: 20),
        pixelRatio: 3.0,
      );
      if (bytes == null) return;
      final dir = await getTemporaryDirectory();
      final name = "Receipt_${widget.tx['id'].toString().substring(0, 8)}";

      if (isPdf) {
        final pdf = pw.Document();
        pdf.addPage(
          pw.Page(
            build: (pw.Context ctx) =>
                pw.Center(child: pw.Image(pw.MemoryImage(bytes))),
          ),
        );
        final file = File('${dir.path}/$name.pdf');
        await file.writeAsBytes(await pdf.save());
        await Share.shareXFiles([
          XFile(file.path),
        ], text: 'Payment Receipt from $_schName');
      } else {
        final file = File('${dir.path}/$name.png');
        await file.writeAsBytes(bytes);
        await Share.shareXFiles([
          XFile(file.path),
        ], text: 'Payment Receipt from $_schName');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color bgColor = PUi.bg(isDark);
    Color primaryColor = Theme.of(context).primaryColor;

    if (_loading) {
      return Scaffold(
        backgroundColor: bgColor,
        body: Center(child: TridetaLoader(color: primaryColor)),
      );
    }

    final payDate = DateFormat(
      'dd MMM yyyy, hh:mm a',
    ).format(DateTime.parse(widget.tx['created_at']));

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: Text(
          "Digital Receipt",
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 17,
            color: PUi.ink(isDark),
          ),
        ),
        backgroundColor: PUi.surface(isDark),
        foregroundColor: PUi.ink(isDark),
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: true,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: PUi.border(isDark)),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Screenshot(
                  controller: _screenCtrl,
                  child: Container(
                    width: 340,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(4),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.1),
                          blurRadius: 15,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          child: Opacity(
                            opacity: 0.04,
                            child: RotatedBox(
                              quarterTurns: 3,
                              child: Center(
                                child: Text(
                                  _schName.toUpperCase(),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 45,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.black,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Column(
                          children: [
                            Container(
                              height: 6,
                              width: double.infinity,
                              color: primaryColor,
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                                vertical: 30,
                              ),
                              child: Column(
                                children: [
                                  if (_logo != null)
                                    Image(image: PhotoStore.image(_logo!), height: 60)
                                  else
                                    Icon(
                                      Icons.account_balance_rounded,
                                      size: 50,
                                      color: Colors.grey[400],
                                    ),
                                  const SizedBox(height: 15),
                                  Text(
                                    _schName.toUpperCase(),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 16,
                                      color: Colors.black,
                                      letterSpacing: 0.5,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                  Text(
                                    _schAddr,
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: Colors.grey[600],
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                  const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 20),
                                    child: Text(
                                      "-----------------------------------------------",
                                      style: TextStyle(color: Colors.black12),
                                    ),
                                  ),
                                  const Text(
                                    "OFFICIAL PAYMENT RECEIPT",
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      letterSpacing: 1.0,
                                      color: Colors.black,
                                    ),
                                  ),
                                  const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 20),
                                    child: Text(
                                      "-----------------------------------------------",
                                      style: TextStyle(color: Colors.black12),
                                    ),
                                  ),
                                  _buildTicketRow("DATE", payDate),
                                  _buildTicketRow(
                                    "RECEIPT NO",
                                    widget.tx['receipt_no']?.toString() ??
                                        "N/A",
                                  ),
                                  _buildTicketRow(
                                    "STUDENT",
                                    widget.tx['student_name']?.toUpperCase() ??
                                        "N/A",
                                  ),
                                  _buildTicketRow(
                                    "PAYMENT FOR",
                                    widget.tx['category'] ?? "N/A",
                                  ),
                                  _buildTicketRow(
                                    "METHOD",
                                    widget.tx['payment_method'] ?? "N/A",
                                  ),
                                  const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 20),
                                    child: Text(
                                      "-----------------------------------------------",
                                      style: TextStyle(color: Colors.black12),
                                    ),
                                  ),
                                  if (_fin != null)
                                    ..._financeRows()
                                  else ...[
                                    _buildTicketRow(
                                      "PREVIOUS BALANCE",
                                      NumberFormat.currency(
                                        symbol: '₦',
                                      ).format(_prevBal),
                                    ),
                                    _buildTicketRow(
                                      "TOTAL AMOUNT PAID",
                                      NumberFormat.currency(
                                        symbol: '₦',
                                      ).format(widget.tx['amount']),
                                      isBold: true,
                                      color: Colors.green.shade700,
                                    ),
                                    const Divider(
                                      height: 30,
                                      color: Colors.black26,
                                    ),
                                    _buildTicketRow(
                                      "CURRENT OUTSTANDING",
                                      NumberFormat.currency(
                                        symbol: '₦',
                                      ).format(_currBal),
                                      isBold: true,
                                    ),
                                  ],
                                  const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 20),
                                    child: Text(
                                      "-----------------------------------------------",
                                      style: TextStyle(color: Colors.black12),
                                    ),
                                  ),
                                  const Text(
                                    "Thank you for your payment!",
                                    style: TextStyle(
                                      fontStyle: FontStyle.italic,
                                      fontSize: 11,
                                      color: Colors.black87,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  const Text(
                                    "Digital Receipt by TriDeta",
                                    style: TextStyle(
                                      fontSize: 9,
                                      color: Colors.grey,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Row(
                              children: List.generate(
                                20,
                                (index) => Expanded(
                                  child: Container(
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      border: Border(
                                        bottom: BorderSide(
                                          color: Colors.grey.shade200,
                                          width: 1,
                                        ),
                                      ),
                                    ),
                                    child: CustomPaint(
                                      painter: ZigZagPainter(bgColor),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          // ─── ACTION BAR (UI only — same _share() calls as before) ───
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            decoration: BoxDecoration(
              color: PUi.surface(isDark),
              border: Border(top: BorderSide(color: PUi.border(isDark))),
            ),
            child: SafeArea(
              top: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: _busy
                      ? Center(child: TridetaLoader(color: primaryColor))
                      : Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => _share(false),
                                icon: const Icon(Icons.image_rounded),
                                label: const Text("Share Image"),
                                style: PUi.outlinedPill(primaryColor).copyWith(
                                  padding: const WidgetStatePropertyAll(
                                    EdgeInsets.symmetric(horizontal: 12),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: () => _share(true),
                                icon: const Icon(Icons.picture_as_pdf_rounded),
                                label: const Text("Share PDF"),
                                style: PUi.filledPill(primaryColor).copyWith(
                                  padding: const WidgetStatePropertyAll(
                                    EdgeInsets.symmetric(horizontal: 12),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Receipt rows: what was owed before, what was paid, what is left.
  List<Widget> _financeRows() {
    final fin = _fin!;
    String m(double v) => NumberFormat.currency(symbol: '₦').format(v);
    return [
      _buildTicketRow("TERM", fin.termLabel),
      const SizedBox(height: 6),
      _buildTicketRow("OWED BEFORE THIS PAYMENT", "", isBold: true),
      if (fin.before.previousKnown)
        _buildTicketRow("  Previous terms", m(fin.before.pastArrears)),
      _buildTicketRow("  This term", m(fin.before.thisTermOwed)),
      _buildTicketRow("TOTAL OWED", m(fin.before.totalOwed), isBold: true),
      const Divider(height: 30, color: Colors.black26),
      _buildTicketRow(
        "AMOUNT PAID",
        m(fin.paid),
        isBold: true,
        color: Colors.green.shade700,
      ),
      const Divider(height: 30, color: Colors.black26),
      _buildTicketRow("REMAINING", "", isBold: true),
      if (fin.after.previousKnown)
        _buildTicketRow("  Previous terms", m(fin.after.pastArrears)),
      _buildTicketRow("  This term", m(fin.after.thisTermOwed)),
      _buildTicketRow("TOTAL REMAINING", m(fin.after.totalOwed), isBold: true),
      if (fin.after.credit > 0)
        _buildTicketRow("WALLET CREDIT", m(fin.after.credit)),
    ];
  }

  Widget _buildTicketRow(
    String label,
    String value, {
    bool isBold = false,
    Color? color,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.bold,
              color: Colors.grey[600],
              letterSpacing: 0.5,
            ),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontWeight: isBold ? FontWeight.w900 : FontWeight.w600,
                fontSize: 12,
                color: color ?? Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ZigZagPainter extends CustomPainter {
  final Color backgroundColor;

  ZigZagPainter(this.backgroundColor);

  @override
  void paint(Canvas canvas, Size size) {
    var paint = Paint()
      ..color = backgroundColor
      ..style = PaintingStyle.fill;
    var path = Path();
    path.moveTo(0, size.height);
    path.lineTo(size.width / 2, 0);
    path.lineTo(size.width, size.height);
    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => true;
}
