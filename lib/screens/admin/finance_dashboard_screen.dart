import 'package:trideta_v2/screens/staff_attendance/staff_checkin_card.dart';
import 'package:trideta_v2/widgets/trideta_notice_card.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/utils/fetch_all.dart';
import 'package:trideta_v2/services/offline_queue.dart';
import 'package:trideta_v2/services/lookup_cache.dart';
import 'package:trideta_v2/widgets/lazy_indexed_stack.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:intl/intl.dart';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:trideta_v2/utils/photo_crop.dart';
import 'package:trideta_v2/main.dart' show isInteractingWithSystem;

// --- IMPORT YOUR ADMIN MODULAR SCREENS ---
import 'package:trideta_v2/screens/admin/record_payment_screen.dart';
import 'package:trideta_v2/screens/admin/receipt_history_screen.dart';
import 'package:trideta_v2/screens/admin/fee_structure_screen.dart';

import 'package:trideta_v2/screens/auth/login_screen.dart';
import 'package:trideta_v2/screens/shared/tutorials_screen.dart';

class FinanceDashboardScreen extends StatefulWidget {
  final String userRole;

  const FinanceDashboardScreen({super.key, this.userRole = 'bursar'});

  @override
  State<FinanceDashboardScreen> createState() => _FinanceDashboardScreenState();
}

class _FinanceDashboardScreenState extends State<FinanceDashboardScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  int _currentIndex = 0;
  bool _isLoading = true;
  String? _schoolId;
  String _schoolName = "Loading...";
  String? _schoolLogoUrl;

  String? _bursarName;
  String? _bursarAvatar;
  String _currentSession = "";

  // Data Stores
  List<Map<String, dynamic>> _students = [];
  List<String> _activeClasses = ['All Classes'];
  String _selectedClassFilter = 'All Classes';
  int _statusTab = 0;

  double _totalOutstanding = 0.0;
  double _totalCollected = 0.0;

  // Avatar State
  Uint8List? _newAvatarBytes;
  String _newAvatarExtension = 'jpg';
  bool _isUploadingAvatar = false;

  @override
  void initState() {
    super.initState();
    FinanceSignal.changes.addListener(_onFinanceChanged);
    _fetchAllData();
  }

  @override
  void dispose() {
    FinanceSignal.changes.removeListener(_onFinanceChanged);
    super.dispose();
  }

  /// A payment or fee changed: reload quietly (the figures stay on screen).
  void _onFinanceChanged() {
    if (mounted) _fetchAllData();
  }

  /// Pull-to-refresh: fresh lookups, then a quiet reload.
  Future<void> _refresh() {
    LookupCache.clear();
    return _fetchAllData();
  }

  bool _loadedOnce = false;
  bool _fetching = false;
  bool _fetchAgain = false;

  Future<void> _fetchAllData() async {
    // One load at a time; a change during a load runs one more after it.
    if (_fetching) {
      _fetchAgain = true;
      return;
    }
    _fetching = true;
    try {
      await _loadAllData();
    } finally {
      _fetching = false;
      if (_fetchAgain && mounted) {
        _fetchAgain = false;
        _fetchAllData();
      }
    }
  }

  Future<void> _loadAllData() async {
    final cacheKey = 'dash:bursar:${_supabase.auth.currentUser?.id}';
    // Open with the last saved copy (or what is already on screen) and
    // refresh quietly; the spinner shows only when there is nothing yet.
    bool showing = _loadedOnce;
    if (!showing) {
      final c = await LocalCache.get(cacheKey);
      if (c is Map && mounted) {
        setState(() {
          _schoolId = c['schoolId']?.toString();
          _schoolName = (c['schoolName'] ?? "My School").toString();
          _schoolLogoUrl = c['schoolLogoUrl']?.toString();
          _bursarName = c['bursarName']?.toString();
          _bursarAvatar = c['bursarAvatar']?.toString();
          _currentSession = (c['currentSession'] ?? "").toString();
          _activeClasses = [
            for (final x in (c['activeClasses'] as List? ?? const ['All Classes'])) x.toString(),
          ];
          _students = [
            for (final s in (c['students'] as List? ?? const []))
              Map<String, dynamic>.from(s as Map),
          ];
          _totalOutstanding = (c['outstanding'] as num?)?.toDouble() ?? 0;
          _totalCollected = (c['collected'] as num?)?.toDouble() ?? 0;
          _isLoading = false;
        });
        showing = true;
      }
    }
    if (!showing) setState(() => _isLoading = true);
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;

      // 1. Get Bursar Profile
      final profile = await _supabase
          .from('profiles')
          .select('school_id, full_name, passport_url')
          .eq('id', user.id)
          .single();
      _schoolId = profile['school_id'];
      _bursarName = profile['full_name'];
      _bursarAvatar = profile['passport_url'];

      if (_schoolId == null) {
        setState(() => _isLoading = false);
        return;
      }

      // Fetch School Details for Header
      final schoolData = await _supabase
          .from('schools')
          .select('name, logo_url, active_classes, current_session')
          .eq('id', _schoolId!)
          .single();
      _schoolName = schoolData['name'] ?? "My School";
      _schoolLogoUrl = schoolData['logo_url'];
      _currentSession = schoolData['current_session'] ?? "";

      final fetchedClasses = List<String>.from(
        schoolData['active_classes'] ?? [],
      );
      _activeClasses = ['All Classes', ...fetchedClasses];

      // 3. Fetch from the dedicated tables. ⚡ Only the columns used below,
      // and the three reads run at the same time.
      final studentsFuture = fetchAllRows(
        () => _supabase
          .from('students')
          .select(
            'id, first_name, last_name, class_level, category, admission_no, passport_url',
          )
          .eq('school_id', _schoolId!),
      );
      final feesFuture = _supabase
          .from('fee_structures')
          .select('amount, applicable_classes, applicable_categories')
          .eq('school_id', _schoolId!)
          .eq('academic_session', _currentSession)
          .then((v) => v); // a plain Future: the request is sent once
      final paymentsFuture = fetchAllRows(
        () => _supabase
          .from('transactions')
          .select('student_id, amount')
          .eq('school_id', _schoolId!)
          .eq('academic_session', _currentSession),
      );
      final results = await Future.wait<List<Map<String, dynamic>>>([
        studentsFuture,
        feesFuture,
        paymentsFuture,
      ]);
      final studentsRes = results[0];
      final feesRes = results[1];
      final paymentsRes = results[2];

      // 4. PROCESS THE DYNAMIC CALCULATIONS
      double totalCollected = 0.0;
      double totalExpected = 0.0;

      for (var p in paymentsRes) {
        totalCollected += (p['amount'] ?? 0).toDouble();
      }

      // Process Students List
      List<Map<String, dynamic>> processedStudents = [];

      for (var student in studentsRes) {
        String sId = student['id'].toString();
        String sClass = student['class_level'] ?? '';
        String sCategory = student['category'] ?? 'Regular';

        // Calculate how much this specific student is supposed to pay
        double expectedFee = 0.0;
        for (var fee in feesRes) {
          List<dynamic> appClasses = fee['applicable_classes'] ?? [];
          List<dynamic> appCategories = fee['applicable_categories'] ?? [];

          if (appClasses.contains(sClass) &&
              appCategories.contains(sCategory)) {
            expectedFee += (fee['amount'] ?? 0).toDouble();
          }
        }

        // Calculate how much this student has actually paid
        double amountPaid = 0.0;
        for (var p in paymentsRes) {
          if (p['student_id'].toString() == sId) {
            amountPaid += (p['amount'] ?? 0).toDouble();
          }
        }

        // Determine Balance and Status
        double balance = expectedFee - amountPaid;
        totalExpected += expectedFee;

        String status = 'Unpaid';
        if (expectedFee > 0 && amountPaid >= expectedFee) {
          status = 'Fully Paid';
          balance = 0.0; // Cap it
        } else if (amountPaid > 0 && amountPaid < expectedFee) {
          status = 'Partly Paid';
        } else if (expectedFee == 0) {
          status = 'Fully Paid';
          balance = 0.0;
        }

        processedStudents.add({
          'id': student['id'],
          'full_name': '${student['first_name']} ${student['last_name']}',
          'student_class': sClass,
          'admission_no': student['admission_no'] ?? 'N/A',
          'balance': balance,
          'payment_status': status,
          'passport_url': student['passport_url'],
        });
      }

      double outstanding = totalExpected - totalCollected;
      if (outstanding < 0) outstanding = 0;

      if (mounted) {
        setState(() {
          _students = processedStudents;
          _totalOutstanding = outstanding;
          _totalCollected = totalCollected;
          _isLoading = false;
        });
      }
      _loadedOnce = true;
      await LocalCache.put(cacheKey, {
        'schoolId': _schoolId,
        'schoolName': _schoolName,
        'schoolLogoUrl': _schoolLogoUrl,
        'bursarName': _bursarName,
        'bursarAvatar': _bursarAvatar,
        'currentSession': _currentSession,
        'activeClasses': _activeClasses,
        'students': processedStudents,
        'outstanding': outstanding,
        'collected': totalCollected,
      });
    } catch (e) {
      debugPrint("Finance Fetch Error: $e");
      if (mounted) {
        setState(() => _isLoading = false);
        if (showing) return; // keep the saved copy on screen, quietly
        showAuthErrorDialog(
          "Failed to sync financial data. Check your connection.",
        );
      }
    }
  }

  Future<void> _onTabTapped(int index) async {
    if (_newAvatarBytes != null && index != 3) {
      bool? discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text("Unsaved Profile Picture"),
          content: const Text(
            "You have an unsaved profile picture. Discard it?",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text("Keep Editing"),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text("Discard", style: TextStyle(color: Colors.red)),
            ),
          ],
        ),
      );
      if (discard != true) return;
      setState(() => _newAvatarBytes = null);
    }
    setState(() => _currentIndex = index);
  }

  void _showChangePasswordDialog() {
    final newPasswordCtrl = TextEditingController();
    final confirmPasswordCtrl = TextEditingController();
    bool isSaving = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          return TDialog(
            icon: Icons.lock_reset_rounded,
            title: "Change password",
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: newPasswordCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: "New password (6+ characters)"),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: confirmPasswordCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: "Confirm password"),
                ),
              ],
            ),
            actions: [
              Expanded(
                child: TButton(
                  "Cancel",
                  secondary: true,
                  height: 52,
                  onPressed: isSaving ? null : () => Navigator.pop(context),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TButton(
                  "Update",
                  height: 52,
                  loading: isSaving,
                  onPressed: isSaving
                      ? null
                      : () async {
                          if (newPasswordCtrl.text.length < 6) {
                            showTSnack(context, "Use at least 6 characters", error: true);
                            return;
                          }
                          if (newPasswordCtrl.text != confirmPasswordCtrl.text) {
                            showTSnack(context, "Passwords do not match", error: true);
                            return;
                          }
                          setDialogState(() => isSaving = true);
                          try {
                            await _supabase.auth.updateUser(
                              UserAttributes(password: newPasswordCtrl.text),
                            );
                            if (mounted) {
                              Navigator.pop(context);
                              showSuccessDialog("Password Updated", "Your account is secured.");
                            }
                          } catch (e) {
                            setDialogState(() => isSaving = false);
                            showAuthErrorDialog("Error: $e");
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

  /// Picks a new profile picture, then opens the cropper (the same one the
  /// staff and student passport photos use), so the bursar can frame it.
  Future<void> _pickAvatar() async {
    isInteractingWithSystem = true;
    try {
      final image = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 1600, maxHeight: 1600);
      if (image == null || !mounted) return;
      final bytes = await image.readAsBytes();
      if (!mounted) return;
      final cropped = await cropPhoto(context, bytes);
      if (cropped == null || !mounted) return;
      setState(() {
        _newAvatarBytes = cropped;
        _newAvatarExtension = 'jpg';
      });
    } catch (e) {
      debugPrint("Profile picture pick error: $e");
    } finally {
      isInteractingWithSystem = false;
    }
  }

  Future<void> _uploadAvatar() async {
    if (_newAvatarBytes == null) return;
    setState(() => _isUploadingAvatar = true);
    try {
      final user = _supabase.auth.currentUser;
      final fileName =
          'bursar_${user!.id}_${DateTime.now().millisecondsSinceEpoch}.$_newAvatarExtension';
      final newUrl = await PhotoStore.upload(
        bytes: _newAvatarBytes!,
        kind: PhotoStore.kindStaff,
        schoolId: _schoolId.toString(),
        legacyPath: fileName,
      );
      await _supabase
          .from('profiles')
          .update({'passport_url': newUrl})
          .eq('id', user.id);

      setState(() {
        _bursarAvatar = newUrl;
        _newAvatarBytes = null;
        _isUploadingAvatar = false;
      });
      if (mounted) {
        showSuccessDialog(
          "Profile Updated",
          "Your profile picture has been saved.",
        );
      }
    } catch (e) {
      setState(() => _isUploadingAvatar = false);
      if (mounted) showAuthErrorDialog("Upload failed. Try again.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = TD.dark(context);
    final Color primaryColor = TD.ink(isDark);

    final List<Widget> pages = [
      _buildDashboardTab(isDark, primaryColor),
      _buildStudentsTab(isDark, primaryColor),
      const ReceiptHistoryScreen(embedded: true),
      _buildProfileTab(isDark, primaryColor),
    ];

    final Widget body = _isLoading
        ? Center(child: CircularProgressIndicator(strokeWidth: 2.6, color: TD.ink(isDark)))
        // ⚡ A tab is built (and loads its data) the first time it is opened.
        : LazyIndexedStack(index: _currentIndex, children: pages);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth > 800) {
          return Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  selectedIndex: _currentIndex,
                  onDestinationSelected: _onTabTapped,
                  labelType: NavigationRailLabelType.all,
                  leading: Padding(
                    padding: const EdgeInsets.only(bottom: 20, top: 15),
                    child: TAvatar(imageUrl: _bursarAvatar, name: _bursarName ?? "B", size: 48, background: TD.mint(isDark)),
                  ),
                  destinations: const [
                    NavigationRailDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard), label: Text('Dashboard')),
                    NavigationRailDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: Text('Students')),
                    NavigationRailDestination(icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long), label: Text('Receipts')),
                    NavigationRailDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: Text('Profile')),
                  ],
                ),
                Expanded(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1100), child: body))),
              ],
            ),
          );
        }
        return Scaffold(
          extendBody: true,
          body: body,
          bottomNavigationBar: TFloatingNav(
            items: const [
              TFloatingNavItem(icon: Icons.dashboard_outlined, activeIcon: Icons.dashboard, label: 'Dashboard'),
              TFloatingNavItem(icon: Icons.people_outline, activeIcon: Icons.people, label: 'Students'),
              TFloatingNavItem(icon: Icons.receipt_long_outlined, activeIcon: Icons.receipt_long, label: 'Receipts'),
              TFloatingNavItem(icon: Icons.person_outline, activeIcon: Icons.person, label: 'Profile'),
            ],
            index: _currentIndex,
            onTap: _onTabTapped,
          ),
        );
      },
    );
  }

  Widget _buildDashboardTab(bool isDark, Color primaryColor) {
    final f = NumberFormat.currency(symbol: '₦', decimalDigits: 0);
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 120),
          children: [
            Row(
              children: [
                TChip(
                  size: 48,
                  round: true,
                  background: TD.mint(isDark),
                  letter: _schoolName,
                  child: _schoolLogoUrl != null
                      ? Image(image: PhotoStore.image(_schoolLogoUrl!), fit: BoxFit.cover, width: 48, height: 48)
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_schoolName, style: TD.u(isDark), maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(
                        _bursarName ?? "Bursar",
                        style: TD.h(isDark, size: 20),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            const TridetaNoticeBanner(),
            StaffCheckinCard(isDark: isDark),
            THero(
              label: "Collected",
              value: f.format(_totalCollected),
              trailing: const TPill("Bursary", leading: TDot(TD.accent)),
              children: [
                Row(
                  children: [
                    Expanded(child: TMiniStat(label: "Outstanding", value: f.format(_totalOutstanding))),
                    const SizedBox(width: 10),
                    Expanded(child: TMiniStat(label: "Students", value: "${_students.length}")),
                  ],
                ),
              ],
            ),
            const TLabel("Finance"),
            TCard(
              color: TD.yellow(isDark),
              icon: Icons.add_card_rounded,
              title: "Record a payment",
              subtitle: "Post fees and print a receipt",
              trailing: const TPill("Open"),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const RecordPaymentScreen()),
              ).then((_) => _fetchAllData()),
            ),
            // Bursars only view fees; editing stays with the admin (FeeStructureScreen checks the role).
            TCard(
              color: TD.blue(isDark),
              icon: Icons.list_alt_rounded,
              title: "Fee structure",
              subtitle: "See the school's fees",
              trailing: const TPill("Open"),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const FeeStructureScreen()),
              ).then((_) => _fetchAllData()),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStudentsTab(bool isDark, Color primaryColor) {
    const statuses = ['Unpaid', 'Partly Paid', 'Fully Paid'];
    final status = statuses[_statusTab];
    final filtered = _students.where((s) {
      final matchesClass = _selectedClassFilter == 'All Classes' || s['student_class'] == _selectedClassFilter;
      return matchesClass && s['payment_status'] == status;
    }).toList();
    final f = NumberFormat.currency(symbol: '₦', decimalDigits: 0);

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
          children: [
            const TPageTitle("Students", subtitle: "Who has paid this term"),
            TChoiceRow(
              options: _activeClasses,
              selected: _selectedClassFilter,
              onSelected: (v) => setState(() => _selectedClassFilter = v),
            ),
            const SizedBox(height: 12),
            TSegmented(
              labels: const ["Unpaid", "Part paid", "Cleared"],
              index: _statusTab,
              onChanged: (i) => setState(() => _statusTab = i),
            ),
            const SizedBox(height: 12),
            if (filtered.isEmpty)
              const TEmpty(icon: Icons.groups_rounded, title: "Nobody here", message: "No students match this filter.")
            else
              // One row per ListView child: only rows on screen load photos.
              ...TGroup.lazy(
                context,
                [
                  for (final s in filtered)
                    TRow(
                      leading: TAvatar(
                        imageUrl: s['passport_url']?.toString(),
                        name: s['full_name']?.toString() ?? '',
                        size: 44,
                      ),
                      title: s['full_name']?.toString() ?? '',
                      subtitle: "${s['student_class']} · ${s['admission_no']}",
                      trailing: Text(
                        s['payment_status'] == 'Fully Paid' ? "Cleared" : f.format(s['balance'] ?? 0),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: s['payment_status'] == 'Fully Paid' ? TD.success(isDark) : TD.danger(isDark),
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildProfileTab(bool isDark, Color primaryColor) {
    final ImageProvider? img = _newAvatarBytes != null
        ? MemoryImage(_newAvatarBytes!)
        : (PhotoStore.isUsable(_bursarAvatar) ? PhotoStore.image(_bursarAvatar!) : null);

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
        children: [
          const TPageTitle("Profile"),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: TD.mint(isDark), borderRadius: BorderRadius.circular(32)),
            child: Row(
              children: [
                GestureDetector(
                  onTap: _pickAvatar,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      TAvatar(name: _bursarName ?? "B", image: img, size: 76),
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: TD.ink(isDark),
                            shape: BoxShape.circle,
                            border: Border.all(color: TD.mint(isDark), width: 3),
                          ),
                          child: Icon(Icons.camera_alt_rounded, size: 14, color: TD.onInk(isDark)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_bursarName ?? "Bursar", style: TD.h(isDark, size: 22), maxLines: 2, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 8),
                      const TPill("BURSAR", small: true),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_newAvatarBytes != null) ...[
            const SizedBox(height: 12),
            TButton(
              _isUploadingAvatar ? "Saving…" : "Save new photo",
              icon: Icons.check_rounded,
              loading: _isUploadingAvatar,
              onPressed: _isUploadingAvatar ? null : _uploadAvatar,
            ),
          ],
          const TLabel("Help"),
          TGroup(
            children: [
              TRow(
                icon: Icons.play_circle_outline_rounded,
                title: "Tutorials",
                subtitle: "Short videos on using Trideta",
                chevron: true,
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TutorialsScreen(roles: ['bursar']))),
              ),
            ],
          ),
          const TLabel("Account"),
          TGroup(
            children: [
              TRow(icon: Icons.lock_outline_rounded, title: "Change password", chevron: true, onTap: _showChangePasswordDialog),
              TRow(
                leading: TChip(icon: Icons.logout_rounded, size: 44, color: TD.danger(isDark)),
                title: "Log out",
                titleColor: TD.danger(isDark),
                onTap: () async {
                  final confirm = await showTConfirm(
                    context,
                    icon: Icons.logout_rounded,
                    title: "Log out?",
                    message: "You will need your email and password to sign in again.",
                    confirmLabel: "Log out",
                    danger: true,
                  );
                  if (confirm) {
                    await _supabase.auth.signOut();
                    if (mounted) {
                      Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
                        MaterialPageRoute(builder: (context) => const LoginScreen()),
                        (route) => false,
                      );
                    }
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
