import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/utils/app_info.dart';
import 'package:url_launcher/url_launcher.dart';

class AboutTridetaScreen extends StatelessWidget {
  const AboutTridetaScreen({super.key});

  static const List<_Feature> _features = [
    _Feature(
      Icons.how_to_reg_rounded,
      'Admissions & student records',
      'Admit students and keep every record in one place.',
    ),
    _Feature(
      Icons.fact_check_rounded,
      'Attendance',
      'Mark attendance by hand or by scanning student QR codes.',
    ),
    _Feature(
      Icons.assignment_turned_in_rounded,
      'Results & report cards',
      'Enter scores, compute results and publish report cards.',
    ),
    _Feature(
      Icons.account_balance_wallet_rounded,
      'Fees, payments & receipts',
      'Record payments, track balances and print receipts.',
    ),
    _Feature(
      Icons.campaign_rounded,
      'Alerts & announcements',
      'Keep staff and parents informed.',
    ),
    _Feature(
      Icons.family_restroom_rounded,
      'Parent portal',
      'Parents follow their children\'s progress and fees.',
    ),
  ];

  Future<void> _open(BuildContext context, String url) async {
    try {
      final ok = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (!ok && context.mounted) _failed(context);
    } catch (_) {
      if (context.mounted) _failed(context);
    }
  }

  void _failed(BuildContext context) {
    showTSnack(context, "Could not open the link. Please check your connection.", error: true);
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return TPage(
      title: 'About Trideta',
      children: [
        TMaxWidth(
          maxWidth: 620,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(20, 26, 20, 22),
                decoration: BoxDecoration(color: TD.mint(d), borderRadius: BorderRadius.circular(32)),
                child: Column(
                  children: [
                    Container(
                      width: 88,
                      height: 88,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: TD.card(d), borderRadius: BorderRadius.circular(26)),
                      child: Image.asset(
                        'assets/icon/trideta_icon.png',
                        errorBuilder: (_, _, _) => Icon(Icons.school_rounded, color: TD.ink(d), size: 44),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text('Trideta', style: TD.h(d, size: 28)),
                    const SizedBox(height: 4),
                    Text('School management, made simple.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: TD.ink(d))),
                    const SizedBox(height: 12),
                    TPill('Version $kAppVersion', small: true, background: TD.card(d)),
                  ],
                ),
              ),
              const TLabel('What Trideta does'),
              TGroup(
                children: [
                  for (final f in _features) TRow(icon: f.icon, title: f.title, subtitle: f.subtitle, subtitleLines: 2, chevron: false),
                ],
              ),
              const SizedBox(height: 12),
              TGroup(
                children: [
                  TRow(
                    icon: Icons.privacy_tip_outlined,
                    title: 'Privacy policy',
                    trailing: Icon(Icons.open_in_new_rounded, size: 18, color: TD.muted(d)),
                    chevron: false,
                    onTap: () => _open(context, kPrivacyUrl),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              Semantics(
                button: true,
                label: 'From Skynex. Visit skynex.com.ng',
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _open(context, kSkynexUrl),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      children: [
                        Text('from', style: TD.u(d, size: 12)),
                        Text('SKYNEX', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 3, color: TD.ink(d))),
                        const SizedBox(height: 2),
                        Text(
                          'skynex.com.ng',
                          style: TextStyle(fontSize: 12.5, color: TD.info(d), decoration: TextDecoration.underline, decorationColor: TD.info(d)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ],
    );
  }
}

class _Feature {
  final IconData icon;
  final String title;
  final String subtitle;
  const _Feature(this.icon, this.title, this.subtitle);
}
