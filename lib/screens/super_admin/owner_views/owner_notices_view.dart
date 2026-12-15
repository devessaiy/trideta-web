import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/services/trideta_notices.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/widgets/trideta_notice_card.dart';

final _when = DateFormat('d MMM yyyy, h:mm a');

/// Trideta super admin: update notices shown to every user of the app
/// (admins, teachers, bursars, parents and students).
class OwnerNoticesView extends StatefulWidget {
  const OwnerNoticesView({super.key});

  @override
  State<OwnerNoticesView> createState() => _OwnerNoticesViewState();
}

class _OwnerNoticesViewState extends State<OwnerNoticesView> {
  List<TridetaNotice> _notices = [];
  final Map<String, int> _seen = {};
  bool _loading = true;
  String? _error;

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
      final list = await TridetaNotices.all();
      if (!mounted) return;
      setState(() {
        _notices = list;
        _loading = false;
      });
      for (final n in list.take(20)) {
        TridetaNotices.dismissCount(n.id).then((c) {
          if (mounted) setState(() => _seen[n.id] = c);
        }).catchError((_) {});
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Could not load notices. Pull down to try again.';
        });
      }
    }
  }

  Future<void> _edit([TridetaNotice? n]) async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => OwnerNoticeEditor(notice: n)));
    if (saved == true) _load();
  }

  Future<void> _endNow(TridetaNotice n) async {
    final ok = await showTConfirm(
      context,
      icon: Icons.stop_circle_outlined,
      title: 'End this notice now?',
      message: 'It stops showing to users straight away. You can edit the dates later to show it again.',
      confirmLabel: 'End now',
    );
    if (!ok) return;
    try {
      final now = DateTime.now();
      // active_to must be after active_from; for a scheduled notice, pull both in.
      await TridetaNotices.save({
        if (n.activeFrom.isAfter(now)) 'active_from': now.subtract(const Duration(minutes: 1)).toUtc().toIso8601String(),
        'active_to': now.toUtc().toIso8601String(),
      }, id: n.id);
      _load();
    } catch (e) {
      if (mounted) showTSnack(context, 'Could not end the notice.', error: true);
    }
  }

  Future<void> _delete(TridetaNotice n) async {
    final ok = await showTConfirm(
      context,
      icon: Icons.delete_outline_rounded,
      title: 'Delete this notice?',
      message: 'This permanently deletes "${n.title}" and who dismissed it. This cannot be undone. Use "End now" to keep a record instead.',
      confirmLabel: 'Delete',
      danger: true,
    );
    if (!ok) return;
    try {
      await TridetaNotices.delete(n.id);
      _load();
    } catch (_) {
      if (mounted) showTSnack(context, 'Could not delete the notice.', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final now = DateTime.now();
    return TPage(
      title: 'Trideta notices',
      onRefresh: _load,
      trailing: TRoundButton(
        icon: Icons.add_rounded,
        tooltip: 'New notice',
        background: TD.ink(d),
        color: TD.onInk(d),
        onTap: () => _edit(),
      ),
      children: [
        TMaxWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              THero(
                color: TD.blue(d),
                label: 'Update notices',
                value: '${_notices.where((n) => n.isActiveAt(now)).length} live now',
                caption: 'Notices show on every home screen: admins, teachers, bursars, parents and students. '
                    'Each person can close a notice for themselves.',
                trailing: const TChip(icon: Icons.campaign_rounded, size: 48),
              ),
              if (_loading)
                Padding(padding: const EdgeInsets.all(32), child: Center(child: CircularProgressIndicator(color: TD.ink(d))))
              else if (_error != null)
                TEmpty(icon: Icons.cloud_off_rounded, title: 'Not loaded', message: _error)
              else if (_notices.isEmpty)
                TEmpty(
                  icon: Icons.campaign_outlined,
                  title: 'No notices yet',
                  message: 'Write your first update notice.',
                  action: TButton('New notice', icon: Icons.add_rounded, expand: false, onPressed: () => _edit()),
                )
              else ...[
                const TLabel('All notices'),
                for (final n in _notices) _tile(n, d, now),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _tile(TridetaNotice n, bool d, DateTime now) {
    final status = n.statusAt(now);
    final tone = switch (status) { 'Live' => TTone.success, 'Scheduled' => TTone.info, _ => TTone.neutral };
    return TCard(
      color: TD.card(d),
      onTap: () => _edit(n),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TTag(status, tone: tone),
              const SizedBox(width: 6),
              TTag(n.major ? 'Major' : 'Minor', tone: n.major ? TTone.danger : TTone.neutral),
              const Spacer(),
              PopupMenuButton<String>(
                icon: Icon(Icons.more_horiz_rounded, color: TD.muted(d)),
                onSelected: (v) => switch (v) { 'edit' => _edit(n), 'end' => _endNow(n), _ => _delete(n) },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  if (status != 'Ended') const PopupMenuItem(value: 'end', child: Text('End now')),
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
          Text(n.title, style: TD.t(d)),
          const SizedBox(height: 3),
          Text(n.body, maxLines: 2, overflow: TextOverflow.ellipsis, style: TD.u(d, size: 13)),
          const SizedBox(height: 6),
          Text(
            '${_when.format(n.activeFrom)} → ${n.activeTo == null ? 'no end date' : _when.format(n.activeTo!)}'
            '${_seen[n.id] == null ? '' : ' · closed by ${_seen[n.id]}'}',
            style: TD.u(d, size: 12),
          ),
        ],
      ),
    );
  }
}

/// Write or edit one notice, with a live preview of the home-screen card.
class OwnerNoticeEditor extends StatefulWidget {
  final TridetaNotice? notice;
  const OwnerNoticeEditor({super.key, this.notice});

  @override
  State<OwnerNoticeEditor> createState() => _OwnerNoticeEditorState();
}

class _OwnerNoticeEditorState extends State<OwnerNoticeEditor> {
  late final _title = TextEditingController(text: widget.notice?.title ?? '');
  late final _body = TextEditingController(text: widget.notice?.body ?? '');
  late final _action = TextEditingController(text: widget.notice?.actionNeeded ?? '');
  late final _expect = TextEditingController(text: widget.notice?.whatToExpect ?? '');
  late final _linkLabel = TextEditingController(text: widget.notice?.linkLabel ?? '');
  late final _linkUrl = TextEditingController(text: widget.notice?.linkUrl ?? '');
  late bool _major = widget.notice?.major ?? false;
  late DateTime _from = widget.notice?.activeFrom ?? DateTime.now();
  late DateTime? _to = widget.notice?.activeTo ?? DateTime.now().add(const Duration(days: 14));
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    for (final c in [_title, _body, _action, _expect, _linkLabel, _linkUrl]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_title, _body, _action, _expect, _linkLabel, _linkUrl]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _t(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  TridetaNotice get _preview => TridetaNotice(
        id: widget.notice?.id ?? 'preview',
        title: _t(_title) ?? 'Notice title',
        body: _t(_body) ?? 'What you want every Trideta user to know.',
        major: _major,
        actionNeeded: _t(_action),
        whatToExpect: _t(_expect),
        linkLabel: _t(_linkLabel),
        linkUrl: _t(_linkUrl),
        activeFrom: _from,
        activeTo: _to,
        createdAt: DateTime.now(),
      );

  Future<DateTime?> _pick(DateTime start) async {
    final day = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 730)),
    );
    if (day == null || !mounted) return null;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(start));
    return DateTime(day.year, day.month, day.day, time?.hour ?? start.hour, time?.minute ?? start.minute);
  }

  Future<void> _save() async {
    final title = _t(_title), body = _t(_body), url = _t(_linkUrl), label = _t(_linkLabel);
    if (title == null || body == null) return showTSnack(context, 'Title and message are required.', error: true);
    if (url != null) {
      final u = Uri.tryParse(url);
      if (u == null || u.scheme != 'https' || u.host.isEmpty || url.contains(' ')) {
        return showTSnack(context, 'The link must start with https://', error: true);
      }
    }
    if (_to != null && !_to!.isAfter(_from)) return showTSnack(context, 'The end must be after the start.', error: true);

    setState(() => _busy = true);
    try {
      await TridetaNotices.save({
        'title': title,
        'body': body,
        'severity': _major ? 'major' : 'minor',
        'action_needed': _t(_action),
        'what_to_expect': _t(_expect),
        'link_label': url == null ? null : (label ?? 'Learn more'),
        'link_url': url,
        'active_from': _from.toUtc().toIso8601String(),
        'active_to': _to?.toUtc().toIso8601String(),
      }, id: widget.notice?.id);
      if (mounted) Navigator.pop(context, true);
    } on PostgrestException catch (e) {
      if (mounted) showTSnack(context, 'Could not save: ${e.message}', error: true);
    } catch (_) {
      if (mounted) showTSnack(context, 'Could not save. Please try again.', error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration dec(String label, {String? hint}) => InputDecoration(labelText: label, hintText: hint, alignLabelWithHint: true);
    return TPage(
      title: widget.notice == null ? 'New notice' : 'Edit notice',
      bottom: TButton(widget.notice == null ? 'Publish notice' : 'Save changes', icon: Icons.campaign_rounded, loading: _busy, onPressed: _busy ? null : _save),
      children: [
        TMaxWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const TLabel('Preview'),
              TridetaNoticeCard(notice: _preview, onDismiss: () {}, onOpen: () => showTridetaNotice(context, _preview)),
              const TLabel('Notice'),
              TSegmented(
                labels: const ['Minor update', 'Major update'],
                index: _major ? 1 : 0,
                onChanged: (i) => setState(() => _major = i == 1),
              ),
              const SizedBox(height: 12),
              TextField(controller: _title, maxLength: 120, textCapitalization: TextCapitalization.sentences, decoration: dec('Title')),
              const SizedBox(height: 6),
              TextField(controller: _body, maxLength: 2000, maxLines: 5, textCapitalization: TextCapitalization.sentences, decoration: dec('Message')),
              const SizedBox(height: 6),
              TextField(
                controller: _action,
                maxLength: 600,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: dec('What users should do (optional)', hint: 'e.g. Update the app from the Play link'),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _expect,
                maxLength: 600,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: dec('What to expect (optional)', hint: 'e.g. Results load faster from Monday'),
              ),
              const TLabel('Button (optional)'),
              TFieldPair(
                first: TextField(controller: _linkLabel, maxLength: 40, textCapitalization: TextCapitalization.sentences, decoration: dec('Button text')),
                second: TextField(controller: _linkUrl, keyboardType: TextInputType.url, autocorrect: false, decoration: dec('Link', hint: 'https://')),
              ),
              const TLabel('When it shows'),
              TGroup(
                children: [
                  TRow(
                    icon: Icons.play_circle_outline_rounded,
                    title: 'Starts',
                    subtitle: _when.format(_from),
                    chevron: true,
                    onTap: () async {
                      final v = await _pick(_from);
                      if (v != null) setState(() => _from = v);
                    },
                  ),
                  TRow(
                    icon: Icons.stop_circle_outlined,
                    title: 'Ends',
                    subtitle: _to == null ? 'No end date' : _when.format(_to!),
                    chevron: true,
                    trailing: _to == null ? null : TPill('No end', small: true, onTap: () => setState(() => _to = null)),
                    onTap: () async {
                      final v = await _pick(_to ?? _from.add(const Duration(days: 14)));
                      if (v != null) setState(() => _to = v);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ],
    );
  }
}
