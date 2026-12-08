import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/screens/guest/guest_home_screen.dart';
import 'package:trideta_v2/services/app_update_gate.dart';
import 'package:trideta_v2/services/auth_service.dart';
import 'package:trideta_v2/widgets/trideta_ui_kit.dart';

/// Phase 5: the website is for guests (find a school, read news) and for
/// Trideta's owner dashboard. Everyone else signs in with the app.
///
/// OFF unless the web build is made with `--dart-define=WEB_GUEST_ONLY=true`,
/// so today's website keeps working exactly as before. Switch it on only once
/// the app can be downloaded (Play Store link set in `app_release`).
///
/// This is about where people sign in, not about security: the database
/// rules (RLS) decide what any signed-in user can see, from any device.
class WebGate {
  WebGate._();

  static const bool guestOnly = kIsWeb && bool.fromEnvironment('WEB_GUEST_ONLY');
}

/// Shown on the website to a signed-in parent, teacher or school user.
class UseTheAppScreen extends StatefulWidget {
  /// True when someone tapped "Register your school" on the website.
  final bool forRegistration;
  const UseTheAppScreen({super.key, this.forRegistration = false});

  @override
  State<UseTheAppScreen> createState() => _UseTheAppScreenState();
}

class _UseTheAppScreenState extends State<UseTheAppScreen> {
  static const _navy = Color(0xFF1E3A8A);
  String? _storeUrl;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadStoreLink();
  }

  Future<void> _loadStoreLink() async {
    try {
      final row = await Supabase.instance.client
          .from('app_release')
          .select('update_url')
          .eq('platform', 'android')
          .maybeSingle();
      final url = row?['update_url']?.toString();
      if (mounted && url != null && url.startsWith('http')) setState(() => _storeUrl = url);
    } catch (_) {}
  }

  Future<void> _signOutThen(Widget next) async {
    setState(() => _busy = true);
    try {
      await AuthService().signOutSession();
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => next), (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final d = Theme.of(context).brightness == Brightness.dark;
    final accent = d ? const Color(0xFF8FB4FF) : _navy;
    return Scaffold(
      backgroundColor: PUi.bg(d),
      body: PBackdrop(
        accent: accent,
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(24),
                children: [
                  PIconBadge(icon: Icons.phone_android_rounded, color: accent, size: 72, iconSize: 36),
                  const SizedBox(height: 20),
                  Text(widget.forRegistration ? 'Register in the Trideta app' : 'Please use the Trideta app',
                      textAlign: TextAlign.center, style: PUi.title(d, size: 24)),
                  const SizedBox(height: 10),
                  Text(
                    widget.forRegistration
                        ? 'New schools register in the Trideta app on a phone, where Trideta '
                            'checks the school with a live photo.\n\n'
                            'This website is for finding schools and reading school news.'
                        : 'Your school account now works in the Trideta app on your phone. '
                            'Sign in there with the same details. Nothing in your account has changed.\n\n'
                            'This website is for finding schools and reading school news.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: PUi.muted(d), height: 1.45),
                  ),
                  const SizedBox(height: 24),
                  if (_storeUrl != null) ...[
                    FilledButton.icon(
                      style: PUi.filledPill(_navy),
                      onPressed: () => AppUpdateGate.openStore(_storeUrl),
                      icon: const Icon(Icons.download_rounded),
                      label: const Text('Get the app'),
                    ),
                    const SizedBox(height: 10),
                  ],
                  OutlinedButton(
                    style: PUi.outlinedPill(accent),
                    onPressed: _busy ? null : () => _signOutThen(const GuestHomeScreen()),
                    child: const Text('Browse schools'),
                  ),
                  if (!widget.forRegistration) ...[
                    const SizedBox(height: 10),
                    TextButton(
                      onPressed: _busy ? null : () => _signOutThen(const GuestHomeScreen()),
                      child: const Text('Sign out'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
