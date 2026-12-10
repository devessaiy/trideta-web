import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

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
            backgroundColor: TD.warning(false),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          MobileScanner(controller: _controller, onDetect: _onDetect),
          Center(
            child: Container(
              width: 250,
              height: 250,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white, width: 3),
                borderRadius: BorderRadius.circular(32),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  TRoundButton(
                    icon: Icons.arrow_back_rounded,
                    background: Colors.black54,
                    color: Colors.white,
                    tooltip: 'Back',
                    onTap: () => Navigator.maybePop(context),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
                    ),
                  ),
                  TRoundButton(
                    icon: Icons.flashlight_on_rounded,
                    background: Colors.black54,
                    color: Colors.white,
                    tooltip: 'Torch',
                    onTap: () => _controller.toggleTorch(),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 40,
            child: SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(24)),
                child: Text(
                  widget.hint,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600, height: 1.4),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
