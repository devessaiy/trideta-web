import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/widgets/trideta_ui_kit.dart';

class OwnerSocialModerationView extends StatelessWidget {
  const OwnerSocialModerationView({super.key});

  @override
  Widget build(BuildContext context) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color primaryColor = Theme.of(context).primaryColor;

    return Container(
      color: PUi.bg(isDark),
      child: PBackdrop(
        accent: primaryColor,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(32, 40, 32, 120),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PIconBadge(
                      icon: Icons.admin_panel_settings_rounded,
                      color: primaryColor,
                      size: 140,
                      iconSize: 66,
                    ),
                    const SizedBox(height: 36),
                    Text(
                      'Social Command Center',
                      textAlign: TextAlign.center,
                      style: PUi.title(isDark, size: 28),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'This module is currently offline. Once Social Space is deployed, you will monitor global feeds and maintain community guidelines here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: PUi.muted(isDark),
                        height: 1.6,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 28),
                    PPill(text: "OFFLINE", color: primaryColor),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
