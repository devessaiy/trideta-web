import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/screens/super_admin/owner_views/school_master_details_screen.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:url_launcher/url_launcher.dart';

String ownerErr(Object e) {
  if (e is PostgrestException && e.code == 'P0001') return e.message;
  return 'Could not reach the server. Check your connection and try again.';
}

String ownerRoleLabel(String? role) => switch ((role ?? '').toLowerCase()) {
      'admin' => 'Admin',
      'teacher' => 'Teacher',
      'bursar' || 'finance' => 'Bursar',
      'parent' => 'Parent',
      _ => (role == null || role.isEmpty) ? 'User' : role,
    };

String ownerDate(dynamic v, {bool time = false}) {
  final t = DateTime.tryParse(v?.toString() ?? '')?.toLocal();
  if (t == null) return '';
  return DateFormat(time ? 'd MMM yyyy, h:mm a' : 'd MMM yyyy').format(t);
}

/// One user, for Trideta: details, appeals, and block / unblock with a reason
/// the user sees when they try to log in. Returns true when something changed.
class OwnerUserDetailScreen extends StatefulWidget {
  final Map<String, dynamic> profile;
  final String? schoolName;
  const OwnerUserDetailScreen({super.key, required this.profile, this.schoolName});

  @override
  State<OwnerUserDetailScreen> createState() => _OwnerUserDetailScreenState();
}

class _OwnerUserDetailScreenState extends State<OwnerUserDetailScreen> {
  final _db = Supabase.instance.client;
  late Map<String, dynamic> _p = widget.profile;
  List<Map<String, dynamic>> _appeals = [];
  bool _busy = false;
  bool _changed = false;

  String get _id => _p['id'].toString();
  bool get _blocked => _p['is_suspended'] == true;
  String get _name => (_p['full_name']?.toString().trim().isNotEmpty ?? false) ? _p['full_name'].toString() : 'No name';
  String? get _phone {
    final v = (_p['phone'] ?? _p['phone_number'])?.toString().trim();
    return (v == null || v.isEmpty) ? null : v;
  }

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      final row = await _db.from('profiles').select().eq('id', _id).maybeSingle();
      List<Map<String, dynamic>> appeals = [];
      try {
        appeals = List<Map<String, dynamic>>.from(
          await _db.from('account_appeals').select().eq('user_id', _id).order('created_at', ascending: false).limit(10),
        );
      } catch (_) {
        // Appeals are not set up on this database yet.
      }
      if (!mounted) return;
      setState(() {
        if (row != null) _p = Map<String, dynamic>.from(row);
        _appeals = appeals;
      });
    } catch (_) {}
  }

  Future<void> _block() async {
    final reason = TextEditingController();
    final go = await showTSheet<bool>(
      context,
      builder: (ctx) {
        final d = TD.dark(ctx);
        return StatefulBuilder(
          builder: (ctx, setSheet) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Block $_name?', style: TD.h(d, size: 20)),
              const SizedBox(height: 4),
              Text(
                'They will be signed out and cannot log in. Their data is kept. '
                'They will see this reason and can ask you to unblock them.',
                style: TD.u(d, size: 13.5),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: reason,
                autofocus: true,
                minLines: 3,
                maxLines: 6,
                maxLength: 500,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setSheet(() {}),
                decoration: const InputDecoration(labelText: 'Reason (the user will see this)'),
              ),
              const SizedBox(height: 8),
              TButton(
                'Block account',
                icon: Icons.block_rounded,
                danger: true,
                onPressed: reason.text.trim().length < 5 ? null : () => Navigator.pop(ctx, true),
              ),
            ],
          ),
        );
      },
    );
    if (go != true) {
      reason.dispose();
      return;
    }
    await _run(() => _db.rpc('owner_set_user_block', params: {'p_user': _id, 'p_block': true, 'p_reason': reason.text.trim()}),
        done: '$_name is blocked.');
    reason.dispose();
  }

  Future<void> _unblock() async {
    final go = await showTConfirm(
      context,
      icon: Icons.lock_open_rounded,
      title: 'Unblock $_name?',
      message: 'They can log in and use Trideta again. A waiting appeal is marked accepted.',
      confirmLabel: 'Unblock',
    );
    if (!go) return;
    await _run(() => _db.rpc('owner_set_user_block', params: {'p_user': _id, 'p_block': false}), done: '$_name can log in again.');
  }

  Future<void> _answerAppeal(Map<String, dynamic> a, bool accept) async {
    final note = TextEditingController();
    final go = accept
        ? await showTConfirm(
            context,
            icon: Icons.lock_open_rounded,
            title: 'Accept and unblock?',
            message: '$_name will be able to log in again.',
            confirmLabel: 'Unblock',
          )
        : await showTSheet<bool>(
            context,
            builder: (ctx) {
              final d = TD.dark(ctx);
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Keep the block?', style: TD.h(d, size: 20)),
                  const SizedBox(height: 4),
                  Text('Optionally tell them why. They see this note.', style: TD.u(d, size: 13.5)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: note,
                    minLines: 2,
                    maxLines: 5,
                    maxLength: 500,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: 'Note to the user (optional)'),
                  ),
                  const SizedBox(height: 8),
                  TButton('Turn down appeal', danger: true, onPressed: () => Navigator.pop(ctx, true)),
                ],
              );
            },
          ) ==
            true;
    if (go) {
      await _run(
        () => _db.rpc('owner_review_appeal', params: {'p_id': a['id'], 'p_accept': accept, 'p_note': note.text.trim()}),
        done: accept ? '$_name can log in again.' : 'Appeal turned down.',
      );
    }
    note.dispose();
  }

  Future<void> _run(Future<dynamic> Function() call, {required String done}) async {
    setState(() => _busy = true);
    try {
      await call();
      _changed = true;
      await _reload();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      if (mounted) await showTNotice(context, title: 'Not done', message: ownerErr(e), icon: Icons.error_outline_rounded);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openSchool() async {
    final id = _p['school_id']?.toString();
    if (id == null) return;
    try {
      final school = await _db.from('schools').select().eq('id', id).single();
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => SchoolMasterDetailsScreen(school: school)));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ownerErr(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final email = _p['email']?.toString();
    final phone = _phone;
    final pending = _appeals.where((a) => a['status'] == 'pending').toList();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: TPage(
        title: 'User',
        onRefresh: _reload,
        children: [
          TMaxWidth(
            maxWidth: 680,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(color: _blocked ? TD.red(d) : TD.mint(d), borderRadius: BorderRadius.circular(32)),
                  child: Row(
                    children: [
                      TAvatar(imageUrl: _p['passport_url']?.toString(), name: _name, size: 64, background: TD.card(d)),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TD.h(d, size: 20)),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                TTag(ownerRoleLabel(_p['role']?.toString()), icon: Icons.badge_outlined),
                                _blocked
                                    ? const TTag('Blocked', tone: TTone.danger, icon: Icons.block_rounded)
                                    : const TTag('Active', tone: TTone.success, icon: Icons.check_circle_rounded),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (_blocked) ...[
                  const SizedBox(height: 12),
                  TNotice(
                    (_p['suspension_reason']?.toString().isNotEmpty ?? false)
                        ? _p['suspension_reason'].toString()
                        : 'No reason was written (blocked before reasons were kept).',
                    title: _p['suspended_at'] == null ? 'Blocked' : 'Blocked on ${ownerDate(_p['suspended_at'])}',
                    tone: TTone.danger,
                    icon: Icons.block_rounded,
                  ),
                ],
                if (pending.isNotEmpty) ...[
                  const TLabel('Appeal waiting'),
                  for (final a in pending) _appealCard(a, d, open: true),
                ],
                const TLabel('Details'),
                TGroup(
                  children: [
                    // Value on top, label under it: long emails wrap instead of
                    // running into the label or the card's edge.
                    if (email != null && email.isNotEmpty)
                      TRow(icon: Icons.alternate_email_rounded, title: email, subtitle: 'Email'),
                    if (phone != null) TRow(icon: Icons.phone_outlined, title: phone, subtitle: 'Phone'),
                    TRow(
                      icon: Icons.domain_rounded,
                      title: widget.schoolName ?? (_p['school_id'] == null ? 'No school' : 'Unknown school'),
                      subtitle: 'School',
                    ),
                    if (_p['designation']?.toString().isNotEmpty ?? false)
                      TRow(icon: Icons.work_outline_rounded, title: _p['designation'].toString(), subtitle: 'Position'),
                    if (_p['created_at'] != null)
                      TRow(icon: Icons.event_outlined, title: ownerDate(_p['created_at']), subtitle: 'Joined'),
                  ],
                ),
                const TLabel('Actions'),
                TGroup(
                  children: [
                    if (phone != null)
                      TRow(icon: Icons.call_outlined, title: 'Call', subtitle: phone, onTap: () => launchUrl(Uri(scheme: 'tel', path: phone))),
                    if (email != null && email.isNotEmpty && !email.endsWith('@trideta.com'))
                      TRow(icon: Icons.mail_outline_rounded, title: 'Send email', subtitle: email, onTap: () => launchUrl(Uri(scheme: 'mailto', path: email))),
                    if (_p['school_id'] != null)
                      TRow(icon: Icons.domain_rounded, title: 'Open school', subtitle: widget.schoolName, onTap: _openSchool),
                  ],
                ),
                const SizedBox(height: 16),
                _blocked
                    ? TButton('Unblock account', icon: Icons.lock_open_rounded, loading: _busy, onPressed: _busy ? null : _unblock)
                    : TButton('Block account', icon: Icons.block_rounded, danger: true, secondary: true, loading: _busy, onPressed: _busy ? null : _block),
                if (_appeals.any((a) => a['status'] != 'pending')) ...[
                  const TLabel('Earlier appeals'),
                  for (final a in _appeals.where((a) => a['status'] != 'pending')) _appealCard(a, d),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _appealCard(Map<String, dynamic> a, bool d, {bool open = false}) {
    final status = a['status']?.toString();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TCard(
        color: open ? TD.yellow(d) : TD.card(d),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(ownerDate(a['created_at'], time: true), style: TD.u(d, size: 12.5))),
                if (!open)
                  TTag(status == 'accepted' ? 'Accepted' : 'Turned down', tone: status == 'accepted' ? TTone.success : TTone.warning),
              ],
            ),
            const SizedBox(height: 6),
            Text(a['message']?.toString() ?? '', style: TextStyle(color: TD.ink(d), fontSize: 14.5, height: 1.4)),
            if (!open && (a['review_note']?.toString().isNotEmpty ?? false)) ...[
              const SizedBox(height: 6),
              Text('Your note: ${a['review_note']}', style: TD.u(d, size: 13)),
            ],
            if (open) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: TButton('Keep blocked', secondary: true, height: 46, onPressed: _busy ? null : () => _answerAppeal(a, false))),
                  const SizedBox(width: 10),
                  Expanded(child: TButton('Unblock', height: 46, onPressed: _busy ? null : () => _answerAppeal(a, true))),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
