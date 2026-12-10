import 'dart:convert'; // 🚨 Added to safely decode stringified JSON arrays
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:screenshot/screenshot.dart';
import 'package:intl/intl.dart';
import 'package:gal/gal.dart';
import 'package:trideta_v2/services/offline_queue.dart';
import 'package:trideta_v2/utils/resilient_request.dart';
import 'package:trideta_v2/widgets/sync_status_banner.dart';

class AttendanceScreen extends StatefulWidget {
  final List<String> accessibleClasses;
  final String schoolId;

  const AttendanceScreen({
    super.key,
    required this.accessibleClasses,
    required this.schoolId,
  });

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen>
    with SingleTickerProviderStateMixin {
  final _supabase = Supabase.instance.client;

  late TabController _tabController;
  bool _isLoading = true;

  String? _selectedClass;
  List<Map<String, dynamic>> _students = [];

  Map<String, String> _attendanceState = {};

  final MobileScannerController _scannerController = MobileScannerController();
  bool _isProcessingScan = false;

  // Calendar Tracking
  String _currentSession = "";
  String _currentTerm = "";
  List<String> _customOffDays = ['Saturday', 'Sunday']; // Default fallback
  bool _schoolOnHoliday = false; // Declared by the admin in the Master Broadsheet

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    OfflineQueue.instance.start();
    _fetchSchoolCalendar();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _scannerController.dispose();
    super.dispose();
  }

  /// Session, term and off days. Uses the copy saved on the phone if the
  /// internet is down.
  Future<Map<String, dynamic>> _loadCalendar() async {
    final cacheKey = 'calendar:${widget.schoolId}';
    try {
      final data = await retryRead(
        () async => await _supabase
            .from('schools')
            .select('current_session, current_term, off_days, is_on_holiday')
            .eq('id', widget.schoolId)
            .single(),
        maxAttempts: 2,
        timeout: const Duration(seconds: 12),
      );
      await LocalCache.put(cacheKey, data);
      return data;
    } catch (e) {
      final cached = await LocalCache.get(cacheKey);
      if (cached is Map) return Map<String, dynamic>.from(cached);
      rethrow;
    }
  }

  /// Puts changes that are saved on the phone but not yet uploaded on top of
  /// what the server says, so the teacher always sees their latest marks.
  Future<void> _applyQueued(Map<String, String> target, String dateStr) async {
    await OfflineQueue.instance.ready();
    for (final r in OfflineQueue.instance.queuedRows('attendance')) {
      if (r['class_level'] == _selectedClass && r['date'] == dateStr) {
        target[r['student_id'].toString()] = r['status'].toString();
      }
    }
  }

  Future<void> _fetchSchoolCalendar() async {
    try {
      final schoolData = await _loadCalendar();

      setState(() {
        _currentSession = schoolData['current_session'] ?? '';
        _currentTerm = schoolData['current_term'] ?? '';
        _schoolOnHoliday = schoolData['is_on_holiday'] == true;

        // 🚨 BULLETPROOF PARSING: Defeats double-stringified Supabase inputs
        var offData = schoolData['off_days'];
        if (offData != null) {
          if (offData is List) {
            _customOffDays = List<String>.from(offData);
          } else if (offData is String) {
            try {
              var decoded = jsonDecode(offData);
              // If Supabase double-wrapped the JSON string
              if (decoded is String) {
                decoded = jsonDecode(decoded);
              }
              _customOffDays = List<String>.from(decoded);
            } catch (e) {
              debugPrint("JSON Decode Error: $e");
            }
          }
        }
      });

      // 🚨 FAST-FAIL: If today is a holiday, stop loading immediately.
      if (_isOffDayOrHoliday()) {
        setState(() => _isLoading = false);
        return;
      }

      if (widget.accessibleClasses.isNotEmpty) {
        final validClasses = widget.accessibleClasses
            .where((c) => c != 'All My Classes')
            .toList();
        if (validClasses.isNotEmpty) {
          _selectedClass = validClasses.first;
          await _fetchStudentsAndTodayAttendance();
        }
      } else {
        setState(() => _isLoading = false);
      }
    } catch (e) {
      setState(() => _isLoading = false);
      debugPrint("Calendar Fetch Error: $e");
    }
  }

  bool _isOffDayOrHoliday() {
    // The admin declared the school on holiday (term break / long vacation).
    if (_schoolOnHoliday) return true;

    DateTime today = DateTime.now();
    // Day name from the day number, so it never depends on the phone language.
    const dayNames = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    final String weekdayName = dayNames[today.weekday - 1];

    // 1. Check Custom School Weekends (e.g., Thu/Fri for Subulussalaam)
    if (_customOffDays.any(
      (d) => d.trim().toLowerCase() == weekdayName.toLowerCase(),
    )) {
      return true;
    }

    // 2. Check Fixed Nigerian Public Holidays
    if (today.month == 1 && today.day == 1) return true; // New Year's Day
    if (today.month == 5 && today.day == 1) return true; // Workers' Day
    if (today.month == 6 && today.day == 12) return true; // Democracy Day
    if (today.month == 10 && today.day == 1) return true; // Independence Day
    if (today.month == 12 && today.day == 25) return true; // Christmas Day
    if (today.month == 12 && today.day == 26) return true; // Boxing Day

    return false;
  }

  Future<void> _fetchStudentsAndTodayAttendance() async {
    if (_selectedClass == null) return;
    setState(() => _isLoading = true);

    final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final rosterKey = 'roster:${widget.schoolId}:$_selectedClass';

    try {
      final studentsRes = await retryRead(
        () async => await _supabase
            .from('students')
            .select('id, first_name, last_name, admission_no, passport_url')
            .eq('school_id', widget.schoolId)
            .eq('class_level', _selectedClass!),
        maxAttempts: 2,
        timeout: const Duration(seconds: 15),
      );

      final attendanceRes = await retryRead(
        () async => await _supabase
            .from('attendance')
            .select('student_id, status')
            .eq('class_level', _selectedClass!)
            .eq('date', todayStr)
            .eq('academic_session', _currentSession)
            .eq('term', _currentTerm),
        maxAttempts: 2,
        timeout: const Duration(seconds: 15),
      );

      Map<String, String> existingData = {};
      for (var record in attendanceRes) {
        existingData[record['student_id'].toString()] = record['status']
            .toString();
      }
      await _applyQueued(existingData, todayStr);

      // Keep a copy of the class list on the phone for offline use.
      await LocalCache.put(rosterKey, studentsRes);

      if (mounted) {
        setState(() {
          _students = List<Map<String, dynamic>>.from(studentsRes);
          _attendanceState = existingData;
          _isLoading = false;
        });
      }
    } catch (e) {
      // No internet: use the class list saved on this phone, if there is one.
      final cached = await LocalCache.get(rosterKey);
      if (cached is List && cached.isNotEmpty) {
        final existing = <String, String>{};
        await _applyQueued(existing, todayStr);
        if (mounted) {
          setState(() {
            _students = cached
                .map((s) => Map<String, dynamic>.from(s as Map))
                .toList();
            _attendanceState = existing;
            _isLoading = false;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text(
                "You are offline. Showing your saved class list. Attendance will upload when you are back online.",
              ),
              backgroundColor: TD.warning(false),
            ),
          );
        }
        return;
      }

      if (mounted) setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text("Network Timeout: Please check your connection."),
            backgroundColor: TD.danger(false),
          ),
        );
      }
    }
  }

  Future<void> _saveManualAttendance() async {
    if (_attendanceState.isEmpty) return;
    if (_isOffDayOrHoliday()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text("Attendance is closed today."),
          backgroundColor: TD.danger(false),
        ),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
      final user = _supabase.auth.currentUser!;

      List<Map<String, dynamic>> upsertData = [];
      _attendanceState.forEach((studentId, status) {
        upsertData.add({
          'school_id': widget.schoolId,
          'student_id': studentId,
          'class_level': _selectedClass,
          'date': todayStr,
          'academic_session': _currentSession,
          'term': _currentTerm,
          'status': status,
          'recorded_by': user.id,
        });
      });

      try {
        await _supabase
            .from('attendance')
            .upsert(upsertData, onConflict: 'student_id, date')
            .timeout(const Duration(seconds: 12));
      } catch (e) {
        if (!isTransientError(e)) rethrow;
        // No usable internet: keep it safely on the phone and upload later.
        await OfflineQueue.instance.enqueueUpsert(
          label: 'Attendance - $_selectedClass ($todayStr)',
          table: 'attendance',
          onConflict: 'student_id, date',
          rows: upsertData,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text(
                "No internet. Attendance is saved on this phone and will upload automatically.",
              ),
              backgroundColor: TD.warning(false),
            ),
          );
          setState(() => _isLoading = false);
        }
        return;
      }
      await OfflineQueue.instance.dropSuperseded(
        table: 'attendance',
        savedRows: upsertData,
        keyOf: (r) => '${r['student_id']}|${r['date']}',
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text("Attendance saved successfully!"),
            backgroundColor: TD.success(false),
          ),
        );
        setState(() => _isLoading = false);
      }
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text("Failed to save. Ensure your internet is stable."),
            backgroundColor: TD.danger(false),
          ),
        );
      }
    }
  }

  void _onDetect(BarcodeCapture capture) async {
    if (_isProcessingScan) return;

    final List<Barcode> barcodes = capture.barcodes;
    if (barcodes.isEmpty || barcodes.first.rawValue == null) return;

    final String scannedAdmNo = barcodes.first.rawValue!;
    setState(() => _isProcessingScan = true);
    _scannerController.stop();

    try {
      final student = _students.firstWhere(
        (s) => s['admission_no'] == scannedAdmNo,
      );
      await _showScannerActionPopup(student);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              "Admission No. $scannedAdmNo not found in $_selectedClass",
            ),
            backgroundColor: TD.warning(false),
          ),
        );
      }
      await Future.delayed(const Duration(seconds: 2));
    }

    setState(() => _isProcessingScan = false);
    _scannerController.start();
  }

  Future<void> _showScannerActionPopup(Map<String, dynamic> student) async {
    if (_isOffDayOrHoliday()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text("Attendance is closed today."),
          backgroundColor: TD.danger(false),
        ),
      );
      return;
    }
    final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());

    if (_attendanceState.containsKey(student['id'])) {
      await showTNotice(
        context,
        icon: Icons.check_circle_outline_rounded,
        title: "Already marked",
        message: "${student['first_name']} was already marked ${_attendanceState[student['id']]} today.",
      );
      return;
    }

    String selectedStatus = 'Punctual';
    bool isSavingPopup = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final d = TD.dark(context);
          return TDialog(
            icon: Icons.how_to_reg_rounded,
            title: "${student['first_name']} ${student['last_name']}",
            content: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final status in _statuses)
                  TPill(
                    status,
                    background: selectedStatus == status ? _statusBg(status, d) : TD.bg(d),
                    leading: selectedStatus == status ? Icon(Icons.check_rounded, size: 16, color: TD.ink(d)) : null,
                    onTap: isSavingPopup ? null : () => setDialogState(() => selectedStatus = status),
                  ),
              ],
            ),
            actions: [
              if (!isSavingPopup) ...[
                Expanded(child: TButton("Cancel", secondary: true, height: 52, onPressed: () => Navigator.pop(ctx))),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: TButton(
                  "Save",
                  height: 52,
                  loading: isSavingPopup,
                  onPressed: isSavingPopup
                      ? null
                      : () async {
                          setDialogState(() => isSavingPopup = true);
                          try {
                            bool queued = false;
                            final row = {
                              'school_id': widget.schoolId,
                              'student_id': student['id'],
                              'class_level': _selectedClass,
                              'date': todayStr,
                              'academic_session': _currentSession,
                              'term': _currentTerm,
                              'status': selectedStatus,
                              'recorded_by': _supabase.auth.currentUser!.id,
                            };
                            try {
                              await _supabase
                                  .from('attendance')
                                  .upsert(row, onConflict: 'student_id, date')
                                  .timeout(const Duration(seconds: 10));
                            } catch (e) {
                              if (!isTransientError(e)) rethrow;
                              await OfflineQueue.instance.enqueueUpsert(
                                label: 'Attendance - $_selectedClass ($todayStr)',
                                table: 'attendance',
                                onConflict: 'student_id, date',
                                rows: [row],
                              );
                              queued = true;
                            }

                            if (!queued) {
                              await OfflineQueue.instance.dropSuperseded(
                                table: 'attendance',
                                savedRows: [row],
                                keyOf: (r) => '${r['student_id']}|${r['date']}',
                              );
                            }

                            setState(() => _attendanceState[student['id']] = selectedStatus);
                            if (mounted && ctx.mounted) {
                              Navigator.pop(ctx);
                              showTSnack(
                                this.context,
                                queued
                                    ? "${student['first_name']} marked $selectedStatus (saved on phone, will sync)"
                                    : "${student['first_name']} marked $selectedStatus",
                              );
                            }
                          } catch (e) {
                            setDialogState(() => isSavingPopup = false);
                            if (mounted) showTSnack(this.context, "Network error. Tap Save again.", error: true);
                          }
                        },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  static const _statuses = ['Punctual', 'Late', 'Absent', 'Sick'];

  Color _statusBg(String status, bool d) => switch (status) {
    'Punctual' => TD.mint(d),
    'Late' => TD.yellow(d),
    'Absent' => TD.red(d),
    'Sick' => TD.purple(d),
    _ => TD.chip(d),
  };

  TTone _statusTone(String status) => switch (status) {
    'Punctual' => TTone.success,
    'Late' => TTone.warning,
    'Absent' => TTone.danger,
    'Sick' => TTone.purple,
    _ => TTone.neutral,
  };

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    if (_isLoading) return const TLoading(title: "Attendance");

    if (_isOffDayOrHoliday()) {
      return TPage(
        title: "Attendance",
        children: [
          TMaxWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                THero(
                  color: TD.yellow(d),
                  label: _schoolOnHoliday ? "Holiday" : "Closed today",
                  value: _schoolOnHoliday ? "School on holiday" : "No attendance today",
                  caption: _schoolOnHoliday
                      ? "Attendance is closed until the next term begins."
                      : "Today is an off-day or public holiday in your school's calendar.",
                  trailing: const TChip(icon: Icons.event_busy_rounded, size: 48),
                ),
                TButton("Go back", icon: Icons.arrow_back_rounded, secondary: true, onPressed: () => Navigator.pop(context)),
              ],
            ),
          ),
        ],
      );
    }

    final validClasses = widget.accessibleClasses.where((c) => c != 'All My Classes').toList();
    final int tab = _tabController.index;
    final int marked = _students.where((s) => _attendanceState.containsKey(s['id'])).length;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: TMaxWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 6),
                child: THeader(title: "Attendance"),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SyncStatusBanner(),
                    TDropdown<String>(
                      label: "Class",
                      icon: Icons.class_rounded,
                      items: validClasses,
                      value: validClasses.contains(_selectedClass) ? _selectedClass : null,
                      onChanged: (val) {
                        setState(() => _selectedClass = val);
                        _fetchStudentsAndTodayAttendance();
                      },
                    ),
                    TSegmented(
                      labels: const ["Class list", "Scan QR"],
                      index: tab,
                      onChanged: (i) => setState(() => _tabController.index = i),
                    ),
                    const SizedBox(height: 10),
                    if (_selectedClass != null && tab == 0)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Expanded(child: Text(DateFormat('EEEE d MMMM').format(DateTime.now()), style: TD.t(d).copyWith(fontSize: 14))),
                            TTag("$marked of ${_students.length} marked", tone: marked == _students.length && marked > 0 ? TTone.success : TTone.info),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(child: tab == 0 ? _buildManualTab() : _buildScannerTab()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildManualTab() {
    final d = TD.dark(context);
    if (_selectedClass == null) {
      return const TEmpty(icon: Icons.touch_app_outlined, title: "Pick a class to start");
    }
    if (_students.isEmpty) {
      return const TEmpty(icon: Icons.groups_outlined, title: "No students in this class");
    }

    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            itemCount: _students.length,
            itemBuilder: (context, index) {
              final student = _students[index];
              final status = _attendanceState[student['id']] ?? 'Unmarked';
              final name = "${student['first_name']} ${student['last_name']}";
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: TD.card(d), borderRadius: BorderRadius.circular(24)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        TAvatar(imageUrl: student['passport_url'], name: name, size: 42),
                        const SizedBox(width: 12),
                        Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TD.t(d).copyWith(fontSize: 15))),
                        TRoundButton(
                          icon: Icons.qr_code_rounded,
                          size: 36,
                          tooltip: "ID QR code",
                          onTap: () => showStudentQrCode(context, student),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        for (final s in _statuses) ...[
                          Expanded(
                            child: Material(
                              color: status == s ? _statusBg(s, d) : TD.bg(d),
                              borderRadius: BorderRadius.circular(14),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () => setState(() => _attendanceState[student['id']] = s),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 9),
                                  child: Text(
                                    s,
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: status == s ? FontWeight.w800 : FontWeight.w600,
                                      color: status == s ? TD.ink(d) : TD.muted(d),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (s != _statuses.last) const SizedBox(width: 6),
                        ],
                      ],
                    ),
                    if (status == 'Unmarked')
                      Padding(padding: const EdgeInsets.only(top: 8), child: TTag("Not marked yet", tone: _statusTone(status))),
                  ],
                ),
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: TButton("Save attendance", icon: Icons.check_rounded, onPressed: _saveManualAttendance),
          ),
        ),
      ],
    );
  }

  Widget _buildScannerTab() {
    if (_selectedClass == null) {
      return const TEmpty(icon: Icons.touch_app_outlined, title: "Pick a class first");
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(32),
        child: Stack(
          children: [
            MobileScanner(controller: _scannerController, onDetect: _onDetect),
            Center(
              child: Container(
                width: 230,
                height: 230,
                decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 3), borderRadius: BorderRadius.circular(28)),
              ),
            ),
            Positioned(
              bottom: 24,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
                  child: const Text("Scan the QR on the student's ID card", style: TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
            if (_isProcessingScan)
              Container(color: Colors.black54, child: const Center(child: CircularProgressIndicator(color: Colors.white))),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// QR GENERATOR
// ============================================================================
void showStudentQrCode(BuildContext context, Map<String, dynamic> student) {
  final screenshotController = ScreenshotController();
  final String admNo = student['admission_no'] ?? 'NO_ID';

  showDialog(
    context: context,
    builder: (ctx) => TDialog(
      icon: Icons.qr_code_rounded,
      title: "Student QR code",
      message: admNo,
      content: Center(
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
          child: SizedBox(
            width: 210,
            height: 210,
            child: Screenshot(
              controller: screenshotController,
              child: Container(
                color: Colors.white,
                alignment: Alignment.center,
                child: QrImageView(data: admNo, version: QrVersions.auto, size: 200.0),
              ),
            ),
          ),
        ),
      ),
      actions: [
        Expanded(child: TButton("Close", secondary: true, height: 52, onPressed: () => Navigator.pop(ctx))),
        const SizedBox(width: 10),
        Expanded(
          child: TButton(
            "Save",
            icon: Icons.download_rounded,
            height: 52,
            onPressed: () async {
              final Uint8List? imageBytes = await screenshotController.capture();
              if (imageBytes == null) return;
              try {
                if (!await Gal.hasAccess(toAlbum: true)) {
                  await Gal.requestAccess(toAlbum: true);
                }
                await Gal.putImageBytes(imageBytes);
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  if (context.mounted) showTSnack(context, "QR code saved to your gallery.");
                }
              } catch (e) {
                if (context.mounted) showTSnack(context, "Could not save. Please allow photo access.", error: true);
              }
            },
          ),
        ),
      ],
    ),
  );
}
