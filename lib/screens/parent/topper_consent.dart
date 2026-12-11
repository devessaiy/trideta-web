import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// Weekly quiz stars: a school may name its top quiz children in a post, but
/// only after the parent says yes. These widgets live on the parent's side
/// (behind the parent PIN), never in a child profile.

String _name(Map<String, dynamic> c) {
  final n = (c['first_name'] ?? 'Your child').toString().trim();
  return n == n.toLowerCase() && n.isNotEmpty ? n[0].toUpperCase() + n.substring(1) : n;
}

Future<List<Map<String, dynamic>>> _loadConsents() async {
  final res = await Supabase.instance.client.rpc('my_topper_consents');
  return List<Map<String, dynamic>>.from(res as List);
}

Future<void> _answer(String studentId, bool allow) =>
    Supabase.instance.client.rpc('set_topper_consent', params: {'p_student': studentId, 'p_allow': allow});

/// Parent home card, shown only while a school is waiting for an answer.
class TopperConsentCard extends StatefulWidget {
  const TopperConsentCard({super.key});

  @override
  State<TopperConsentCard> createState() => _TopperConsentCardState();
}

class _TopperConsentCardState extends State<TopperConsentCard> {
  List<Map<String, dynamic>> _asked = [];
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final all = await _loadConsents();
      if (mounted) setState(() => _asked = all.where((c) => c['status'] == 'asked').toList());
    } catch (_) {}
  }

  Future<void> _reply(Map<String, dynamic> c, bool allow) async {
    final id = c['student_id'].toString();
    setState(() => _busy.add(id));
    try {
      await _answer(id, allow);
      if (!mounted) return;
      setState(() => _asked.removeWhere((x) => x['student_id'].toString() == id));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(allow
            ? '${_name(c)} can be named as a quiz star. You can change this in your profile.'
            : 'Thanks. ${_name(c)} will not be named.'),
      ));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save. Check your connection and try again.')),
        );
      }
    }
    if (mounted) setState(() => _busy.remove(id));
  }

  @override
  Widget build(BuildContext context) {
    if (_asked.isEmpty) return const SizedBox.shrink();
    final d = TD.dark(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final c in _asked)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: TCard(
              color: TD.yellow(d),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const TChip(icon: Icons.emoji_events_outlined, size: 44),
                      const SizedBox(width: 12),
                      Expanded(child: Text('Celebrate ${_name(c)}?', style: TD.t(d).copyWith(fontSize: 16))),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '${c['school_name'] ?? 'The school'} would like to name ${_name(c)} as one of this week\'s quiz stars '
                    'in a post on the school feed. Only the first name, last initial and class are shown, never a photo.',
                    style: TextStyle(color: TD.ink(d), fontSize: 14, height: 1.4),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TButton('No, thanks', secondary: true, height: 46,
                            onPressed: _busy.contains(c['student_id'].toString()) ? null : () => _reply(c, false)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TButton('Yes, allow', height: 46,
                            loading: _busy.contains(c['student_id'].toString()),
                            onPressed: _busy.contains(c['student_id'].toString()) ? null : () => _reply(c, true)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Parent settings: may each child be named as a quiz star?
class TopperConsentScreen extends StatefulWidget {
  const TopperConsentScreen({super.key});

  @override
  State<TopperConsentScreen> createState() => _TopperConsentScreenState();
}

class _TopperConsentScreenState extends State<TopperConsentScreen> {
  List<Map<String, dynamic>> _kids = [];
  bool _loading = true;
  bool _failed = false;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final all = await _loadConsents();
      if (mounted) {
        setState(() {
          _kids = all;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  Future<void> _set(Map<String, dynamic> c, bool allow) async {
    final id = c['student_id'].toString();
    final before = c['status'];
    setState(() {
      _busy.add(id);
      c['status'] = allow ? 'allowed' : 'declined';
    });
    try {
      await _answer(id, allow);
    } catch (_) {
      if (mounted) {
        setState(() => c['status'] = before);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save. Check your connection and try again.')),
        );
      }
    }
    if (mounted) setState(() => _busy.remove(id));
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return TPage(
      title: 'Quiz star posts',
      onRefresh: _load,
      children: [
        TMaxWidth(
          maxWidth: 680,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const TNotice(
                'Each week a school can celebrate its top quiz children in a post. A child is only named if you allow it. '
                'Only the first name, last initial and class are shown, never a photo.',
                icon: Icons.emoji_events_outlined,
              ),
              const SizedBox(height: 12),
              if (_loading && _kids.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 40),
                  child: Center(child: CircularProgressIndicator(color: TD.ink(d))),
                )
              else if (_failed)
                TEmpty(
                  icon: Icons.cloud_off_rounded,
                  title: 'Could not load',
                  message: 'Check your connection.',
                  action: TButton('Try again', secondary: true, expand: false, onPressed: _load),
                )
              else if (_kids.isEmpty)
                const TEmpty(icon: Icons.child_care_rounded, title: 'No children linked yet')
              else
                TGroup(
                  children: [
                    for (final c in _kids)
                      TRow(
                        icon: Icons.child_care_rounded,
                        title: _name(c),
                        subtitle: '${c['school_name'] ?? ''}'
                            '${c['status'] == 'asked' ? ' · The school is asking' : ''}',
                        trailing: Switch(
                          value: c['status'] == 'allowed',
                          onChanged: _busy.contains(c['student_id'].toString()) ? null : (v) => _set(c, v),
                        ),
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
