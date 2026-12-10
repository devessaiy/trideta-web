import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// Shown when the login is refused because Trideta blocked the account. The
/// person is signed out, so the email and password they just typed are sent
/// to the database once more, which checks them itself and only then returns
/// the reason and lets them appeal (blocked_account_status,
/// submit_account_appeal). Nothing is kept on the phone.
class BlockedAccountScreen extends StatefulWidget {
  final String email;
  final String password;
  const BlockedAccountScreen({super.key, required this.email, required this.password});

  @override
  State<BlockedAccountScreen> createState() => _BlockedAccountScreenState();
}

class _BlockedAccountScreenState extends State<BlockedAccountScreen> {
  final _db = Supabase.instance.client;
  final _message = TextEditingController();
  Map<String, dynamic>? _status;
  String? _error;
  bool _loading = true;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = Map<String, dynamic>.from(
        await _db.rpc('blocked_account_status', params: {'p_email': widget.email, 'p_password': widget.password}) as Map,
      );
      if (!mounted) return;
      setState(() {
        if (res['ok'] == true) {
          _status = res;
        } else {
          _error = res['message']?.toString();
        }
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not reach the server. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _send() async {
    if (_message.text.trim().length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please explain in a few sentences why the account should be unblocked.')),
      );
      return;
    }
    setState(() => _sending = true);
    try {
      final res = Map<String, dynamic>.from(
        await _db.rpc('submit_account_appeal', params: {
          'p_email': widget.email,
          'p_password': widget.password,
          'p_message': _message.text,
        }) as Map,
      );
      if (!mounted) return;
      if (res['ok'] == true) {
        _message.clear();
        await showTNotice(
          context,
          title: 'Appeal sent',
          message: 'Trideta will read it and reply. Log in again later to see the answer.',
          icon: Icons.mark_email_read_outlined,
        );
        _load();
      } else {
        await showTNotice(context, title: 'Not sent', message: res['message']?.toString(), icon: Icons.info_outline_rounded);
      }
    } catch (_) {
      if (mounted) {
        await showTNotice(context, title: 'Not sent', message: 'Could not reach the server. Please try again.', icon: Icons.cloud_off_rounded);
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _date(dynamic v) {
    final t = DateTime.tryParse(v?.toString() ?? '')?.toLocal();
    return t == null ? '' : DateFormat('d MMM yyyy').format(t);
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final s = _status;
    final appeal = s?['appeal'] is Map ? Map<String, dynamic>.from(s!['appeal'] as Map) : null;
    final appealStatus = appeal?['status']?.toString();

    return TPage(
      title: 'Account blocked',
      onRefresh: _load,
      children: [
        TMaxWidth(
          maxWidth: 620,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_loading)
                Padding(padding: const EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: TD.ink(d))))
              else if (s == null)
                TEmpty(
                  icon: Icons.block_rounded,
                  title: 'This account is blocked',
                  message: _error ?? 'Please contact Trideta support.',
                  action: TButton('Try again', secondary: true, expand: false, onPressed: _load),
                )
              else ...[
                THero(
                  color: TD.red(d),
                  label: s['blocked_at'] == null ? 'Blocked' : 'Blocked on ${_date(s['blocked_at'])}',
                  value: (s['name']?.toString().trim().isNotEmpty ?? false) ? s['name'].toString() : 'Your account',
                  caption: 'You cannot log in while the account is blocked. Your data is kept safe.',
                  trailing: const TChip(icon: Icons.block_rounded, size: 48),
                ),
                const TLabel('Reason'),
                TCard(color: TD.card(d), child: Text(s['reason']?.toString() ?? '', style: TextStyle(color: TD.ink(d), fontSize: 15, height: 1.45))),
                if (appeal != null) ...[
                  const TLabel('Your appeal'),
                  TNotice(
                    appealStatus == 'pending'
                        ? 'Sent on ${_date(appeal['sent_at'])}. Trideta has not answered yet.'
                        : appealStatus == 'declined'
                            ? (appeal['note']?.toString().isNotEmpty ?? false)
                                ? 'Trideta kept the block: ${appeal['note']}'
                                : 'Trideta kept the block.'
                            : 'Your appeal was accepted.',
                    title: appealStatus == 'pending' ? 'Waiting for Trideta' : (appealStatus == 'declined' ? 'Appeal turned down' : 'Accepted'),
                    tone: appealStatus == 'declined' ? TTone.warning : TTone.info,
                  ),
                ],
                if (appealStatus != 'pending') ...[
                  const TLabel('Ask to be unblocked'),
                  TextField(
                    controller: _message,
                    minLines: 4,
                    maxLines: 8,
                    maxLength: 1000,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText: 'Explain what happened and why the account should be unblocked.',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TButton('Send appeal', icon: Icons.send_rounded, loading: _sending, onPressed: _sending ? null : _send),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }
}
