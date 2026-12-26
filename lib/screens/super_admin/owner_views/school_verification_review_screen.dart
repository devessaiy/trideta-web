import 'package:trideta_v2/theme/t.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Trideta's list of new schools waiting for verification: the school's
/// details, its admin, and the live photo (a link that expires in 10 minutes).
class SchoolVerificationReviewScreen extends StatefulWidget {
  const SchoolVerificationReviewScreen({super.key});

  @override
  State<SchoolVerificationReviewScreen> createState() =>
      _SchoolVerificationReviewScreenState();
}

class _SchoolVerificationReviewScreenState
    extends State<SchoolVerificationReviewScreen> {
  final _supabase = Supabase.instance.client;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _schools = [];
  final Map<String, Map<String, dynamic>> _admins = {};
  final Map<String, String> _photoUrls = {};
  final Set<String> _busy = {};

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
      final rows = await _supabase
          .from('schools')
          .select(
            'id, name, acronym, address, contact_phone, created_at, verification_status, '
            'rejection_reason, verification_photo_path, verification_submitted_at',
          )
          .neq('verification_status', 'approved')
          .order('verification_submitted_at', ascending: true, nullsFirst: false);
      final schools = List<Map<String, dynamic>>.from(rows);
      final ids = schools.map((s) => s['id']).toList();
      _admins.clear();
      _photoUrls.clear();
      if (ids.isNotEmpty) {
        final admins = await _supabase
            .from('profiles')
            .select('school_id, full_name, email, phone, role')
            .inFilter('school_id', ids)
            .inFilter('role', ['Admin', 'admin', 'Principal', 'principal']);
        for (final a in admins) {
          _admins.putIfAbsent(a['school_id'].toString(), () => a);
        }
        for (final s in schools) {
          final path = (s['verification_photo_path'] ?? '').toString();
          if (path.isEmpty) continue;
          try {
            _photoUrls[s['id'].toString()] = await _supabase.storage
                .from('school_verification')
                .createSignedUrl(path, 600);
          } catch (_) {}
        }
      }
      if (!mounted) return;
      setState(() {
        _schools = schools;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load the schools. Check your connection.';
        _loading = false;
      });
    }
  }

  Future<void> _review(Map<String, dynamic> school, bool approve) async {
    String? reason;
    if (!approve) {
      reason = await _askReason(school['name']?.toString() ?? 'this school');
      if (reason == null) return;
    } else {
      // Trideta can approve a school that has not sent its live photo, for
      // example one it already knows. Only a Trideta owner (super admin) can
      // approve at all: review_school_verification refuses anyone else, and
      // the schools table's guard stops a school changing its own status.
      final noPhoto = (school['verification_photo_path'] ?? '').toString().isEmpty;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(noPhoto ? 'Approve without a live photo?' : 'Approve this school?'),
          content: Text(
            noPhoto
                ? '${school['name']} has not sent its live photo, so Trideta has not seen who registered it. '
                    'Approve only if you know this school. It will be able to add students, staff, fees and results.'
                : '${school['name']} will be able to add students, staff, fees and results.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(noPhoto ? 'Approve without photo' : 'Approve'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }

    final id = school['id'].toString();
    setState(() => _busy.add(id));
    try {
      await _supabase.rpc(
        'review_school_verification',
        params: {'p_school_id': id, 'p_approve': approve, 'p_reason': reason},
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: approve ? Colors.green : TD.warning(false),
          content: Text(
            approve
                ? '${school['name']} is approved. Its admin has been notified.'
                : '${school['name']} was rejected. Its admin has been notified.',
          ),
        ),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.red,
          content: Text(
            e is PostgrestException ? e.message : 'Could not save. Try again.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<String?> _askReason(String name) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Reject $name?'),
        content: TextField(
          controller: controller,
          textCapitalization: TextCapitalization.sentences,
          autofocus: true,
          maxLength: 300,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Reason (the school admin will see this)',
            hintText: 'e.g. The photo does not show the school.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () {
              final r = controller.text.trim();
              if (r.isEmpty) return;
              Navigator.pop(ctx, r);
            },
            child: const Text('Reject'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  String _date(dynamic v) {
    final d = DateTime.tryParse(v?.toString() ?? '')?.toLocal();
    if (d == null) return '-';
    return '${d.day}/${d.month}/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('School verification'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : _schools.isEmpty
                  ? const Center(child: Text('No school is waiting for verification.'))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: _schools.length,
                        itemBuilder: (_, i) => _card(_schools[i]),
                      ),
                    ),
    );
  }

  Widget _card(Map<String, dynamic> s) {
    final id = s['id'].toString();
    final admin = _admins[id];
    final photo = _photoUrls[id];
    final status = (s['verification_status'] ?? '').toString();
    final busy = _busy.contains(id);
    final grey = Colors.grey.shade600;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Card(
          margin: const EdgeInsets.only(bottom: 16),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        (s['name'] ?? 'Unnamed school').toString(),
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
                      ),
                    ),
                    Chip(
                      label: Text(
                        status == 'rejected'
                            ? 'REJECTED'
                            : photo == null && s['verification_photo_path'] == null
                                ? 'NO PHOTO YET'
                                : 'WAITING',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text('Registered: ${_date(s['created_at'])}', style: TextStyle(color: grey)),
                if (s['verification_submitted_at'] != null)
                  Text('Photo sent: ${_date(s['verification_submitted_at'])}',
                      style: TextStyle(color: grey)),
                if (admin != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Admin: ${admin['full_name'] ?? '-'} · ${admin['email'] ?? '-'} · ${admin['phone'] ?? '-'}',
                    style: TextStyle(color: grey),
                  ),
                ],
                if ((s['address'] ?? '').toString().isNotEmpty)
                  Text('Address: ${s['address']}', style: TextStyle(color: grey)),
                if (status == 'rejected' && (s['rejection_reason'] ?? '').toString().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('Last reason: ${s['rejection_reason']}',
                        style: const TextStyle(color: Colors.red)),
                  ),
                const SizedBox(height: 12),
                if (photo != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.network(
                      photo,
                      height: 320,
                      width: double.infinity,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) =>
                          const Text('The photo could not be shown. Tap refresh.'),
                    ),
                  )
                else
                  Text(
                    'The school has not sent its live photo yet.',
                    style: TextStyle(color: grey, fontStyle: FontStyle.italic),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: busy ? null : () => _review(s, false),
                        style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                        icon: const Icon(Icons.close_rounded),
                        label: const Text('Reject'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: busy ? null : () => _review(s, true),
                        style: FilledButton.styleFrom(),
                        icon: const Icon(Icons.check_rounded),
                        label: Text((s['verification_photo_path'] ?? '').toString().isEmpty ? 'Approve without photo' : 'Approve'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),),
      ),
    );
  }
}
