import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/screens/guest/guest_home_screen.dart';
import 'package:trideta_v2/services/app_update_gate.dart';
import 'package:trideta_v2/services/auth_service.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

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
    final d = TD.dark(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(20),
            children: [
              TMaxWidth(
                maxWidth: 440,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(color: TD.blue(d), borderRadius: BorderRadius.circular(32)),
                      child: Column(
                        children: [
                          TChip(icon: Icons.phone_android_rounded, size: 68, background: TD.card(d)),
                          const SizedBox(height: 16),
                          Text(
                            widget.forRegistration ? 'Register in the Trideta app' : 'Please use the Trideta app',
                            textAlign: TextAlign.center,
                            style: TD.h(d, size: 22),
                          ),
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
                            style: TextStyle(color: TD.ink(d), height: 1.5),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (_storeUrl != null) ...[
                      TButton('Get the app', icon: Icons.download_rounded, onPressed: () => AppUpdateGate.openStore(_storeUrl)),
                      const SizedBox(height: 10),
                    ],
                    TButton(
                      'Browse schools',
                      icon: Icons.travel_explore_rounded,
                      secondary: true,
                      onPressed: _busy ? null : () => _signOutThen(const GuestHomeScreen()),
                    ),
                    if (!widget.forRegistration) ...[
                      const SizedBox(height: 10),
                      TButton('Sign out', secondary: true, onPressed: _busy ? null : () => _signOutThen(const GuestHomeScreen())),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
