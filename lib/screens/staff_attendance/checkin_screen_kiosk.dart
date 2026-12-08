import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:trideta_v2/services/staff_attendance_service.dart';
import 'qr_scan_page.dart';

/// The check-in screen: runs on a spare phone, tablet or laptop in the staff
/// room, with nobody logged in. It is paired once by scanning the pairing QR
/// from the admin's Staff Attendance page, then shows a QR that changes every
/// 20 seconds. Staff scan it with their own phones.
class CheckinScreenKiosk extends StatefulWidget {
  const CheckinScreenKiosk({super.key});

  @override
  State<CheckinScreenKiosk> createState() => _CheckinScreenKioskState();
}

class _CheckinScreenKioskState extends State<CheckinScreenKiosk> {
  String? _key;
  bool _loading = true;
  Map<String, dynamic>? _state; // last answer from the database
  String? _error;
  Timer? _poll;
  Timer? _tick;
  int _secondsLeft = 0;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    _key = await StaffAttendanceService.savedScreenKey();
    if (mounted) setState(() => _loading = false);
    if (_key != null) _beginPolling();
  }

  void _beginPolling() {
    _poll?.cancel();
    _tick?.cancel();
    _refresh();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _refresh());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _now = DateTime.now();
        if (_secondsLeft > 0) _secondsLeft--;
      });
      if (_secondsLeft == 0) _refresh();
    });
  }

  bool _refreshing = false;
  Future<void> _refresh() async {
    if (_key == null || _refreshing) return;
    _refreshing = true;
    try {
      final res = await StaffAttendanceService.screenCode(
        _key!,
      ).timeout(const Duration(seconds: 8));
      if (!mounted) return;
      setState(() {
        _state = res;
        _error = null;
        _secondsLeft = int.tryParse('${res['seconds_left'] ?? 0}') ?? 0;
      });
      if (res['status'] == 'revoked') {
        _poll?.cancel();
        _tick?.cancel();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'No connection. Retrying…');
      }
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _pair() async {
    final scanned = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => QrScanPage(
          title: 'Pair this screen',
          hint:
              "Scan the pairing code from the admin's Staff Attendance page (Setup tab).",
          accept: StaffAttendanceService.looksLikeScreenKey,
          wrongCodeMessage: 'That is not a check-in screen pairing code.',
        ),
      ),
    );
    if (scanned == null) return;
    await StaffAttendanceService.saveScreenKey(scanned.trim());
    setState(() {
      _key = scanned.trim();
      _state = null;
    });
    _beginPolling();
  }

  Future<void> _unpair() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unpair this screen?'),
        content: const Text(
          'This device will stop showing the check-in code. It can be paired again from the admin\'s Staff Attendance page.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Unpair'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    _poll?.cancel();
    _tick?.cancel();
    await StaffAttendanceService.forgetScreenKey();
    if (mounted) {
      setState(() {
        _key = null;
        _state = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF0F172A);
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('Staff Check-in'),
        actions: [
          if (_key != null)
            IconButton(
              tooltip: 'Unpair this screen',
              icon: const Icon(Icons.link_off_rounded),
              onPressed: _unpair,
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: _loading
              ? const CircularProgressIndicator(color: Colors.white)
              : _key == null
              ? _unpaired()
              : _paired(),
        ),
      ),
    );
  }

  Widget _unpaired() => Padding(
    padding: const EdgeInsets.all(32),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.qr_code_2_rounded, color: Colors.white70, size: 90),
        const SizedBox(height: 20),
        const Text(
          'This device is not paired yet',
          style: TextStyle(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          "On the admin's phone, open Staff Attendance → Setup → Pair a check-in screen. Then scan the code shown there.",
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white70, fontSize: 15, height: 1.5),
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: _pair,
          icon: const Icon(Icons.qr_code_scanner_rounded),
          label: const Text('Scan pairing code'),
        ),
      ],
    ),
  );

  Widget _paired() {
    final s = _state;
    final status = s?['status']?.toString();
    final school = s?['school_name']?.toString() ?? '';
    Widget body;
    if (s == null) {
      body = const CircularProgressIndicator(color: Colors.white);
    } else if (status == 'ok') {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
            ),
            child: QrImageView(
              data: s['code'].toString(),
              size: 280,
              backgroundColor: Colors.white,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'New code in $_secondsLeft s',
            style: const TextStyle(color: Colors.white70, fontSize: 15),
          ),
          const SizedBox(height: 6),
          const Text(
            'Open Trideta on your phone and tap Check in or Check out, then scan this code.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 16),
          ),
        ],
      );
    } else {
      final (IconData icon, String text) = switch (status) {
        'closed' => (
          Icons.event_busy_rounded,
          s['reason']?.toString() ?? 'The school is closed today.',
        ),
        'inactive' => (
          Icons.power_settings_new_rounded,
          'Staff attendance is not active for this school.',
        ),
        _ => (
          Icons.link_off_rounded,
          'This screen was unpaired by the admin. Pair it again to continue.',
        ),
      };
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white70, size: 80),
          const SizedBox(height: 16),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 18),
          ),
          if (status == 'revoked') ...[
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _pair,
              icon: const Icon(Icons.qr_code_scanner_rounded),
              label: const Text('Scan pairing code'),
            ),
          ],
        ],
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (school.isNotEmpty)
            Text(
              school.toUpperCase(),
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
              ),
            ),
          const SizedBox(height: 6),
          Text(
            DateFormat('EEEE d MMMM · h:mm a').format(_now),
            style: const TextStyle(color: Colors.white60, fontSize: 14),
          ),
          const SizedBox(height: 26),
          body,
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!, style: const TextStyle(color: Colors.orangeAccent)),
          ],
        ],
      ),
    );
  }
}
