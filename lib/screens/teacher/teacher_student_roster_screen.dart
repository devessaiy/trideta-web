import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/services/offline_queue.dart';
import 'package:trideta_v2/services/read_through.dart';
import 'package:trideta_v2/utils/resilient_request.dart';
import 'package:trideta_v2/widgets/sync_status_banner.dart';
import 'package:trideta_v2/utils/db_messages.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:screenshot/screenshot.dart';
import 'package:gal/gal.dart';

class TeacherStudentRosterScreen extends StatefulWidget {
  const TeacherStudentRosterScreen({super.key});

  @override
  State<TeacherStudentRosterScreen> createState() =>
      _TeacherStudentRosterScreenState();
}

class _TeacherStudentRosterScreenState extends State<TeacherStudentRosterScreen>
    with SingleTickerProviderStateMixin, AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  bool _isLoading = true;
  String? _schoolId;

  late TabController _tabController;

  List<String> _myClasses = [];
  String? _selectedClass;
  List<Map<String, dynamic>> _allMyStudents = [];

  // Attendance State
  Map<String, String> _attendanceState = {};
  final MobileScannerController _scannerController = MobileScannerController();
  bool _isProcessingScan = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _fetchMyStudentsAndAttendance();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _scannerController.dispose();
    super.dispose();
  }

  /// Loads the teacher's classes, the class list and today's attendance.
  /// Each read keeps a copy on the phone, so the roster still opens with weak
  /// or no internet. Attendance saved on this phone but not yet uploaded is
  /// shown on top, so a teacher always sees what they marked.
  Future<void> _fetchMyStudentsAndAttendance() async {
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;

      final profile = await readThrough<Map<String, dynamic>>(
        'roster-profile:${user.id}',
        () async => Map<String, dynamic>.from(
          await _supabase
              .from('profiles')
              .select('school_id')
              .eq('id', user.id)
              .single(),
        ),
      );
      _schoolId = profile['school_id'];

      final assignments = await readThrough<List<Map<String, dynamic>>>(
        'roster-classes:${user.id}',
        () async => List<Map<String, dynamic>>.from(
          await _supabase
              .from('staff_assignments')
              .select('class_assigned')
              .eq('staff_id', user.id),
        ),
      );

      Set<String> allowedClasses = assignments
          .map((a) => a['class_assigned'].toString())
          .toSet();

      _myClasses = allowedClasses.toList()..sort();
      if (_myClasses.isNotEmpty && _selectedClass == null) {
        _selectedClass = _myClasses.first;
      }

      if (_selectedClass != null) {
        final cls = _selectedClass!;
        final studentsRes = await readThrough<List<Map<String, dynamic>>>(
          'roster-students:${user.id}:$cls',
          () async => List<Map<String, dynamic>>.from(
            await _supabase
                .from('students')
                .select(
                  'id, first_name, last_name, admission_no, class_level, gender, passport_url',
                )
                .eq('school_id', _schoolId!)
                .eq('class_level', cls)
                .order('first_name', ascending: true),
          ),
        );

        final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
        final attendanceRes = await readThrough<List<Map<String, dynamic>>>(
          'roster-attendance:${user.id}:$cls:$todayStr',
          () async => List<Map<String, dynamic>>.from(
            await _supabase
                .from('attendance')
                .select('student_id, status')
                .eq('class_level', cls)
                .eq('date', todayStr),
          ),
        );

        Map<String, String> existingData = {};
        for (var record in attendanceRes) {
          existingData[record['student_id'].toString()] = record['status']
              .toString();
        }
        // Marks waiting on this phone are newer than the server copy.
        await OfflineQueue.instance.ready();
        final ids = {for (final s in studentsRes) s['id'].toString()};
        for (final r in OfflineQueue.instance.queuedRows('attendance')) {
          final sid = r['student_id']?.toString();
          if (r['date'] == todayStr && sid != null && ids.contains(sid)) {
            existingData[sid] = r['status'].toString();
          }
        }

        if (mounted && _selectedClass == cls) {
          setState(() {
            _allMyStudents = studentsRes;
            _attendanceState = existingData;
            _isLoading = false;
          });
        }
      } else {
        if (mounted) setState(() => _isLoading = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog(
          isTransientError(e)
              ? "There is no usable internet, and this class has not been opened on this phone before. Please try again when you are online."
              : "Failed to load roster and attendance: $e",
        );
      }
    }
  }

  /// Saves attendance rows. One request: each student has one row per day
  /// (the database allows no second), so saving again only updates the
  /// status and repeating it after a bad connection is harmless. Nothing is
  /// deleted first, so a dropped connection can never wipe a day's register.
  /// With no usable internet the rows are kept safely on the phone and
  /// uploaded automatically. Returns true when they were kept on the phone.
  Future<bool> _saveAttendanceRows(
    List<Map<String, dynamic>> rows, {
    required String label,
  }) async {
    String keyOf(Map<String, dynamic> r) => '${r['student_id']}|${r['date']}';
    try {
      await retryIdempotent(
        () async => await _supabase
            .from('attendance')
            .upsert(rows, onConflict: 'student_id,date'),
        maxAttempts: 2,
        timeout: const Duration(seconds: 20),
      );
      // This save is newer than anything still waiting on the phone.
      await OfflineQueue.instance.dropSuperseded(
        table: 'attendance',
        savedRows: rows,
        keyOf: keyOf,
      );
      return false;
    } catch (e) {
      if (!isTransientError(e)) rethrow;
      await OfflineQueue.instance.enqueueUpsert(
        label: label,
        table: 'attendance',
        onConflict: 'student_id,date',
        rows: rows,
      );
      return true;
    }
  }

  Future<void> _saveManualAttendance() async {
    if (_attendanceState.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text("No attendance marked yet."),
          backgroundColor: TD.warning(false),
        ),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
      final user = _supabase.auth.currentUser!;
      final classIds = {for (final s in _allMyStudents) s['id'].toString()};

      List<Map<String, dynamic>> upsertData = [];
      _attendanceState.forEach((studentId, status) {
        if (!classIds.contains(studentId)) return;
        upsertData.add({
          'school_id': _schoolId,
          'student_id': studentId,
          'class_level': _selectedClass,
          'date': todayStr,
          'status': status,
          'recorded_by': user.id,
        });
      });

      final queued = await _saveAttendanceRows(
        upsertData,
        label: 'Attendance - $_selectedClass ($todayStr)',
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              queued
                  ? "No usable internet. Attendance is saved on this phone and will upload automatically."
                  : "Attendance saved successfully!",
            ),
          ),
        );
        setState(() => _isLoading = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog("Save Error: ${friendlyDbMessage(e)}");
      }
    }
  }

  // 🚨 LOGIC UNTOUCHED
  void _onDetect(BarcodeCapture capture) async {
    if (_isProcessingScan) return;
    final List<Barcode> barcodes = capture.barcodes;
    if (barcodes.isEmpty || barcodes.first.rawValue == null) return;

    final String scannedAdmNo = barcodes.first.rawValue!;
    setState(() => _isProcessingScan = true);
    _scannerController.stop();

    try {
      final student = _allMyStudents.firstWhere(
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

  // 🚨 UI POLISHED (Premium Dialog)
  Future<void> _showScannerActionPopup(Map<String, dynamic> student) async {
    final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());

    if (_attendanceState.containsKey(student['id'].toString())) {
      await showTNotice(
        context,
        icon: Icons.check_circle_outline_rounded,
        title: "Already marked",
        message: "${student['first_name']} was already marked ${_attendanceState[student['id'].toString()]} today.",
      );
      return;
    }

    String selectedStatus = 'Punctual';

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
                    onTap: () => setDialogState(() => selectedStatus = status),
                  ),
              ],
            ),
            actions: [
              Expanded(child: TButton("Cancel", secondary: true, height: 52, onPressed: () => Navigator.pop(ctx))),
              const SizedBox(width: 10),
              Expanded(
                child: TButton(
                  "Save",
                  height: 52,
                  onPressed: () async {
                    Navigator.pop(ctx);
                    try {
                      final queued = await _saveAttendanceRows(
                        [
                          {
                            'school_id': _schoolId,
                            'student_id': student['id'],
                            'class_level': _selectedClass,
                            'date': todayStr,
                            'status': selectedStatus,
                            'recorded_by': _supabase.auth.currentUser!.id,
                          },
                        ],
                        label: 'Attendance - ${student['first_name']} ${student['last_name']} ($todayStr)',
                      );
                      if (!mounted) return;
                      setState(() => _attendanceState[student['id'].toString()] = selectedStatus);
                      showTSnack(
                        this.context,
                        queued
                            ? "${student['first_name']} marked $selectedStatus, saved on this phone until the internet is back"
                            : "${student['first_name']} marked $selectedStatus",
                      );
                    } catch (e) {
                      if (mounted) showTSnack(this.context, "Failed to save", error: true);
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
    final int tab = _tabController.index;
    final int marked = _allMyStudents.where((s) => _attendanceState.containsKey(s['id'].toString())).length;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: TMaxWidth(
          maxWidth: 860,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 6),
                child: THeader(title: "Class roster"),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: SyncStatusBanner(),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_myClasses.isNotEmpty)
                      TDropdown<String>(
                        label: "Class",
                        icon: Icons.class_rounded,
                        items: _myClasses,
                        value: _myClasses.contains(_selectedClass) ? _selectedClass : null,
                        onChanged: (val) {
                          setState(() {
                            _selectedClass = val;
                            _isLoading = true;
                          });
                          _fetchMyStudentsAndAttendance();
                        },
                      ),
                    TSegmented(
                      labels: const ["Class list", "Scan QR"],
                      index: tab,
                      onChanged: (i) => setState(() => _tabController.index = i),
                    ),
                    const SizedBox(height: 10),
                    if (!_isLoading && tab == 0 && _allMyStudents.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Expanded(child: Text(DateFormat('EEEE d MMMM').format(DateTime.now()), style: TD.t(d).copyWith(fontSize: 14))),
                            TTag(
                              "$marked of ${_allMyStudents.length} marked",
                              tone: marked == _allMyStudents.length ? TTone.success : TTone.info,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: _isLoading
                    ? Center(child: CircularProgressIndicator(color: TD.ink(d)))
                    : tab == 0
                    ? _buildManualTab(d)
                    : _buildScannerTab(d),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildManualTab(bool d) {
    if (_myClasses.isEmpty) {
      return const TEmpty(icon: Icons.class_outlined, title: "No classes yet", message: "You have not been given a class to teach yet.");
    }
    if (_allMyStudents.isEmpty) {
      return const TEmpty(icon: Icons.people_outline, title: "No students", message: "There are no students in this class yet.");
    }

    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            itemCount: _allMyStudents.length,
            itemBuilder: (context, index) {
              final student = _allMyStudents[index];
              final String sId = student['id'].toString();
              final status = _attendanceState[sId] ?? 'Unmarked';
              final String name = "${student['last_name'] ?? ''} ${student['first_name'] ?? ''}".trim();

              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: TD.card(d), borderRadius: BorderRadius.circular(24)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        TAvatar(imageUrl: student['passport_url']?.toString(), name: name.isEmpty ? '?' : name, size: 42),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TD.t(d).copyWith(fontSize: 15)),
                              Text(student['admission_no']?.toString() ?? "No ID", style: TD.u(d, size: 12)),
                            ],
                          ),
                        ),
                        if (status == 'Unmarked') ...[
                          TTag("Not marked", tone: _statusTone(status)),
                          const SizedBox(width: 6),
                        ],
                        TRoundButton(
                          icon: Icons.qr_code_rounded,
                          size: 36,
                          tooltip: "ID QR code",
                          onTap: () => showStudentQrCode(context, student, TD.ink(d), d),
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
                                onTap: () => setState(() => _attendanceState[sId] = s),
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

  Widget _buildScannerTab(bool d) {
    if (_selectedClass == null) {
      return const TEmpty(icon: Icons.touch_app_outlined, title: "Pick a class first");
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(32),
        child: Stack(
          fit: StackFit.expand,
          children: [
            MobileScanner(controller: _scannerController, onDetect: _onDetect),
            Center(
              child: Container(
                width: 240,
                height: 240,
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
// QR CODE: view and save to the gallery
// ============================================================================
void showStudentQrCode(BuildContext context, Map<String, dynamic> student, Color primaryColor, bool isDark) {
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
