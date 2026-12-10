import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';

/// Mint card with the passport photo picker and the generated admission ID.
class AdmissionHeaderWidget extends StatelessWidget {
  final Uint8List? webImage;
  final VoidCallback onPickImage;
  final String generatedID;
  final Color primaryColor;
  final bool isDark;
  final Color textColor;

  const AdmissionHeaderWidget({
    super.key,
    required this.webImage,
    required this.onPickImage,
    required this.generatedID,
    required this.primaryColor,
    required this.isDark,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: TD.mint(d), borderRadius: BorderRadius.circular(32)),
      child: Row(
        children: [
          GestureDetector(
            onTap: onPickImage,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                CircleAvatar(
                  radius: 42,
                  backgroundColor: TD.chip(d),
                  backgroundImage: webImage != null ? MemoryImage(webImage!) : null,
                  child: webImage == null
                      ? Icon(Icons.person_rounded, size: 40, color: TD.muted(d))
                      : null,
                ),
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: TD.ink(d),
                      shape: BoxShape.circle,
                      border: Border.all(color: TD.mint(d), width: 3),
                    ),
                    child: Icon(Icons.add_a_photo_rounded, size: 14, color: TD.onInk(d)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("ADMISSION NUMBER", style: TD.label(d).copyWith(color: TD.ink(d))),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(generatedID, style: TD.h(d, size: 22)),
                ),
                const SizedBox(height: 4),
                Text("Tap the circle to add a passport photo", style: TD.u(d, size: 12.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
