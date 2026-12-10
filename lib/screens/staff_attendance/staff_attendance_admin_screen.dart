import 'package:intl/intl.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:trideta_v2/services/staff_attendance_service.dart';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/utils/db_messages.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'qr_scan_page.dart';
import 'staff_id_cards_screen.dart';

/// Staff Attendance for the school admin (and principal, read-only parts):
/// the daily register, gate scanning, phone approvals and setup.
/// Premium, and only after Trideta has activated it for the school.
class StaffAttendanceAdminScreen extends StatefulWidget {
  const StaffAttendanceAdminScreen({super.key});

  @override
  State<StaffAttendanceAdminScreen> createState() =>
      _StaffAttendanceAdminScreenState();
}

class _StaffAttendanceAdminScreenState extends State<StaffAttendanceAdminScreen>
    with AuthErrorHandler {
  final _db = Supabase.instance.client;
  final _time = DateFormat('h:mm a');

  bool _loading = true;
  String? _loadError;
  StaffAttendanceStatus? _status;
  String? _schoolId;
  String _myRole = '';
  List<String> _offDays = [];

  List<Map<String, dynamic>> _staff = [];
  Map<String, Map<String, dynamic>> _records = {}; // staff_id -> row
  List<Map<String, dynamic>> _pendingPhones = [];
  DateTime _day = DateTime.now();

  // Setup
  Set<String> _modes = {'gate', 'screen'};
  TimeOfDay _start = const TimeOfDay(hour: 8, minute: 0);

  // Gate scan
  bool _gateCheckIn = true;

  bool get _isAdmin => _myRole == 'admin';

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _dayKey(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final user = _db.auth.currentUser!;
      final profile = await _db
          .from('profiles')
          .select('school_id, role')
          .eq('id', user.id)
          .single();
      _schoolId = profile['school_id'] as String?;
      _myRole = (profile['role'] ?? '').toString().toLowerCase();
      _status = await StaffAttendanceService.status();
      if (_status!.active) {
        await _loadSchool();
        await _loadDay();
        await _loadPhones();
      }
    } catch (e) {
      _loadError = 'Could not load staff attendance. Pull down to retry.';
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadSchool() async {
    final s = await _db
        .from('schools')
        .select('off_days, staff_attendance_settings')
        .eq('id', _schoolId!)
        .single();
    _offDays = s['off_days'] is List
        ? List<String>.from((s['off_days'] as List).map((e) => '$e'))
        : [];
    final st = s['staff_attendance_settings'];
    if (st is Map) {
      if (st['modes'] is List) {
        _modes = Set<String>.from((st['modes'] as List).map((e) => '$e'));
      }
      final parts = (st['start_time'] ?? '08:00').toString().split(':');
      if (parts.length == 2) {
        _start = TimeOfDay(
          hour: int.tryParse(parts[0]) ?? 8,
          minute: int.tryParse(parts[1]) ?? 0,
        );
      }
    }
    final staff = await _db
        .from('profiles')
        .select('id, full_name, role, designation, passport_url')
        .eq('school_id', _schoolId!)
        .inFilter('role', ['teacher', 'bursar', 'finance', 'principal'])
        .order('full_name');
    _staff = List<Map<String, dynamic>>.from(staff);
  }

  Future<void> _loadDay() async {
    final rows = await _db
        .from('staff_attendance')
        .select()
        .eq('school_id', _schoolId!)
        .eq('day', _dayKey(_day));
    _records = {
      for (final r in List<Map<String, dynamic>>.from(rows))
        r['staff_id'].toString(): r,
    };
  }

  Future<void> _loadPhones() async {
    final rows = await _db
        .from('staff_devices')
        .select('staff_id, device_id, created_at')
        .eq('school_id', _schoolId!)
        .eq('status', 'pending')
        .order('created_at');
    _pendingPhones = List<Map<String, dynamic>>.from(rows);
  }

  Future<void> _changeDay(int delta) async {
    setState(() => _day = _day.add(Duration(days: delta)));
    try {
      await _loadDay();
    } catch (_) {}
    if (mounted) setState(() {});
  }

  DateTime? _ts(dynamic v) =>
      v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

  bool _isLate(DateTime? checkIn) {
    if (checkIn == null) return false;
    final mins = checkIn.hour * 60 + checkIn.minute;
    return mins > _start.hour * 60 + _start.minute;
  }

  String _staffName(String id) =>
      _staff.firstWhere(
        (s) => s['id'].toString() == id,
        orElse: () => const {'full_name': 'Staff member'},
      )['full_name']?.toString() ??
      'Staff member';

  // ---------------------------------------------------------------------------
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    if (_loading) return const TLoading(title: 'Staff attendance');

    final s = _status;
    if (_loadError != null || s == null || !s.active) {
      final premium = s != null && !s.premium;
      return TPage(
        title: 'Staff attendance',
        onRefresh: _load,
        children: [
          TMaxWidth(
            child: THero(
              color: premium ? TD.purple(d) : TD.yellow(d),
              label: premium ? 'Premium feature' : 'Not switched on',
              value: premium ? 'Upgrade to use' : 'Coming soon',
              caption: _loadError ??
                  (premium
                      ? 'Staff attendance comes with the Premium and Enterprise plans. Contact Trideta to upgrade.'
                      : 'Staff attendance has not been activated for your school yet. Contact Trideta IT Support to switch it on.'),
              trailing: TChip(icon: premium ? Icons.workspace_premium_rounded : Icons.hourglass_top_rounded, size: 48),
            ),
          ),
        ],
      );
    }

    final tabs = ['Register', 'Gate', _pendingPhones.isEmpty ? 'Phones' : 'Phones ${_pendingPhones.length}', 'Setup'];
    return TPage(
      title: 'Staff attendance',
      onRefresh: () async {
        await _loadDay();
        await _loadPhones();
        if (mounted) setState(() {});
      },
      children: [
        TMaxWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TSegmented(labels: tabs, index: _tab, onChanged: (i) => setState(() => _tab = i)),
              const SizedBox(height: 14),
              ...switch (_tab) {
                0 => _registerTab(d),
                1 => _gateTab(d),
                2 => _phonesTab(d),
                _ => _setupTab(d),
              },
            ],
          ),
        ),
      ],
    );
  }

  // --- Register --------------------------------------------------------------
  List<Widget> _registerTab(bool d) {
    final weekday = DateFormat('EEEE').format(_day);
    final closed = _offDays.contains(weekday);
    final isToday = _dayKey(_day) == _dayKey(DateTime.now());
    int present = 0, late = 0, flagged = 0;
    for (final st in _staff) {
      final r = _records[st['id'].toString()];
      final inAt = _ts(r?['check_in_at']);
      if (inAt != null) present++;
      if (_isLate(inAt)) late++;
      if (r != null && (r['flags'] as List?)?.isNotEmpty == true && r['review_status'] == null) {
        flagged++;
      }
    }
    final absent = closed ? 0 : _staff.length - present;

    return [
      Row(
        children: [
          TRoundButton(icon: Icons.chevron_left_rounded, tooltip: 'Previous day', onTap: () => _changeDay(-1)),
          Expanded(
            child: Column(
              children: [
                Text(
                  isToday ? 'Today' : DateFormat('EEEE').format(_day),
                  style: TD.t(d).copyWith(fontSize: 16),
                ),
                Text(DateFormat('d MMMM yyyy').format(_day), style: TD.u(d, size: 12.5)),
              ],
            ),
          ),
          Opacity(
            opacity: isToday ? 0.35 : 1,
            child: TRoundButton(icon: Icons.chevron_right_rounded, tooltip: 'Next day', onTap: isToday ? null : () => _changeDay(1)),
          ),
        ],
      ),
      const SizedBox(height: 12),
      if (closed) ...[
        const TNotice('Not a school day.', tone: TTone.info, icon: Icons.event_busy_rounded),
        const SizedBox(height: 10),
      ],
      Row(
        children: [
          _stat(d, 'Present', present, TD.mint(d)),
          const SizedBox(width: 8),
          _stat(d, 'Late', late, TD.yellow(d)),
          const SizedBox(width: 8),
          _stat(d, 'Absent', absent, TD.red(d)),
          const SizedBox(width: 8),
          _stat(d, 'Review', flagged, TD.purple(d)),
        ],
      ),
      const SizedBox(height: 6),
      Text('Late means after ${_start.format(context)}.', style: TD.u(d, size: 12)),
      const TLabel('Staff'),
      if (_staff.isEmpty)
        const TEmpty(icon: Icons.groups_outlined, title: 'No staff accounts yet')
      else
        TGroup(children: [for (final st in _staff) _registerRow(st, d, closed)]),
    ];
  }

  Widget _stat(bool d, String label, int n, Color bg) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Column(
        children: [
          Text('$n', style: TD.h(d, size: 20)),
          const SizedBox(height: 2),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: TD.ink(d))),
        ],
      ),
    ),
  );

  Widget _registerRow(Map<String, dynamic> st, bool d, bool closed) {
    final id = st['id'].toString();
    final r = _records[id];
    final inAt = _ts(r?['check_in_at']);
    final outAt = _ts(r?['check_out_at']);
    final flags = List<String>.from((r?['flags'] as List?) ?? const []);
    final review = r?['review_status']?.toString();
    final corrected = r?['corrected_at'] != null;
    final photo = st['passport_url']?.toString();

    String sub;
    Widget? tag;
    if (inAt == null) {
      sub = closed ? 'No school' : 'Not checked in';
      if (!closed) tag = const TTag('Absent', tone: TTone.danger);
    } else {
      sub = 'In ${_time.format(inAt)}';
      if (outAt != null) sub += ' · Out ${_time.format(outAt)}';
      tag = _isLate(inAt) ? const TTag('Late', tone: TTone.warning) : const TTag('Present', tone: TTone.success);
    }
    final notes = [
      if (flags.contains('self_check')) 'Self check-in${review == null ? ' · to review' : ' · $review'}',
      if (corrected) 'Corrected: ${r?['correction_reason'] ?? ''}',
    ];
    if (notes.isNotEmpty) sub += '\n${notes.join(' · ')}';

    return TRow(
      leading: TAvatar(imageUrl: PhotoStore.isUsable(photo) ? photo : null, name: st['full_name']?.toString() ?? '?', size: 44),
      title: st['full_name']?.toString() ?? '',
      subtitle: sub,
      subtitleLines: 3,
      trailing: tag,
      chevron: false,
      onTap: _isAdmin ? () => _rowActions(st, r) : null,
    );
  }

  Future<void> _rowActions(Map<String, dynamic> st, Map<String, dynamic>? r) async {
    final flags = List<String>.from((r?['flags'] as List?) ?? const []);
    final action = await showTSheet<String>(
      context,
      builder: (ctx) {
        final d = TD.dark(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(st['full_name']?.toString() ?? '', style: TD.h(d, size: 20)),
            const SizedBox(height: 2),
            Text(DateFormat('EEEE d MMMM').format(_day), style: TD.u(d, size: 13.5)),
            const SizedBox(height: 14),
            TGroup(
              color: TD.bg(d),
              children: [
                TRow(
                  icon: Icons.edit_calendar_rounded,
                  title: 'Correct times',
                  subtitle: 'A reason is needed and kept',
                  onTap: () => Navigator.pop(ctx, 'correct'),
                ),
                if (r != null && flags.isNotEmpty && r['review_status'] == null) ...[
                  TRow(
                    leading: TChip(icon: Icons.check_rounded, background: TD.mint(d), color: TD.success(d)),
                    title: 'Accept self check-in',
                    onTap: () => Navigator.pop(ctx, 'accept'),
                  ),
                  TRow(
                    leading: TChip(icon: Icons.close_rounded, background: TD.red(d), color: TD.danger(d)),
                    title: 'Reject self check-in',
                    titleColor: TD.danger(d),
                    onTap: () => Navigator.pop(ctx, 'reject'),
                  ),
                ],
              ],
            ),
          ],
        );
      },
    );
    if (action == null) return;
    if (action == 'correct') {
      await _correct(st, r);
    } else {
      await _call(
        () => _db.rpc('review_staff_attendance', params: {'p_id': r!['id'], 'p_accept': action == 'accept'}),
        action == 'accept' ? 'Accepted.' : 'Rejected.',
      );
    }
  }

  Future<void> _correct(Map<String, dynamic> st, Map<String, dynamic>? r) async {
    TimeOfDay? inT = _ts(r?['check_in_at']) == null ? null : TimeOfDay.fromDateTime(_ts(r?['check_in_at'])!);
    TimeOfDay? outT = _ts(r?['check_out_at']) == null ? null : TimeOfDay.fromDateTime(_ts(r?['check_out_at'])!);
    final reason = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final d = TD.dark(ctx);
          return TDialog(
            icon: Icons.edit_calendar_rounded,
            title: 'Correct ${st['full_name'] ?? ''}',
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TGroup(
                  color: TD.bg(d),
                  children: [
                    TRow(
                      icon: Icons.login_rounded,
                      title: 'Check-in',
                      trailing: TPill(inT?.format(ctx) ?? 'None', small: true),
                      chevron: false,
                      onTap: () async {
                        final t = await showTimePicker(context: ctx, initialTime: inT ?? _start);
                        if (t != null) setD(() => inT = t);
                      },
                    ),
                    TRow(
                      icon: Icons.logout_rounded,
                      title: 'Check-out',
                      trailing: TPill(outT?.format(ctx) ?? 'None', small: true),
                      chevron: false,
                      onTap: () async {
                        final t = await showTimePicker(context: ctx, initialTime: outT ?? const TimeOfDay(hour: 14, minute: 0));
                        if (t != null) setD(() => outT = t);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reason,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(labelText: 'Reason (required)', fillColor: TD.bg(d)),
                  maxLines: 2,
                ),
              ],
            ),
            actions: [
              Expanded(child: TButton('Cancel', secondary: true, height: 52, onPressed: () => Navigator.pop(ctx, false))),
              const SizedBox(width: 10),
              Expanded(child: TButton('Save', height: 52, onPressed: () => Navigator.pop(ctx, true))),
            ],
          );
        },
      ),
    );
    if (ok != true) return;
    String? iso(TimeOfDay? t) =>
        t == null ? null : DateTime(_day.year, _day.month, _day.day, t.hour, t.minute).toUtc().toIso8601String();
    await _call(
      () => _db.rpc(
        'correct_staff_attendance',
        params: {
          'p_staff_id': st['id'],
          'p_day': _dayKey(_day),
          'p_check_in_at': iso(inT),
          'p_check_out_at': iso(outT),
          'p_reason': reason.text.trim(),
        },
      ),
      'Attendance corrected.',
    );
  }

  Future<void> _call(Future<dynamic> Function() f, String okMsg) async {
    try {
      await f().timeout(const Duration(seconds: 15));
      await _loadDay();
      await _loadPhones();
      if (!mounted) return;
      setState(() {});
      showTSnack(context, okMsg);
    } catch (e) {
      if (!mounted) return;
      showAuthErrorDialog(e is PostgrestException ? friendlyDbMessage(e) : 'No connection. Please try again.');
    }
  }

  // --- Gate scan --------------------------------------------------------------
  List<Widget> _gateTab(bool d) {
    if (!_modes.contains('gate')) {
      return [
        TEmpty(
          icon: Icons.qr_code_scanner_rounded,
          title: 'Gate scanning is off',
          message: 'Turn it on in Setup.',
          action: TButton('Open setup', secondary: true, expand: false, onPressed: () => setState(() => _tab = 3)),
        ),
      ];
    }
    return [
      THero(
        color: _gateCheckIn ? TD.mint(d) : TD.blue(d),
        label: 'Gate scan',
        value: _gateCheckIn ? 'Arriving' : 'Leaving',
        caption: 'Scan a staff ID card as the staff member arrives or leaves.',
        trailing: TChip(icon: _gateCheckIn ? Icons.login_rounded : Icons.logout_rounded, size: 48),
      ),
      TSegmented(
        labels: const ['Arriving', 'Leaving'],
        index: _gateCheckIn ? 0 : 1,
        onChanged: (i) => setState(() => _gateCheckIn = i == 0),
      ),
      const SizedBox(height: 16),
      TButton(
        _gateCheckIn ? 'Scan card to check in' : 'Scan card to check out',
        icon: Icons.qr_code_scanner_rounded,
        onPressed: _scanGate,
      ),
      const SizedBox(height: 12),
      Text(
        "You can't scan your own card. The admin, principal or bursar can scan.",
        textAlign: TextAlign.center,
        style: TD.u(d, size: 12.5),
      ),
    ];
  }

  Future<void> _scanGate() async {
    final code = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => QrScanPage(
          title: _gateCheckIn ? 'Staff arriving' : 'Staff leaving',
          hint: 'Scan the QR on the back of the staff ID card.',
          accept: StaffAttendanceService.looksLikeStaffCard,
          wrongCodeMessage: 'That is not a staff ID card.',
        ),
      ),
    );
    if (code == null || !mounted) return;
    try {
      final res = await StaffAttendanceService.gateScan(code, checkIn: _gateCheckIn).timeout(const Duration(seconds: 15));
      final name = res['staff_name']?.toString() ?? 'Staff member';
      final msg = switch (res['status']) {
        'checked_in' => '$name checked in.',
        'already_in' => '$name had already checked in today.',
        'checked_out' => '$name checked out.',
        'already_out' => '$name had already checked out today.',
        _ => 'Done.',
      };
      await _loadDay();
      if (!mounted) return;
      setState(() {});
      final again = await showTConfirm(
        context,
        icon: Icons.check_circle_rounded,
        title: msg,
        confirmLabel: 'Scan next',
        cancelLabel: 'Done',
      );
      if (again) _scanGate();
    } catch (e) {
      if (!mounted) return;
      showAuthErrorDialog(e is PostgrestException ? friendlyDbMessage(e) : 'No connection. Please try again.');
    }
  }

  // --- Phones ------------------------------------------------------------------
  List<Widget> _phonesTab(bool d) {
    return [
      const TNotice(
        'Each staff member checks in with one phone. A new phone waits here for your approval. Approving it replaces their old phone.',
        tone: TTone.info,
        icon: Icons.smartphone_rounded,
      ),
      const TLabel('Waiting'),
      if (_pendingPhones.isEmpty)
        const TEmpty(icon: Icons.phonelink_lock_outlined, title: 'No phones waiting')
      else
        TGroup(
          children: [
            for (final p in _pendingPhones)
              TRow(
                icon: Icons.smartphone_rounded,
                title: _staffName(p['staff_id'].toString()),
                subtitle: 'New phone · ${DateFormat('d MMM, h:mm a').format(_ts(p['created_at']) ?? DateTime.now())}',
                chevron: false,
                trailing: !_isAdmin
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TRoundButton(
                            icon: Icons.close_rounded,
                            size: 38,
                            tooltip: 'Reject',
                            background: TD.red(d),
                            color: TD.danger(d),
                            onTap: () => _decidePhone(p, false),
                          ),
                          const SizedBox(width: 6),
                          TRoundButton(
                            icon: Icons.check_rounded,
                            size: 38,
                            tooltip: 'Approve',
                            background: TD.mint(d),
                            color: TD.success(d),
                            onTap: () => _decidePhone(p, true),
                          ),
                        ],
                      ),
              ),
          ],
        ),
    ];
  }

  Future<void> _decidePhone(Map<String, dynamic> p, bool approve) => _call(
    () => _db.rpc(
      'decide_staff_device',
      params: {'p_staff_id': p['staff_id'], 'p_device_id': p['device_id'], 'p_approve': approve},
    ),
    approve ? 'Phone approved.' : 'Phone rejected.',
  );

  // --- Setup --------------------------------------------------------------------
  List<Widget> _setupTab(bool d) {
    final canEdit = _isAdmin;
    Widget modeRow(String mode, IconData icon, String title, String sub) => TRow(
      icon: icon,
      title: title,
      subtitle: sub,
      subtitleLines: 3,
      chevron: false,
      trailing: Switch(
        value: _modes.contains(mode),
        onChanged: !canEdit
            ? null
            : (v) => setState(() {
                if (v) {
                  _modes.add(mode);
                } else if (_modes.length > 1) {
                  _modes.remove(mode);
                }
              }),
      ),
    );

    return [
      const TLabel('How staff check in'),
      TGroup(
        children: [
          modeRow('gate', Icons.qr_code_scanner_rounded, 'Gate scan', 'The admin, principal or bursar scans the staff ID card.'),
          modeRow('screen', Icons.tv_rounded, 'Check-in screen', 'A spare device shows a code that changes every 20 seconds; staff scan it with their phone.'),
          modeRow('self', Icons.touch_app_rounded, 'Self check-in', 'Staff tap Check in without scanning. Each one is marked for your review.'),
          TRow(
            icon: Icons.schedule_rounded,
            title: 'School starts at',
            subtitle: 'Check-ins after this count as late',
            trailing: TPill(_start.format(context), small: true),
            chevron: false,
            onTap: !canEdit
                ? null
                : () async {
                    final t = await showTimePicker(context: context, initialTime: _start);
                    if (t != null) setState(() => _start = t);
                  },
          ),
        ],
      ),
      if (canEdit) ...[
        const SizedBox(height: 12),
        TButton('Save settings', icon: Icons.check_rounded, onPressed: _saveSettings),
      ],
      const TLabel('Check-in screen'),
      Text(
        'On the spare device, open Trideta and tap "Staff check-in screen" on the sign-in page (no login needed), then scan the pairing code. Pairing again disconnects the previous screen.',
        style: TD.u(d, size: 13),
      ),
      const SizedBox(height: 10),
      if (canEdit)
        TGroup(
          children: [
            TRow(icon: Icons.qr_code_2_rounded, title: 'Pair a check-in screen', onTap: _pairScreen),
            TRow(
              leading: TChip(icon: Icons.link_off_rounded, background: TD.red(d), color: TD.danger(d)),
              title: 'Disconnect screen',
              titleColor: TD.danger(d),
              onTap: () => _call(() => _db.rpc('revoke_checkin_screens'), 'Check-in screen disconnected.'),
            ),
          ],
        ),
      const TLabel('Staff ID cards'),
      TCard(
        color: TD.purple(d),
        icon: Icons.badge_rounded,
        title: 'Print staff ID cards',
        subtitle: 'Needed for gate scanning. Each card carries a private staff code.',
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StaffIdCardsScreen())),
      ),
    ];
  }

  Future<void> _saveSettings() async {
    final hh = _start.hour.toString().padLeft(2, '0');
    final mm = _start.minute.toString().padLeft(2, '0');
    await _call(
      () => _db
          .from('schools')
          .update({
            'staff_attendance_settings': {'modes': _modes.toList(), 'start_time': '$hh:$mm'},
          })
          .eq('id', _schoolId!),
      'Settings saved.',
    );
    await _loadSchool();
    if (mounted) setState(() {});
  }

  Future<void> _pairScreen() async {
    try {
      final key = await _db.rpc('create_checkin_screen_key').timeout(const Duration(seconds: 15));
      if (!mounted) return;
      await showTConfirm(
        context,
        icon: Icons.qr_code_2_rounded,
        cancelLabel: null,
        title: 'Scan with the check-in screen',
        message: "Keep this code private: anyone who scans it can show your school's check-in code.",
        confirmLabel: 'Done',
        content: Center(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
            child: SizedBox(width: 220, height: 220, child: QrImageView(data: key.toString(), backgroundColor: Colors.white)),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      showAuthErrorDialog(e is PostgrestException ? friendlyDbMessage(e) : 'No connection. Please try again.');
    }
  }
}
