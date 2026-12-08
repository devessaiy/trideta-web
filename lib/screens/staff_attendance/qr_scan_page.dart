import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Full-screen camera that returns the first QR it reads (or null).
/// [accept] filters what counts, so a wrong QR shows a hint instead.
class QrScanPage extends StatefulWidget {
  final String title;
  final String hint;
  final bool Function(String value) accept;
  final String wrongCodeMessage;

  const QrScanPage({
    super.key,
    required this.title,
    required this.hint,
    required this.accept,
    required this.wrongCodeMessage,
  });

  @override
  State<QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends State<QrScanPage> {
  final MobileScannerController _controller = MobileScannerController();
  bool _done = false;
  DateTime _lastWarning = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final b in capture.barcodes) {
      final v = b.rawValue?.trim();
      if (v == null || v.isEmpty) continue;
      if (widget.accept(v)) {
        _done = true;
        Navigator.pop(context, v);
        return;
      }
      final now = DateTime.now();
      if (now.difference(_lastWarning) > const Duration(seconds: 3)) {
        _lastWarning = now;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(widget.wrongCodeMessage),
            backgroundColor: Colors.orange,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(widget.title),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      body: Stack(
        children: [
          MobileScanner(controller: _controller, onDetect: _onDetect),
          Center(
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white, width: 3),
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 40,
            child: Text(
              widget.hint,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
