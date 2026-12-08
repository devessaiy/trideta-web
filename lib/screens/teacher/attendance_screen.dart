import 'dart:convert'; // 🚨 Added to safely decode stringified JSON arrays
import 'dart:typed_data';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';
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
  final Color _tridetaBlue = const Color(0xFF007ACC);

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
            const SnackBar(
              content: Text(
                "You are offline. Showing your saved class list. Attendance will upload when you are back online.",
              ),
              backgroundColor: Colors.orange,
            ),
          );
        }
        return;
      }

      if (mounted) setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Network Timeout: Please check your connection."),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _saveManualAttendance() async {
    if (_attendanceState.isEmpty) return;
    if (_isOffDayOrHoliday()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Attendance is closed today."),
          backgroundColor: Colors.red,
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
            const SnackBar(
              content: Text(
                "No internet. Attendance is saved on this phone and will upload automatically.",
              ),
              backgroundColor: Colors.orange,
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
          const SnackBar(
            content: Text("Attendance saved successfully!"),
            backgroundColor: Colors.green,
          ),
        );
        setState(() => _isLoading = false);
      }
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Failed to save. Ensure your internet is stable."),
            backgroundColor: Colors.red,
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
            backgroundColor: Colors.orange,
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
        const SnackBar(
          content: Text("Attendance is closed today."),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());

    if (_attendanceState.containsKey(student['id'])) {
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text("Already Marked"),
          content: Text(
            "${student['first_name']} was already marked '${_attendanceState[student['id']]}' today.",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("OK"),
            ),
          ],
        ),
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
          return AlertDialog(
            title: Text("${student['first_name']} ${student['last_name']}"),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: ['Punctual', 'Late', 'Absent', 'Sick'].map((status) {
                return RadioListTile<String>(
                  title: Text(status),
                  value: status,
                  groupValue: selectedStatus,
                  activeColor: _tridetaBlue,
                  onChanged: isSavingPopup
                      ? null
                      : (val) => setDialogState(() => selectedStatus = val!),
                );
              }).toList(),
            ),
            actions: [
              if (!isSavingPopup)
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text("Cancel"),
                ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: _tridetaBlue),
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

                          setState(
                            () => _attendanceState[student['id']] =
                                selectedStatus,
                          );
                          if (mounted) {
                            Navigator.pop(ctx);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  queued
                                      ? "${student['first_name']} marked $selectedStatus (saved on phone, will sync)"
                                      : "${student['first_name']} marked $selectedStatus",
                                ),
                                backgroundColor: queued
                                    ? Colors.orange
                                    : Colors.green,
                              ),
                            );
                          }
                        } catch (e) {
                          setDialogState(() => isSavingPopup = false);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text("Network Error. Tap Save again."),
                                backgroundColor: Colors.red,
                              ),
                            );
                          }
                        }
                      },
                child: isSavingPopup
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Text("SAVE", style: TextStyle(color: Colors.white)),
              ),
            ],
          );
        },
      ),
    );
  }

  // ===========================================================================
  // 🚨 THE NEW UX: FULL SCREEN BLOCKER
  // ===========================================================================
  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        backgroundColor: Colors.grey[100],
        appBar: AppBar(
          title: const Text(
            "Daily Attendance",
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          backgroundColor: _tridetaBlue,
          iconTheme: const IconThemeData(color: Colors.white),
        ),
        body: const Center(child: TridetaLoader()),
      );
    }

    // 🚨 The Action Block interceptor
    if (_isOffDayOrHoliday()) {
      return Scaffold(
        backgroundColor: Colors.grey[50],
        appBar: AppBar(
          title: const Text(
            "Daily Attendance",
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          backgroundColor: _tridetaBlue,
          iconTheme: const IconThemeData(color: Colors.white),
          elevation: 0,
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.orange.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.event_busy_rounded,
                    size: 80,
                    color: Colors.orange.shade600,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  _schoolOnHoliday ? "School on Holiday" : "Action Locked",
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    color: Colors.black87,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _schoolOnHoliday
                      ? "Your school is on holiday.\n\nAttendance recording is closed until the next term begins."
                      : "Today is marked as an Off-Day or Public Holiday in your school's calendar.\n\nAttendance recording has been disabled.",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    color: Colors.grey.shade600,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 40),
                SizedBox(
                  width: 220,
                  height: 50,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: _tridetaBlue,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      color: Colors.white,
                    ),
                    label: const Text(
                      "Go Back",
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final validClasses = widget.accessibleClasses
        .where((c) => c != 'All My Classes')
        .toList();

    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: const Text(
          "Daily Attendance",
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: _tridetaBlue,
        iconTheme: const IconThemeData(color: Colors.white),
        bottom: TabBar(
          controller: _tabController,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.white,
          tabs: const [
            Tab(icon: Icon(Icons.list_alt), text: "Manual List"),
            Tab(icon: Icon(Icons.qr_code_scanner), text: "QR Scanner"),
          ],
        ),
      ),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: SyncStatusBanner(),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: Colors.white,
            child: Row(
              children: [
                const Icon(Icons.class_, color: Colors.grey),
                const SizedBox(width: 15),
                Expanded(
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _selectedClass,
                      isExpanded: true,
                      hint: const Text("Select Class to Mark"),
                      items: validClasses
                          .map(
                            (c) => DropdownMenuItem(
                              value: c,
                              child: Text(
                                c,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        setState(() => _selectedClass = val);
                        _fetchStudentsAndTodayAttendance();
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              physics: const NeverScrollableScrollPhysics(),
              children: [_buildManualTab(), _buildScannerTab()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildManualTab() {
    if (_selectedClass == null) {
      return const Center(child: Text("Please select a class."));
    }
    if (_students.isEmpty) {
      return const Center(child: Text("No students found in this class."));
    }

    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          color: Colors.blue[50],
          child: Text(
            "Date: ${DateFormat('EEEE, MMM d, yyyy').format(DateTime.now())}",
            textAlign: TextAlign.center,
            style: TextStyle(color: _tridetaBlue, fontWeight: FontWeight.bold),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(10),
            itemCount: _students.length,
            itemBuilder: (context, index) {
              final student = _students[index];
              final status = _attendanceState[student['id']] ?? 'Unmarked';

              return Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: Colors.grey.shade300),
                ),
                child: ExpansionTile(
                  leading: CircleAvatar(
                    backgroundImage: student['passport_url'] != null
                        ? PhotoStore.image(student['passport_url'])
                        : null,
                    child: student['passport_url'] == null
                        ? const Icon(Icons.person)
                        : null,
                  ),
                  title: Text(
                    "${student['first_name']} ${student['last_name']}",
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    status,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: _getStatusColor(status),
                    ),
                  ),
                  childrenPadding: const EdgeInsets.all(10),
                  children: [
                    TextButton.icon(
                      onPressed: () => showStudentQrCode(context, student),
                      icon: const Icon(Icons.qr_code, size: 18),
                      label: const Text("View ID QR Code"),
                    ),
                    const Divider(),
                    Wrap(
                      spacing: 10,
                      children: ['Punctual', 'Late', 'Absent', 'Sick'].map((s) {
                        final isSelected = status == s;
                        return ChoiceChip(
                          label: Text(s),
                          selected: isSelected,
                          selectedColor: _getStatusColor(
                            s,
                          ).withValues(alpha: 0.2),
                          labelStyle: TextStyle(
                            color: isSelected
                                ? _getStatusColor(s)
                                : Colors.black,
                          ),
                          onSelected: (selected) {
                            if (selected) {
                              setState(
                                () => _attendanceState[student['id']] = s,
                              );
                            }
                          },
                        );
                      }).toList(),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        Container(
          padding: const EdgeInsets.all(16),
          color: Colors.white,
          width: double.infinity,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _tridetaBlue,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: _saveManualAttendance,
            child: const Text(
              "SAVE BATCH ATTENDANCE",
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildScannerTab() {
    if (_selectedClass == null) {
      return const Center(child: Text("Please select a class first."));
    }

    return Stack(
      children: [
        MobileScanner(controller: _scannerController, onDetect: _onDetect),
        Positioned(
          bottom: 40,
          left: 0,
          right: 0,
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Text(
                "Scan Student QR on ID Card",
                style: TextStyle(color: Colors.white, fontSize: 16),
              ),
            ),
          ),
        ),
        if (_isProcessingScan)
          Container(
            color: Colors.black54,
            child: const Center(child: TridetaLoader(color: Colors.white)),
          ),
      ],
    );
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'Punctual':
        return Colors.green;
      case 'Late':
        return Colors.orange;
      case 'Absent':
        return Colors.red;
      case 'Sick':
        return Colors.purple;
      default:
        return Colors.grey;
    }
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
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            "Student ID QR Code",
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          const SizedBox(height: 5),
          Text(admNo, style: TextStyle(color: Colors.grey[600])),
          const SizedBox(height: 20),
          SizedBox(
            width: 220,
            height: 220,
            child: Screenshot(
              controller: screenshotController,
              child: Container(
                color: Colors.white,
                alignment: Alignment.center,
                child: QrImageView(
                  data: admNo,
                  version: QrVersions.auto,
                  size: 200.0,
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF007ACC),
              ),
              onPressed: () async {
                final Uint8List? imageBytes = await screenshotController
                    .capture();
                if (imageBytes != null) {
                  try {
                    if (!await Gal.hasAccess(toAlbum: true)) {
                      await Gal.requestAccess(toAlbum: true);
                    }
                    await Gal.putImageBytes(imageBytes);
                    if (ctx.mounted) {
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text("QR Code saved to Gallery!"),
                          backgroundColor: Colors.green,
                        ),
                      );
                    }
                  } catch (e) {
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            "Failed to save. Ensure permissions are granted.",
                          ),
                          backgroundColor: Colors.red,
                        ),
                      );
                    }
                  }
                }
              },
              icon: const Icon(Icons.download, color: Colors.white),
              label: const Text(
                "Download for ID Card",
                style: TextStyle(color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
