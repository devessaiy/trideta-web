import 'dart:io';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// Mint hero card at the top of the admin student profile.
class ProfileHeroHeader extends StatelessWidget {
  final String id;
  final String displayName;
  final String studentClass;
  final String? admissionNo;
  final String displayImagePath;
  final Color primaryColor;
  final Color cardColor;
  final bool isDark;
  final bool isDesktop;
  final VoidCallback? onImageTap;

  const ProfileHeroHeader({
    super.key,
    required this.id,
    required this.displayName,
    required this.studentClass,
    this.admissionNo,
    required this.displayImagePath,
    required this.primaryColor,
    required this.cardColor,
    required this.isDark,
    required this.isDesktop,
    this.onImageTap,
  });

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final ImageProvider? img = displayImagePath.isEmpty
        ? null
        : (PhotoStore.isUsable(displayImagePath)
              ? PhotoStore.image(displayImagePath)
              : FileImage(File(displayImagePath)));

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: TD.mint(d),
        borderRadius: BorderRadius.circular(32),
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: onImageTap,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Hero(
                  tag: id,
                  child: TAvatar(name: displayName, image: img, size: 84),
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
                    child: Icon(
                      img == null ? Icons.add_a_photo_rounded : Icons.zoom_in_rounded,
                      size: 14,
                      color: TD.onInk(d),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TD.h(d, size: 22, weight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    TPill(
                      studentClass.isEmpty ? "NO CLASS" : studentClass.toUpperCase(),
                      small: true,
                    ),
                    TPill("ID ${admissionNo ?? 'N/A'}", small: true),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
