import 'package:intl/intl.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:trideta_v2/services/staff_attendance_service.dart';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/utils/db_messages.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';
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
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC);
    final text = isDark ? Colors.white : const Color(0xFF1A1A2E);
    final primary = Theme.of(context).primaryColor;

    if (_loading) {
      return Scaffold(
        backgroundColor: bg,
        body: Center(child: TridetaLoader(color: primary)),
      );
    }
    final s = _status;
    if (_loadError != null || s == null || !s.active) {
      return Scaffold(
        backgroundColor: bg,
        appBar: _bar('Staff Attendance', bg, text, null),
        body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.all(28),
            children: [
              const SizedBox(height: 40),
              Icon(
                s != null && !s.premium
                    ? Icons.workspace_premium_rounded
                    : Icons.hourglass_top_rounded,
                size: 72,
                color: Colors.amber.shade700,
              ),
              const SizedBox(height: 16),
              Text(
                _loadError ??
                    (s != null && !s.premium
                        ? 'Staff attendance is available on the Premium and Enterprise plans. Contact Trideta to upgrade.'
                        : 'Staff attendance has not been activated for your school yet. Contact Trideta IT Support to switch it on.'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: text, height: 1.5),
              ),
            ],
          ),
        ),
      );
    }

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        backgroundColor: bg,
        appBar: _bar(
          'Staff Attendance',
          bg,
          text,
          TabBar(
            isScrollable: true,
            labelColor: primary,
            unselectedLabelColor: Colors.grey,
            indicatorColor: primary,
            tabs: [
              const Tab(text: 'Register'),
              const Tab(text: 'Gate scan'),
              Tab(
                text: _pendingPhones.isEmpty
                    ? 'Phones'
                    : 'Phones (${_pendingPhones.length})',
              ),
              const Tab(text: 'Setup'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _registerTab(isDark, text, primary),
            _gateTab(text, primary),
            _phonesTab(text),
            _setupTab(text, primary),
          ],
        ),
      ),
    );
  }

  PreferredSizeWidget _bar(
    String title,
    Color bg,
    Color text,
    PreferredSizeWidget? bottom,
  ) => AppBar(
    title: Text(
      title,
      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
    ),
    backgroundColor: bg,
    foregroundColor: text,
    elevation: 0,
    centerTitle: true,
    bottom: bottom,
  );

  // --- Register --------------------------------------------------------------
  Widget _registerTab(bool isDark, Color text, Color primary) {
    final weekday = DateFormat('EEEE').format(_day);
    final closed = _offDays.contains(weekday);
    final isToday = _dayKey(_day) == _dayKey(DateTime.now());
    int present = 0, late = 0, flagged = 0;
    for (final st in _staff) {
      final r = _records[st['id'].toString()];
      final inAt = _ts(r?['check_in_at']);
      if (inAt != null) present++;
      if (_isLate(inAt)) late++;
      if (r != null &&
          (r['flags'] as List?)?.isNotEmpty == true &&
          r['review_status'] == null) {
        flagged++;
      }
    }
    final absent = closed ? 0 : _staff.length - present;

    return RefreshIndicator(
      onRefresh: () async {
        await _loadDay();
        if (mounted) setState(() {});
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () => _changeDay(-1),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Text(
                  isToday
                      ? 'Today · ${DateFormat('EEE d MMM').format(_day)}'
                      : DateFormat('EEEE d MMMM yyyy').format(_day),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(
                onPressed: isToday ? null : () => _changeDay(1),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          if (closed)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'Not a school day.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey),
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _chip('Present', present, Colors.green),
              _chip('Late', late, Colors.orange),
              _chip('Absent', absent, Colors.redAccent),
              _chip('To review', flagged, Colors.purple),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Late means after ${_start.format(context)}.',
            style: const TextStyle(fontSize: 11, color: Colors.grey),
          ),
          const SizedBox(height: 10),
          if (_staff.isEmpty)
            const Padding(
              padding: EdgeInsets.all(30),
              child: Text(
                'No staff accounts yet.',
                textAlign: TextAlign.center,
              ),
            ),
          for (final st in _staff) _registerRow(st, isDark, text, closed),
        ],
      ),
    );
  }

  Widget _chip(String label, int n, Color c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      '$label  $n',
      style: TextStyle(color: c, fontWeight: FontWeight.bold, fontSize: 12),
    ),
  );

  Widget _registerRow(
    Map<String, dynamic> st,
    bool isDark,
    Color text,
    bool closed,
  ) {
    final id = st['id'].toString();
    final r = _records[id];
    final inAt = _ts(r?['check_in_at']);
    final outAt = _ts(r?['check_out_at']);
    final flags = List<String>.from((r?['flags'] as List?) ?? const []);
    final review = r?['review_status']?.toString();
    final corrected = r?['corrected_at'] != null;
    final photo = st['passport_url']?.toString();

    String sub;
    Color subColor = Colors.grey;
    if (inAt == null) {
      sub = closed ? '—' : 'Absent';
      if (!closed) subColor = Colors.redAccent;
    } else {
      sub = 'In ${_time.format(inAt)}';
      if (outAt != null) sub += ' · Out ${_time.format(outAt)}';
      if (_isLate(inAt)) {
        sub += ' · Late';
        subColor = Colors.orange;
      } else {
        subColor = Colors.green;
      }
    }

    return Card(
      elevation: 0,
      color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundImage: photo != null && PhotoStore.isUsable(photo)
              ? PhotoStore.image(photo)
              : null,
          child: photo != null && PhotoStore.isUsable(photo)
              ? null
              : const Icon(Icons.person),
        ),
        title: Text(
          st['full_name']?.toString() ?? '',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              sub,
              style: TextStyle(color: subColor, fontWeight: FontWeight.w600),
            ),
            if (flags.contains('self_check') || corrected)
              Text(
                [
                  if (flags.contains('self_check'))
                    'Self check-in${review == null ? ' · to review' : ' · $review'}',
                  if (corrected) 'Corrected: ${r?['correction_reason'] ?? ''}',
                ].join('  ·  '),
                style: const TextStyle(fontSize: 11, color: Colors.purple),
              ),
          ],
        ),
        trailing: _isAdmin ? const Icon(Icons.more_vert_rounded) : null,
        onTap: _isAdmin ? () => _rowActions(st, r) : null,
      ),
    );
  }

  Future<void> _rowActions(
    Map<String, dynamic> st,
    Map<String, dynamic>? r,
  ) async {
    final flags = List<String>.from((r?['flags'] as List?) ?? const []);
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                st['full_name']?.toString() ?? '',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(DateFormat('EEEE d MMMM').format(_day)),
            ),
            ListTile(
              leading: const Icon(Icons.edit_calendar_rounded),
              title: const Text('Correct times'),
              subtitle: const Text('A reason is required and kept'),
              onTap: () => Navigator.pop(ctx, 'correct'),
            ),
            if (r != null && flags.isNotEmpty && r['review_status'] == null) ...[
              ListTile(
                leading: const Icon(
                  Icons.check_circle_rounded,
                  color: Colors.green,
                ),
                title: const Text('Accept self check-in'),
                onTap: () => Navigator.pop(ctx, 'accept'),
              ),
              ListTile(
                leading: const Icon(Icons.cancel_rounded, color: Colors.red),
                title: const Text('Reject self check-in'),
                onTap: () => Navigator.pop(ctx, 'reject'),
              ),
            ],
          ],
        ),
      ),
    );
    if (action == null) return;
    if (action == 'correct') {
      await _correct(st, r);
    } else {
      await _call(
        () => _db.rpc(
          'review_staff_attendance',
          params: {'p_id': r!['id'], 'p_accept': action == 'accept'},
        ),
        action == 'accept' ? 'Accepted.' : 'Rejected.',
      );
    }
  }

  Future<void> _correct(
    Map<String, dynamic> st,
    Map<String, dynamic>? r,
  ) async {
    TimeOfDay? inT = _ts(r?['check_in_at']) == null
        ? null
        : TimeOfDay.fromDateTime(_ts(r?['check_in_at'])!);
    TimeOfDay? outT = _ts(r?['check_out_at']) == null
        ? null
        : TimeOfDay.fromDateTime(_ts(r?['check_out_at'])!);
    final reason = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Correct ${st['full_name'] ?? ''}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Check-in'),
                trailing: Text(inT?.format(ctx) ?? 'None'),
                onTap: () async {
                  final t = await showTimePicker(
                    context: ctx,
                    initialTime: inT ?? _start,
                  );
                  if (t != null) setD(() => inT = t);
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Check-out'),
                trailing: Text(outT?.format(ctx) ?? 'None'),
                onTap: () async {
                  final t = await showTimePicker(
                    context: ctx,
                    initialTime: outT ?? const TimeOfDay(hour: 14, minute: 0),
                  );
                  if (t != null) setD(() => outT = t);
                },
              ),
              TextField(
                controller: reason,
                decoration: const InputDecoration(
                  labelText: 'Reason (required)',
                  border: OutlineInputBorder(),
                ),
                maxLines: 2,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    String? iso(TimeOfDay? t) => t == null
        ? null
        : DateTime(
            _day.year,
            _day.month,
            _day.day,
            t.hour,
            t.minute,
          ).toUtc().toIso8601String();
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(okMsg), backgroundColor: Colors.green),
      );
    } catch (e) {
      if (!mounted) return;
      showAuthErrorDialog(
        e is PostgrestException
            ? friendlyDbMessage(e)
            : 'No connection. Please try again.',
      );
    }
  }

  // --- Gate scan --------------------------------------------------------------
  Widget _gateTab(Color text, Color primary) {
    if (!_modes.contains('gate')) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Text(
            'Gate scanning is switched off. Turn it on in Setup.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text(
          'Scan a staff ID card as the staff member arrives or leaves.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(
              value: true,
              label: Text('Arriving'),
              icon: Icon(Icons.login_rounded),
            ),
            ButtonSegment(
              value: false,
              label: Text('Leaving'),
              icon: Icon(Icons.logout_rounded),
            ),
          ],
          selected: {_gateCheckIn},
          onSelectionChanged: (v) => setState(() => _gateCheckIn = v.first),
        ),
        const SizedBox(height: 24),
        SizedBox(
          height: 56,
          child: FilledButton.icon(
            onPressed: _scanGate,
            icon: const Icon(Icons.qr_code_scanner_rounded),
            label: Text(
              _gateCheckIn ? 'Scan card: check in' : 'Scan card: check out',
            ),
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'You can\'t scan your own card. The admin, principal or bursar can scan.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: Colors.grey),
        ),
      ],
    );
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
      final res = await StaffAttendanceService.gateScan(
        code,
        checkIn: _gateCheckIn,
      ).timeout(const Duration(seconds: 15));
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
      final again = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(
            Icons.check_circle_rounded,
            color: Colors.green,
            size: 48,
          ),
          title: Text(msg, textAlign: TextAlign.center),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Done'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Scan next'),
            ),
          ],
        ),
      );
      if (again == true) _scanGate();
    } catch (e) {
      if (!mounted) return;
      showAuthErrorDialog(
        e is PostgrestException
            ? friendlyDbMessage(e)
            : 'No connection. Please try again.',
      );
    }
  }

  // --- Phones ------------------------------------------------------------------
  Widget _phonesTab(Color text) {
    return RefreshIndicator(
      onRefresh: () async {
        await _loadPhones();
        if (mounted) setState(() {});
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Each staff member checks in with one phone. When someone uses a new phone, it waits here for your approval. Approving it replaces their old phone.',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 12),
          if (_pendingPhones.isEmpty)
            const Padding(
              padding: EdgeInsets.all(30),
              child: Text(
                'No phones waiting for approval.',
                textAlign: TextAlign.center,
              ),
            ),
          for (final p in _pendingPhones)
            Card(
              elevation: 0,
              child: ListTile(
                leading: const Icon(Icons.smartphone_rounded),
                title: Text(_staffName(p['staff_id'].toString())),
                subtitle: Text(
                  'New phone · ${DateFormat('d MMM, h:mm a').format(_ts(p['created_at']) ?? DateTime.now())}',
                ),
                trailing: !_isAdmin
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Reject',
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Colors.red,
                            ),
                            onPressed: () => _decidePhone(p, false),
                          ),
                          IconButton(
                            tooltip: 'Approve',
                            icon: const Icon(
                              Icons.check_rounded,
                              color: Colors.green,
                            ),
                            onPressed: () => _decidePhone(p, true),
                          ),
                        ],
                      ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _decidePhone(Map<String, dynamic> p, bool approve) => _call(
    () => _db.rpc(
      'decide_staff_device',
      params: {
        'p_staff_id': p['staff_id'],
        'p_device_id': p['device_id'],
        'p_approve': approve,
      },
    ),
    approve ? 'Phone approved.' : 'Phone rejected.',
  );

  // --- Setup --------------------------------------------------------------------
  Widget _setupTab(Color text, Color primary) {
    final canEdit = _isAdmin;
    Widget modeTile(String mode, String title, String sub) => CheckboxListTile(
      value: _modes.contains(mode),
      onChanged: !canEdit
          ? null
          : (v) => setState(() {
              if (v == true) {
                _modes.add(mode);
              } else if (_modes.length > 1) {
                _modes.remove(mode);
              }
            }),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
      subtitle: Text(sub, style: const TextStyle(fontSize: 12)),
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'HOW STAFF CHECK IN',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
        ),
        modeTile(
          'gate',
          'Gate scan',
          'The admin, principal or bursar scans the staff ID card.',
        ),
        modeTile(
          'screen',
          'Check-in screen',
          'A spare device shows a code that changes every 20 seconds; staff scan it with their phone.',
        ),
        modeTile(
          'self',
          'Self check-in',
          'Staff tap Check in without scanning. Every such record is marked for your review.',
        ),
        ListTile(
          title: const Text(
            'School starts at',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          subtitle: const Text('Check-ins after this time count as late'),
          trailing: Text(_start.format(context)),
          onTap: !canEdit
              ? null
              : () async {
                  final t = await showTimePicker(
                    context: context,
                    initialTime: _start,
                  );
                  if (t != null) setState(() => _start = t);
                },
        ),
        if (canEdit)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: FilledButton(
              onPressed: _saveSettings,
              child: const Text('Save settings'),
            ),
          ),
        const Divider(height: 32),
        const Text(
          'CHECK-IN SCREEN',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
        ),
        const SizedBox(height: 6),
        const Text(
          'On the spare device, open Trideta and tap "Staff check-in screen" on the sign-in page (no login needed), then scan the pairing code. Pairing again disconnects the previous screen.',
          style: TextStyle(fontSize: 12, color: Colors.grey),
        ),
        const SizedBox(height: 8),
        if (canEdit)
          Wrap(
            spacing: 10,
            children: [
              OutlinedButton.icon(
                onPressed: _pairScreen,
                icon: const Icon(Icons.qr_code_2_rounded),
                label: const Text('Pair a check-in screen'),
              ),
              TextButton(
                onPressed: () => _call(
                  () => _db.rpc('revoke_checkin_screens'),
                  'Check-in screen disconnected.',
                ),
                child: const Text('Disconnect screen'),
              ),
            ],
          ),
        const Divider(height: 32),
        const Text(
          'STAFF ID CARDS',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
        ),
        const SizedBox(height: 6),
        const Text(
          'Needed for gate scanning. Each card carries a private staff code.',
          style: TextStyle(fontSize: 12, color: Colors.grey),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const StaffIdCardsScreen()),
          ),
          icon: const Icon(Icons.badge_rounded),
          label: const Text('Print staff ID cards'),
        ),
      ],
    );
  }

  Future<void> _saveSettings() async {
    final hh = _start.hour.toString().padLeft(2, '0');
    final mm = _start.minute.toString().padLeft(2, '0');
    await _call(
      () => _db
          .from('schools')
          .update({
            'staff_attendance_settings': {
              'modes': _modes.toList(),
              'start_time': '$hh:$mm',
            },
          })
          .eq('id', _schoolId!),
      'Settings saved.',
    );
    await _loadSchool();
    if (mounted) setState(() {});
  }

  Future<void> _pairScreen() async {
    try {
      final key = await _db
          .rpc('create_checkin_screen_key')
          .timeout(const Duration(seconds: 15));
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Scan with the check-in screen'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 220,
                height: 220,
                child: QrImageView(
                  data: key.toString(),
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Keep this code private: anyone who scans it can show your school\'s check-in code.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      showAuthErrorDialog(
        e is PostgrestException
            ? friendlyDbMessage(e)
            : 'No connection. Please try again.',
      );
    }
  }
}
