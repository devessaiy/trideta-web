import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:trideta_v2/screens/admin/components/id_card_designs.dart';
import 'package:trideta_v2/screens/admin/id_card_preview_screen.dart';
import 'package:trideta_v2/utils/db_messages.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';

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
    final primary = Theme.of(context).primaryColor;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Staff ID Cards',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        centerTitle: true,
      ),
      body: _loading
          ? Center(child: TridetaLoader(color: primary))
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.separated(
                itemCount: _staff.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final s = _staff[i];
                  final photo = s['passport_url']?.toString();
                  return ListTile(
                    leading: CircleAvatar(
                      backgroundImage:
                          photo != null && PhotoStore.isUsable(photo)
                          ? PhotoStore.image(photo)
                          : null,
                      child: photo != null && PhotoStore.isUsable(photo)
                          ? null
                          : const Icon(Icons.person),
                    ),
                    title: Text(
                      s['full_name']?.toString() ?? '',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(_roleText(s)),
                    trailing: OutlinedButton.icon(
                      onPressed: () => _open(s),
                      icon: const Icon(Icons.badge_rounded, size: 16),
                      label: const Text('CARD'),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
