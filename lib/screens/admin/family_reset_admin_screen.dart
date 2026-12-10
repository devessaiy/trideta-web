import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// Admin: parents who forgot a profile PIN and its security answer ask the
/// school to reset it. Approving clears the PIN and question; the family then
/// creates new ones. The database checks the admin belongs to one of the
/// child's schools (decide_family_reset).

SupabaseClient get _db => Supabase.instance.client;

String _err(Object e) {
  if (e is PostgrestException && e.code == 'P0001') return e.message;
  return 'Could not reach the server. Check your connection and try again.';
}

Future<List<Map<String, dynamic>>> _requests() async {
  final rows = await _db.rpc('school_family_reset_requests');
  return [for (final r in (rows as List)) Map<String, dynamic>.from(r as Map)];
}

/// Row for the admin menu; shows only while requests are waiting.
class AdminProfileResetRow extends StatefulWidget {
  const AdminProfileResetRow({super.key});

  @override
  State<AdminProfileResetRow> createState() => _AdminProfileResetRowState();
}

class _AdminProfileResetRowState extends State<AdminProfileResetRow> {
  int _waiting = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await _requests();
      if (mounted) setState(() => _waiting = rows.length);
    } catch (_) {
      // Not set up on this database yet, or offline: show nothing.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_waiting == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TGroup(
        children: [
          TRow(
            icon: Icons.lock_reset_rounded,
            title: 'Profile PIN resets',
            subtitle: '$_waiting waiting for you',
            onTap: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const FamilyResetAdminScreen()));
              _load();
            },
          ),
        ],
      ),
    );
  }
}

class FamilyResetAdminScreen extends StatefulWidget {
  const FamilyResetAdminScreen({super.key});

  @override
  State<FamilyResetAdminScreen> createState() => _FamilyResetAdminScreenState();
}

class _FamilyResetAdminScreenState extends State<FamilyResetAdminScreen> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  String? _error;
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
      final rows = await _requests();
      if (mounted) setState(() => _rows = rows);
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _decide(Map<String, dynamic> r, bool approve) async {
    final who = r['kind'] == 'parent' ? "the parent's own profile" : "${r['profile_name']}'s profile";
    final go = await showTConfirm(
      context,
      icon: approve ? Icons.lock_reset_rounded : Icons.block_rounded,
      title: approve ? 'Reset the PIN?' : 'Turn down this request?',
      message: approve
          ? 'This clears the PIN and security question for $who. The next time it is opened, '
              'the family will create new ones. Only approve if you are sure the request is really from this parent.'
          : 'The PIN stays as it is.',
      confirmLabel: approve ? 'Reset PIN' : 'Turn down',
      danger: !approve,
    );
    if (!go || !mounted) return;
    final id = r['id'].toString();
    setState(() => _busy.add(id));
    try {
      await _db.rpc('decide_family_reset', params: {'p_request': id, 'p_approve': approve});
      if (!mounted) return;
      setState(() => _rows.removeWhere((x) => x['id'].toString() == id));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(approve ? 'PIN reset. The family can now create a new one.' : 'Request turned down.')),
      );
    } catch (e) {
      if (mounted) {
        await showTNotice(context, title: 'Not done', message: _err(e), icon: Icons.error_outline_rounded);
        _load();
      }
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return TPage(
      title: 'Profile PIN resets',
      onRefresh: _load,
      children: [
        TMaxWidth(
          maxWidth: 680,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const TNotice(
                'Parents ask for this when they forget a profile PIN and its security answer. '
                'Call the parent first if you are not sure the request is theirs.',
                tone: TTone.info,
              ),
              const SizedBox(height: 12),
              if (_loading && _rows.isEmpty)
                Padding(padding: const EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: TD.ink(d))))
              else if (_error != null)
                TEmpty(
                  icon: Icons.cloud_off_rounded,
                  title: 'Could not load requests',
                  message: _error,
                  action: TButton('Try again', secondary: true, expand: false, onPressed: _load),
                )
              else if (_rows.isEmpty)
                const TEmpty(icon: Icons.lock_rounded, title: 'No requests', message: 'Nothing is waiting for you.')
              else
                for (final r in _rows) _requestCard(r, d),
            ],
          ),
        ),
      ],
    );
  }

  Widget _requestCard(Map<String, dynamic> r, bool d) {
    final id = r['id'].toString();
    final busy = _busy.contains(id);
    final students = [for (final s in (r['students'] as List? ?? const [])) Map<String, dynamic>.from(s as Map)];
    final asked = DateTime.tryParse(r['requested_at']?.toString() ?? '')?.toLocal();
    final parentName = (r['parent_name']?.toString().trim().isNotEmpty ?? false) ? r['parent_name'].toString() : 'Parent';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TCard(
        color: TD.card(d),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              r['kind'] == 'parent' ? "$parentName's own profile" : "${r['profile_name']}'s profile",
              style: TD.h(d, size: 17),
            ),
            const SizedBox(height: 2),
            Text(
              [parentName, r['parent_email'], if (asked != null) DateFormat('d MMM, h:mm a').format(asked)]
                  .where((x) => x != null && x.toString().isNotEmpty)
                  .join(' · '),
              style: TD.u(d, size: 13),
            ),
            const SizedBox(height: 10),
            for (final s in students)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    TAvatar(imageUrl: s['passport_url']?.toString(), name: s['name']?.toString() ?? 'S', size: 36),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        [s['name'], s['class_level'], s['admission_no']]
                            .where((x) => x != null && x.toString().isNotEmpty)
                            .join(' · '),
                        style: TextStyle(color: TD.ink(d), fontSize: 13.5),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TButton('Turn down', secondary: true, height: 46, onPressed: busy ? null : () => _decide(r, false)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TButton('Reset PIN', loading: busy, height: 46, onPressed: busy ? null : () => _decide(r, true)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
