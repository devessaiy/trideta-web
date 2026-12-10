import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:trideta_v2/screens/admin/components/id_card_designs.dart';
import 'package:trideta_v2/screens/admin/id_card_preview_screen.dart';
import 'package:trideta_v2/utils/db_messages.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// Staff ID cards in the school's chosen design. The QR on the back holds the
/// staff member's private code (TRDSTF-…), which the gate scanner reads.
class StaffIdCardsScreen extends StatefulWidget {
  const StaffIdCardsScreen({super.key});

  @override
  State<StaffIdCardsScreen> createState() => _StaffIdCardsScreenState();
}

class _StaffIdCardsScreenState extends State<StaffIdCardsScreen> {
  final _db = Supabase.instance.client;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _staff = [];
  Map<String, dynamic> _school = {};
  String _design = IdCardDesigns.classic;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final me = await _db
          .from('profiles')
          .select('school_id')
          .eq('id', _db.auth.currentUser!.id)
          .single();
      final schoolId = me['school_id'];
      _school = await _db
          .from('schools')
          .select(
            'name, address, contact_phone, contact_email, brand_color, logo_url, current_session, id_card_design',
          )
          .eq('id', schoolId)
          .single();
      bool premiumDesigns = false;
      try {
        premiumDesigns =
            await _db.rpc(
              'school_has_feature',
              params: {'p_school_id': schoolId, 'p_feature': 'id_card_designs'},
            ) ==
            true;
      } catch (_) {}
      _design = premiumDesigns
          ? IdCardDesigns.normalize(_school['id_card_design']?.toString())
          : IdCardDesigns.classic;
      final rows = await _db.rpc('staff_card_codes');
      _staff = List<Map<String, dynamic>>.from(rows as List);
    } catch (e) {
      _error = e is PostgrestException
          ? friendlyDbMessage(e)
          : 'Could not load staff. Check your connection.';
    }
    if (mounted) setState(() => _loading = false);
  }

  String _roleText(Map<String, dynamic> s) {
    final d = (s['designation'] ?? '').toString().trim();
    if (d.isNotEmpty) return d;
    final r = (s['role'] ?? '').toString();
    return switch (r) {
      'finance' || 'bursar' => 'Bursar',
      'principal' => 'Principal',
      _ => 'Teacher',
    };
  }

  void _open(Map<String, dynamic> s) {
    final parts = (s['full_name'] ?? '').toString().trim().split(
      RegExp(r'\s+'),
    );
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => IdCardPreviewScreen(
          student: {
            'first_name': parts.isNotEmpty ? parts.first : '',
            'last_name': parts.length > 1 ? parts.sublist(1).join(' ') : '',
            'admission_no': s['code'],
            'class_level': _roleText(s),
            'passport_url': s['passport_url'],
          },
          schoolName: _school['name']?.toString() ?? '',
          schoolAddress: _school['address']?.toString() ?? '',
          schoolPhone: _school['contact_phone']?.toString() ?? '',
          schoolEmail: _school['contact_email']?.toString() ?? '',
          brandColorHex: _school['brand_color']?.toString() ?? '#007ACC',
          design: _design,
          logoUrl: _school['logo_url']?.toString(),
          session: _school['current_session']?.toString() ?? '',
          roleLabel: 'Staff',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    if (_loading) return const TLoading(title: 'Staff ID cards');
    return TPage(
      title: 'Staff ID cards',
      onRefresh: _load,
      children: [
        TMaxWidth(
          child: _error != null
              ? TEmpty(icon: Icons.cloud_off_rounded, title: 'Could not load', message: _error)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TCard(
                      color: TD.purple(d),
                      icon: Icons.qr_code_2_rounded,
                      title: '${_staff.length} staff · ${IdCardDesigns.label(_design)}',
                      subtitle: 'The QR on the back is what the gate scanner reads.',
                    ),
                    const TLabel('Staff'),
                    if (_staff.isEmpty)
                      const TEmpty(icon: Icons.badge_outlined, title: 'No staff yet')
                    else
                      TGroup(
                        children: [
                          for (final s in _staff)
                            TRow(
                              leading: TAvatar(
                                imageUrl: PhotoStore.isUsable(s['passport_url']?.toString()) ? s['passport_url'] : null,
                                name: s['full_name']?.toString() ?? '?',
                                size: 44,
                              ),
                              title: s['full_name']?.toString() ?? '',
                              subtitle: _roleText(s),
                              trailing: TPill('Card', small: true, leading: const Icon(Icons.badge_rounded, size: 15), onTap: () => _open(s)),
                              onTap: () => _open(s),
                            ),
                        ],
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
