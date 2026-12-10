import 'dart:convert';
import 'package:trideta_v2/theme/t.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:file_saver/file_saver.dart';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/screens/auth/login_screen.dart';

class SchoolDataExportScreen extends StatefulWidget {
  final String schoolId;
  final Set<String> alreadyDownloaded;

  const SchoolDataExportScreen({
    super.key,
    required this.schoolId,
    required this.alreadyDownloaded,
  });

  @override
  State<SchoolDataExportScreen> createState() => _SchoolDataExportScreenState();
}

class _SchoolDataExportScreenState extends State<SchoolDataExportScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  // 🚨 ALL 14 TRIDETA TABLES
  final List<Map<String, String>> _tablesToExport = [
    {'table': 'students', 'label': 'Student Biodata & Profiles'},
    {'table': 'transactions', 'label': 'Financial Receipts & Payments'},
    {'table': 'term_results', 'label': 'Academic Term Results'},
    {'table': 'exam_scores', 'label': 'Detailed Exam Scores'},
    {'table': 'affective_traits', 'label': 'Affective Traits & Behavior'},
    {'table': 'attendance', 'label': 'Daily Attendance Logs'},
    {'table': 'fee_structures', 'label': 'Fee Structures & Financials'},
    {'table': 'classes', 'label': 'Academic Classes'},
    {'table': 'class_subjects', 'label': 'Class Subject Mappings'},
    {'table': 'staff_assignments', 'label': 'Staff Roles & Assignments'},
    {'table': 'profiles', 'label': 'User Accounts & Access'},
    {'table': 'alerts', 'label': 'System & Action Alerts'},
    {'table': 'alert_reads', 'label': 'Alert Read Receipts'},
    {'table': 'schools', 'label': 'Core School Configuration'},
  ];

  late Set<String> _downloadedTables;
  String? _currentlyDownloading;
  bool _isDeleting = false;

  @override
  void initState() {
    super.initState();
    _downloadedTables = Set.from(widget.alreadyDownloaded);
  }

  Future<void> _downloadTable(String tableName, String label) async {
    setState(() => _currentlyDownloading = tableName);
    try {
      List<dynamic> response;
      try {
        if (tableName == 'schools') {
          response = await _supabase
              .from(tableName)
              .select('*')
              .eq('id', widget.schoolId);
        } else {
          response = await _supabase
              .from(tableName)
              .select('*')
              .eq('school_id', widget.schoolId);
        }
      } catch (_) {
        try {
          response = await _supabase.from(tableName).select('*');
        } catch (_) {
          response = [];
        }
      }

      if (response.isEmpty) {
        setState(() => _downloadedTables.add(tableName));
        if (mounted) {
          showSuccessDialog(
            "Export Complete",
            "No records found in $label. Marked as complete.",
          );
        }
        return;
      }

      final List<Map<String, dynamic>> data = List<Map<String, dynamic>>.from(
        response,
      );
      StringBuffer csvContent = StringBuffer();
      List<String> headers = data.first.keys.toList();
      csvContent.writeln(headers.join(','));

      for (var row in data) {
        List<String> rowValues = [];
        for (var header in headers) {
          String val = row[header]?.toString() ?? '';
          if (val.contains(',') || val.contains('"') || val.contains('\n')) {
            val = '"${val.replaceAll('"', '""')}"';
          }
          rowValues.add(val);
        }
        csvContent.writeln(rowValues.join(','));
      }

      final Uint8List bytes = utf8.encode(csvContent.toString());
      final String fileName =
          'Trideta_${tableName.toUpperCase()}_Backup_${DateTime.now().millisecondsSinceEpoch}';

      // 🚨 MOBILE APK FIX: Use saveAs on Mobile so Android/iOS saves to visible Downloads folder
      if (kIsWeb) {
        await FileSaver.instance.saveFile(
          name: fileName,
          bytes: bytes,
          fileExtension: 'csv',
          mimeType: MimeType.csv,
        );
      } else {
        final String? savedPath = await FileSaver.instance.saveAs(
          name: fileName,
          bytes: bytes,
          fileExtension: 'csv',
          mimeType: MimeType.csv,
        );
        if (savedPath == null || savedPath.isEmpty) {
          return;
        }
      }

      setState(() => _downloadedTables.add(tableName));
      if (mounted) {
        showSuccessDialog("Export Complete", "$label exported successfully!");
      }
    } catch (e) {
      if (mounted) {
        showAuthErrorDialog("Failed to export $label: $e");
      }
    } finally {
      if (mounted) setState(() => _currentlyDownloading = null);
    }
  }

  // ===========================================================================
  // 🚨 TOTAL ANNIHILATION ENGINE (STRICTLY UNTOUCHED)
  // ===========================================================================
  Future<void> _executeAnnihilation() async {
    if (_downloadedTables.length < _tablesToExport.length) {
      showAuthErrorDialog(
        "Incomplete Archive.\n\nYou must successfully download all ${_tablesToExport.length} data tables before the system will authorize account termination.",
      );
      return;
    }

    setState(() => _isDeleting = true);
    try {
      final currentUser = _supabase.auth.currentUser;
      final myEmail = currentUser?.email;

      // --- PHASE 1: RECONNAISSANCE & PARENT MIGRATION ---
      final profilesData = await _supabase
          .from('profiles')
          .select('id, email, role')
          .eq('school_id', widget.schoolId);
      List<String> emailsToDelete = [];

      for (var p in profilesData) {
        String? email = p['email']?.toString();
        String? role = p['role']?.toString();
        String? profileId = p['id']?.toString();

        if (email == null || email.isEmpty) continue;
        if (email == myEmail) {
          continue; // Skip active admin (we wipe admin last)
        }

        if (role == 'parent') {
          // Check if this parent has students in OTHER Trideta schools globally
          final otherStudents = await _supabase
              .from('students')
              .select('school_id')
              .eq('parent_email', email)
              .neq('school_id', widget.schoolId)
              .limit(1);

          if (otherStudents.isNotEmpty) {
            // SIBLING FOUND IN ANOTHER SCHOOL!
            // Migrate their profile to the other school instead of destroying it.
            String otherSchoolId = otherStudents.first['school_id'];
            await _supabase
                .from('profiles')
                .update({'school_id': otherSchoolId})
                .eq('id', profileId!);
            continue; // Safely skip adding this parent to the kill list
          } else {
            // No other children in the system. Mark for complete destruction.
            emailsToDelete.add(email);
          }
        } else {
          // Teachers and Staff are unique to the school. Mark for destruction.
          emailsToDelete.add(email);
        }
      }

      // --- PHASE 2: TABLE PURGE ---
      // Systematically wipe all child records to bypass Foreign Key constraint blocks
      final List<String> safeDeletionOrder = [
        'alert_reads',
        'alerts',
        'affective_traits',
        'exam_scores',
        'term_results',
        'attendance',
        'transactions',
        'staff_assignments',
        'class_subjects',
        'fee_structures',
        'students',
        'classes',
        'profiles',
      ];

      for (String tName in safeDeletionOrder) {
        try {
          await _supabase.from(tName).delete().eq('school_id', widget.schoolId);
        } catch (_) {}
      }

      // --- PHASE 3: CORE PURGE ---
      // Safely delete the parent school record
      await _supabase.from('schools').delete().eq('id', widget.schoolId);

      // --- PHASE 4: AUTH.USERS ANNIHILATION ---
      // Concurrently trigger Edge Function to wipe all harvested emails from Auth
      List<Future> deleteFutures = [];
      for (String email in emailsToDelete) {
        deleteFutures.add(
          _supabase.functions
              .invoke(
                'manage-user-auth',
                body: {'action': 'delete', 'email': email},
              )
              // ignore: invalid_return_type_for_catch_error
              .catchError((_) => null),
        );
      }
      await Future.wait(deleteFutures); // Execute the mass wipe

      // Finally, destroy the Admin's own Auth account to prevent API cutoff mid-process
      if (myEmail != null) {
        try {
          await _supabase.functions.invoke(
            'manage-user-auth',
            body: {'action': 'delete', 'email': myEmail},
          );
        } catch (_) {}
      }

      // Locally sign out
      await _supabase.auth.signOut();

      if (mounted) {
        showSuccessDialog(
          "School Deleted",
          "Your school, tables, and all associated user accounts have been permanently wiped from TriDeta.",
        );
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted) {
            Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(builder: (_) => const LoginScreen()),
              (route) => false,
            );
          }
        });
      }
    } catch (e) {
      if (mounted) {
        showAuthErrorDialog("Critical Failure during termination: $e");
      }
    } finally {
      if (mounted) setState(() => _isDeleting = false);
    }
  }

  Future<void> _confirmAnnihilation(bool isDark) async {
    if (_downloadedTables.length < _tablesToExport.length) {
      _executeAnnihilation(); // Shows why it is still locked.
      return;
    }
    final ok = await showTConfirm(
      context,
      icon: Icons.warning_amber_rounded,
      title: "Delete the whole school?",
      message:
          "This permanently deletes your school's data AND the parent, teacher and admin logins (except parents with children in other Trideta schools).\n\nThis cannot be undone.",
      confirmLabel: "Delete everything",
      danger: true,
    );
    if (ok) _executeAnnihilation();
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = TD.dark(context);
    final bool allSecured = _downloadedTables.length >= _tablesToExport.length;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _downloadedTables);
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
                child: THeader(title: "Export data", onBack: () => Navigator.pop(context, _downloadedTables)),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  children: [
                    TMaxWidth(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          THero(
                            color: allSecured ? TD.mint(isDark) : TD.yellow(isDark),
                            label: "Backed up",
                            value: "${_downloadedTables.length} of ${_tablesToExport.length}",
                            caption: allSecured
                                ? "Every table is saved to this device."
                                : "Download a CSV of each table below. All are needed before the school can be closed.",
                            trailing: TChip(icon: allSecured ? Icons.verified_rounded : Icons.download_rounded, size: 44),
                          ),
                          const TLabel("Tables"),
                          TGroup(
                            children: [
                              for (final t in _tablesToExport)
                                Builder(builder: (_) {
                                  final String tName = t['table']!;
                                  final String tLabel = t['label']!;
                                  final bool done = _downloadedTables.contains(tName);
                                  final bool busy = _currentlyDownloading == tName;
                                  return TRow(
                                    leading: TChip(
                                      icon: done ? Icons.check_rounded : Icons.table_chart_rounded,
                                      size: 44,
                                      background: done ? TD.mint(isDark) : TD.blue(isDark),
                                    ),
                                    title: tLabel,
                                    subtitle: done ? "Saved · $tName.csv" : "Not saved yet",
                                    trailing: busy
                                        ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: TD.ink(isDark)))
                                        : done
                                        ? Icon(Icons.cloud_done_rounded, color: TD.success(isDark))
                                        : TPill(
                                            "Export",
                                            small: true,
                                            background: TD.ink(isDark),
                                            color: TD.onInk(isDark),
                                            onTap: _currentlyDownloading != null ? null : () => _downloadTable(tName, tLabel),
                                          ),
                                    onTap: (done || _currentlyDownloading != null) ? null : () => _downloadTable(tName, tLabel),
                                  );
                                }),
                            ],
                          ),
                          const TLabel("Close the school"),
                          TCard(
                            color: TD.red(isDark),
                            leading: TChip(icon: Icons.delete_forever_rounded, size: 44, color: TD.danger(isDark)),
                            title: _isDeleting ? "Deleting…" : "Delete school and all data",
                            titleColor: TD.danger(isDark),
                            subtitle: "Only after every table above is saved.",
                            onTap: _isDeleting ? null : () => _confirmAnnihilation(isDark),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
