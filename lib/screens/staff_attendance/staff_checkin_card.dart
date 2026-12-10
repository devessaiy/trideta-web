import 'package:intl/intl.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:trideta_v2/services/staff_attendance_service.dart';
import 'package:trideta_v2/utils/db_messages.dart';
import 'qr_scan_page.dart';

/// "My Attendance" card for staff dashboards. Shows nothing at all unless
/// staff attendance is active for the school (Premium + activated by Trideta).
class StaffCheckinCard extends StatefulWidget {
  final bool isDark;
  const StaffCheckinCard({super.key, required this.isDark});

  @override
  State<StaffCheckinCard> createState() => _StaffCheckinCardState();
}

class _StaffCheckinCardState extends State<StaffCheckinCard> {
  StaffAttendanceStatus? _status;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final s = await StaffAttendanceService.status().timeout(
        const Duration(seconds: 10),
      );
      if (mounted) setState(() => _status = s);
    } catch (_) {
      // Offline or the feature isn't installed: show nothing.
    }
  }

  Future<void> _act(bool checkIn) async {
    final s = _status!;
    String method;
    String? code;
    if (s.allows('screen')) {
      method = 'screen';
      code = await Navigator.push<String>(
        context,
        MaterialPageRoute(
          builder: (_) => QrScanPage(
            title: checkIn ? 'Check in' : 'Check out',
            hint: 'Scan the code on the school\'s check-in screen.',
            accept: StaffAttendanceService.looksLikeCheckinCode,
            wrongCodeMessage: 'That is not the school\'s check-in code.',
          ),
        ),
      );
      if (code == null) return;
    } else if (s.allows('self')) {
      method = 'self';
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(checkIn ? 'Check in now?' : 'Check out now?'),
          content: const Text(
            'Your school checks attendance without a scan, so this record will be reviewed by the admin.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(checkIn ? 'Check in' : 'Check out'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    } else {
      return; // gate only: the card explains it
    }

    setState(() => _busy = true);
    try {
      final res = await StaffAttendanceService.check(
        checkIn: checkIn,
        method: method,
        code: code,
      ).timeout(const Duration(seconds: 15));
      final st = res['status'];
      final msg = switch (st) {
        'checked_in' => 'Checked in. Have a good day!',
        'already_in' => 'You had already checked in today.',
        'checked_out' => 'Checked out. See you next time!',
        'already_out' => 'You had already checked out today.',
        'device_not_approved' =>
          res['message']?.toString() ??
              'This phone is waiting for the admin\'s approval.',
        _ => 'Done.',
      };
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: st == 'device_not_approved'
                ? TD.warning(false)
                : TD.success(false),
            duration: const Duration(seconds: 5),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is PostgrestException
                  ? friendlyDbMessage(e)
                  : 'No connection. Try again.',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _status;
    if (s == null || !s.active || !s.isStaff) return const SizedBox.shrink();

    final t = DateFormat('h:mm a');
    final isDark = widget.isDark;
    final primary = Theme.of(context).primaryColor;
    final ownPhone = s.allows('screen') || s.allows('self');
    String line;
    if (s.closedReason != null) {
      line = s.closedReason!;
    } else if (s.checkInAt == null) {
      line = 'You have not checked in today.';
    } else if (s.checkOutAt == null) {
      line = 'Checked in at ${t.format(s.checkInAt!)}.';
    } else {
      line =
          'Checked in ${t.format(s.checkInAt!)} · out ${t.format(s.checkOutAt!)}.';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: TD.card(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: primary.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.badge_rounded, color: primary),
              const SizedBox(width: 8),
              const Text(
                'My Attendance',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(line, style: const TextStyle(fontSize: 13)),
          if (!ownPhone && s.closedReason == null)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Your school records attendance at the gate: show your staff ID card when you arrive and leave.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ),
          if (ownPhone && s.closedReason == null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy || s.checkInAt != null
                        ? null
                        : () => _act(true),
                    icon: const Icon(Icons.login_rounded, size: 18),
                    label: const Text('Check in'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed:
                        _busy || s.checkInAt == null || s.checkOutAt != null
                        ? null
                        : () => _act(false),
                    icon: const Icon(Icons.logout_rounded, size: 18),
                    label: const Text('Check out'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
