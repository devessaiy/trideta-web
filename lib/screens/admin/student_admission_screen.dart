import 'package:trideta_v2/services/background_removal.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:trideta_v2/services/read_through.dart';
import 'package:flutter/foundation.dart'; // Lets us check kIsWeb
import 'dart:ui' as ui; // Required to read the AI's output
// import 'package:image_background_remover/image_background_remover.dart';
import 'dart:async';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pro_image_editor/pro_image_editor.dart'; // IMPORT FOR CROPPING
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/services.dart';
// import 'package:trideta_v2/utils/subscription_guard.dart'; // 🚨 INJECT THE GUARD

import 'package:trideta_v2/main.dart';
import 'package:trideta_v2/screens/admin/school_configuration_screen.dart';

// 🚨 MODULARIZED COMPONENTS
import 'package:trideta_v2/screens/admin/components/admission/admission_header_widget.dart';
import 'package:trideta_v2/screens/admin/components/admission/academic_setup_widget.dart';
import 'package:trideta_v2/screens/admin/components/admission/student_biodata_widget.dart';
import 'package:trideta_v2/screens/admin/components/admission/parent_routing_widget.dart';

class StudentAdmissionScreen extends StatefulWidget {
  const StudentAdmissionScreen({super.key});

  @override
  State<StudentAdmissionScreen> createState() => _StudentAdmissionScreenState();
}

class _StudentAdmissionScreenState extends State<StudentAdmissionScreen>
    with AuthErrorHandler {
  final _formKey = GlobalKey<FormState>();
  final _supabase = Supabase.instance.client;

  // --- CONTROLLERS ---
  final _firstNameController = TextEditingController();
  final _middleNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _dobController = TextEditingController();
  final _parentNameController = TextEditingController();
  final _parentEmailController = TextEditingController();
  final _loginPhoneController = TextEditingController();
  final _parentPhoneController = TextEditingController();
  final _addressController = TextEditingController();
  final _parentPasswordController = TextEditingController();
  final _parentConfirmPasswordController = TextEditingController();

  // --- STATE ---
  XFile? _pickedFile;
  Uint8List? _webImage;
  final ImagePicker _picker = ImagePicker();

  List<String> _activeClasses = [];
  // ignore: unused_field
  List<Map<String, dynamic>> _allClassesData = [];
  final Map<String, String> _classNameToIdMap = {};

  bool _isLoading = true;
  bool _hasClasses = false;

  String _currentSchoolName = "";
  String _schoolId = "";

  String _globalSession = "2025/2026";
  String _globalTerm = "1st Term";
  String _resolvedSession = "2025/2026";
  String _resolvedTerm = "1st Term";

  String? _selectedClass;
  String? _selectedDepartment;
  String _selectedGender = "Male";
  String _studentCategory = "Regular";
  String _generatedID = "---/--/--/---";

  String? _selectedAdmissionYear; // 🚨 NEW STATE FOR ADMISSION YEAR

  bool _usePhoneAsLogin = false;
  bool _isObscure1 = true;
  bool _isObscure2 = true;

  Timer? _debounce;
  bool _isExistingParentFound = false;
  bool _nameFromLookup = false; // parent name was filled by the lookup
  static const String _staffEmailMessage =
      "This email belongs to a school staff account on Trideta (an admin, teacher or bursar).\n\nPlease register this parent with their phone number instead.";

  // Server-side check across ALL schools. Returns only true/false (never which
  // school). Fails open here on purpose: create-parent-account enforces the
  // same rule on the server, so a network hiccup can never block a real admission.
  String _lastStaffWarnedEmail = '';

  // Turns an edge-function failure into the clean message the server sent
  // (shown in the app's own popup) instead of a raw exception dump.
  String _friendlyFunctionError(Object e, String fallbackPrefix) {
    if (e is FunctionException) {
      final d = e.details;
      if (d is Map &&
          d['error'] is String &&
          (d['error'] as String).isNotEmpty) {
        return d['error'] as String;
      }
      if (d is String && d.isNotEmpty) return d;
    }
    return "$fallbackPrefix: $e";
  }

  Future<bool> _isStaffEmail(String email) async {
    try {
      final res = await _supabase.rpc(
        'check_staff_email',
        params: {'p_email': email},
      );
      return res == true;
    } catch (e) {
      debugPrint("Staff email check error: $e");
      return false;
    }
  }

  bool _pwdHasMinLength = false;
  bool _pwdHasNumber = false;
  bool _pwdMatch = false;

  @override
  void initState() {
    super.initState();
    _fetchSchoolConfig();
    _parentPasswordController.addListener(_validatePassword);
    _parentConfirmPasswordController.addListener(_validatePassword);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _parentPasswordController.removeListener(_validatePassword);
    _parentConfirmPasswordController.removeListener(_validatePassword);
    super.dispose();
  }

  // ===========================================================================
  // 🚨 THE LOGIC ENGINE
  // ===========================================================================
  Future<void> _fetchSchoolConfig() async {
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;
      final profile = await readThrough(
        'a851cdd3|profiles|${user.id}',
        () async => await _supabase
            .from('profiles')
            .select('school_id')
            .eq('id', user.id)
            .single(),
        fresh: const Duration(minutes: 10),
      );
      final sId = profile['school_id'];
      if (mounted) setState(() => _schoolId = sId);

      final school = await readThrough(
        '4befc1ae|schools|$sId',
        () async => await _supabase
            .from('schools')
            .select('name, current_session, current_term')
            .eq('id', sId)
            .single(),
      );
      final classesData = await readThrough(
        'c1a55e5a|classes|$sId',
        () async => await _supabase
            .from('classes')
            .select('id, name') // ✅ SANITIZED: Only fetch id and name
            .eq('school_id', sId)
            .order('list_order', ascending: true),
        fresh: const Duration(minutes: 2),
      );

      if (mounted) {
        setState(() {
          _currentSchoolName = school['name'] ?? "";
          _globalSession = school['current_session'] ?? "2025/2026";
          _globalTerm = school['current_term'] ?? "1st Term";

          _classNameToIdMap.clear();
          if (classesData.isNotEmpty) {
            _allClassesData = List<Map<String, dynamic>>.from(classesData);
            for (var c in classesData) {
              _classNameToIdMap[c['name'].toString()] = c['id'].toString();
            }
            _activeClasses = classesData
                .map((c) => c['name'].toString())
                .toList();
            _hasClasses = true;
            _selectedClass = _activeClasses[0];
            _resolveSessionForClass(_selectedClass!);
          }
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _resolveSessionForClass(String className) {
    setState(() {
      _selectedClass = className;
      _resolvedSession = _globalSession; // ✅ LOCKED TO GLOBAL
      _resolvedTerm = _globalTerm; // ✅ LOCKED TO GLOBAL
    });
    _updateSmartID();
  }

  void _updateSmartID() {
    if (_selectedClass == null || _currentSchoolName.isEmpty) return;
    String schoolPrefix = _currentSchoolName
        .split(" ")
        .where((w) => !["of", "the", "school"].contains(w.toLowerCase()))
        .map((w) => w[0])
        .join()
        .toUpperCase();

    // 🚨 UPDATED LOGIC: Using the selected Admission Year to generate the ID
    String fullYear = _selectedAdmissionYear ?? DateTime.now().year.toString();
    String year = fullYear.length >= 4 ? fullYear.substring(2) : fullYear;

    String cls = _selectedClass!;
    String classCode = "GN";
    if (cls.contains("JSS 1")) classCode = "J1";
    if (cls.contains("JSS 2")) classCode = "J2";
    if (cls.contains("JSS 3")) classCode = "J3";
    if (cls.contains("SS 1")) classCode = "S1";
    if (cls.contains("SS 2")) classCode = "S2";
    if (cls.contains("SS 3")) classCode = "S3";

    setState(() => _generatedID = "$schoolPrefix/$year/$classCode/XXX");
  }

  void _validatePassword() {
    String p = _parentPasswordController.text;
    String c = _parentConfirmPasswordController.text;
    setState(() {
      _pwdHasMinLength = p.length >= 6;
      _pwdHasNumber = p.contains(RegExp(r'[0-9]'));
      _pwdMatch = p.isNotEmpty && p == c;
    });
  }

  void _onParentLoginChanged(String val) {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), _checkExistingParent);
  }

  Future<void> _checkExistingParent() async {
    if (!mounted || _schoolId.isEmpty) return;
    String exactLoginId = _parentEmailController.text.trim().toLowerCase();
    String rawLoginPhone = _loginPhoneController.text.trim();
    String searchPhone = _usePhoneAsLogin
        ? rawLoginPhone
        : _parentPhoneController.text.trim();

    if (_usePhoneAsLogin && rawLoginPhone.length < 10) {
      setState(() => _isExistingParentFound = false);
      return;
    }
    if (!_usePhoneAsLogin &&
        (exactLoginId.isEmpty || !exactLoginId.contains('@'))) {
      setState(() => _isExistingParentFound = false);
      return;
    }

    try {
      // Searches every school on Trideta by login ID (server-side).
      final match = await _findParent(
        email: _usePhoneAsLogin ? '' : exactLoginId,
        phone: _usePhoneAsLogin ? searchPhone : '',
      );
      if (!mounted) return;
      if (match != null && match['staff'] == true) {
        setState(() => _isExistingParentFound = false);
        if (_lastStaffWarnedEmail != exactLoginId) {
          _lastStaffWarnedEmail = exactLoginId;
          showAuthErrorDialog(_staffEmailMessage);
        }
        return;
      }
      if (match != null && match['found'] == true) {
        setState(() {
          // No password needed only when the parent can already sign in.
          _isExistingParentFound = match['account_exists'] == true;
          _parentNameController.text = match['parent_name']?.toString() ?? '';
          _nameFromLookup = true;
        });
        return;
      }
      setState(() {
        _isExistingParentFound = false;
        if (_nameFromLookup) _parentNameController.clear();
        _nameFromLookup = false;
      });
    } catch (e) {
      debugPrint("Live check error: $e");
    }
  }

  // Parent lookup across ALL schools (find_parent_for_admission). Returns
  // {staff, found, parent_name, login_id, account_exists, sibling_name};
  // sibling_name is only set for a sibling in this school. Null on failure.
  Future<Map<String, dynamic>?> _findParent({
    required String email,
    required String phone,
  }) async {
    try {
      final res = await _supabase.rpc(
        'find_parent_for_admission',
        params: {'p_email': email, 'p_phone': phone},
      );
      if (res is Map) return Map<String, dynamic>.from(res);
    } catch (e) {
      debugPrint("Parent lookup error: $e");
    }
    return null;
  }

  // 🚨 NEW LOGIC: Hybrid Pipeline (Offline Native + Cloud Web) + Pro Editor
  // 🚨 NEW LOGIC: Unified Cloud Pipeline (Bypasses Local Security Locks)
  Future<void> _pickImage() async {
    setState(() => isInteractingWithSystem = true);

    try {
      final XFile? image = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 70,
        maxWidth: 1000,
        maxHeight: 1000,
      );

      if (image != null) {
        final bytes = await image.readAsBytes();
        if (!mounted) return;

        Uint8List imageToEdit =
            bytes; // Defaults to the original image in case of failure

        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (_) =>
              const Center(child: TridetaLoader(color: Colors.white)),
        );

        try {
          // ==========================================
          // ☁️ UNIFIED CLOUD API (Works seamlessly on Mobile & Web)
          // ==========================================
          // Through the remove-background Edge Function (the key is a server secret).
          final transparentBytes = await removePhotoBackground(bytes);

          if (transparentBytes != null) {

            // ==========================================
            // 🎨 BAKE IN THE TRIDETA BLUE BACKGROUND
            // ==========================================
            final codec = await ui.instantiateImageCodec(transparentBytes);
            final frame = await codec.getNextFrame();
            final ui.Image aiImage = frame.image;

            final ui.PictureRecorder recorder = ui.PictureRecorder();
            final ui.Canvas canvas = ui.Canvas(recorder);

            final ui.Paint paint = ui.Paint()
              ..color = Theme.of(context).primaryColor;
            final Rect rect = Rect.fromLTWH(
              0,
              0,
              aiImage.width.toDouble(),
              aiImage.height.toDouble(),
            );
            canvas.drawRect(rect, paint);

            canvas.drawImage(aiImage, Offset.zero, ui.Paint());

            final ui.Picture picture = recorder.endRecording();
            final ui.Image mergedImage = await picture.toImage(
              aiImage.width,
              aiImage.height,
            );
            final ByteData? byteData = await mergedImage.toByteData(
              format: ui.ImageByteFormat.png,
            );

            imageToEdit = byteData!.buffer
                .asUint8List(); // Overwrite with the blue background version
          } else {
            debugPrint("Background removal unavailable; keeping the original photo.");
          }
        } catch (error) {
          debugPrint("Background Removal Skipped (Network Error): $error");
        }

        if (mounted) Navigator.pop(context); // Close the AI loader

        // --- STEP 2: POLISH WITH EDITOR ---
        bool hasPopped =
            false; // 🚨 MAGIC FLAG: Guarantees only ONE pop happens

        final Uint8List? editedBytes = await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (editorContext) => ProImageEditor.memory(
              imageToEdit,
              callbacks: ProImageEditorCallbacks(
                onImageEditingComplete: (Uint8List result) async {
                  // If we haven't popped yet, do it now and lock the flag
                  if (!hasPopped) {
                    hasPopped = true;
                    Navigator.pop(editorContext, result);
                  }
                },
                onCloseEditor: (mode) {
                  // If the checkmark already triggered a pop, this ignores the second attempt!
                  if (!hasPopped) {
                    hasPopped = true;
                    Navigator.pop(editorContext, null);
                  }
                },
              ),
            ),
          ),
        );

        // --- STEP 3: SAVE FINAL PASSPORT ---
        if (editedBytes != null) {
          if (editedBytes.lengthInBytes > 500 * 1024) {
            if (mounted) setState(() => isInteractingWithSystem = false);
            showAuthErrorDialog(
              "Image is too large. Please choose a simpler photo.",
            );
            return;
          }
          setState(() {
            _pickedFile = image;
            _webImage = editedBytes;
          });
        }
      }
    } catch (e) {
      debugPrint("Image Picker Error: $e");
    } finally {
      if (mounted) setState(() => isInteractingWithSystem = false);
    }
  }

  Future<void> _registerStudent() async {
    if (!_formKey.currentState!.validate() || _pickedFile == null) {
      if (_pickedFile == null) {
        showAuthErrorDialog(
          "Passport photo is missing.\n\nPlease scroll up and tap the camera icon to upload a photo of the student.",
        );
      }
      return;
    }

    String exactLoginId = _parentEmailController.text.trim().toLowerCase();
    String rawLoginPhone = _loginPhoneController.text.trim();
    String pwd = _parentPasswordController.text;

    if (_usePhoneAsLogin) {
      if (rawLoginPhone.isEmpty) {
        showAuthErrorDialog("Please enter a phone number for login.");
        return;
      }
      String cleanPhone = rawLoginPhone.replaceAll(' ', '');
      if (cleanPhone.startsWith('0')) {
        cleanPhone = '+234${cleanPhone.substring(1)}';
      } else if (!cleanPhone.startsWith('+')) {
        cleanPhone = '+234$cleanPhone';
      }
      exactLoginId = "$cleanPhone@trideta.com";
    }

    setState(() => _isLoading = true);
    try {
      String searchPhone = _usePhoneAsLogin
          ? rawLoginPhone
          : _parentPhoneController.text.trim();

      // Same parent anywhere on Trideta, matched by login ID.
      final match = await _findParent(
        email: _usePhoneAsLogin ? '' : exactLoginId,
        phone: _usePhoneAsLogin ? rawLoginPhone : '',
      );
      if (match == null) {
        setState(() => _isLoading = false);
        showAuthErrorDialog(
          "Could not check the parent's account.\n\nPlease check your internet connection and try again.",
        );
        return;
      }
      if (match['staff'] == true) {
        setState(() => _isLoading = false);
        showAuthErrorDialog(_staffEmailMessage);
        return;
      }

      bool isExistingParent = match['found'] == true;
      String? siblingName = match['sibling_name']?.toString();
      bool accountAlreadyCreated = match['account_exists'] == true;
      String oldParentEmail = match['login_id']?.toString() ?? '';

      // Older parents in THIS school who signed up with an email and the same
      // phone: found here and moved to the phone login below.
      if (!isExistingParent && _usePhoneAsLogin) {
        final List legacy = await _supabase
            .from('students')
            .select('parent_account_created, first_name, parent_email')
            .eq('school_id', _schoolId)
            .eq('parent_phone', rawLoginPhone)
            .limit(1);
        if (legacy.isNotEmpty) {
          isExistingParent = true;
          siblingName = legacy[0]['first_name']?.toString();
          accountAlreadyCreated = legacy[0]['parent_account_created'] ?? false;
          oldParentEmail = legacy[0]['parent_email']?.toString() ?? '';
        }
      }

      String finalLoginIdToSave = exactLoginId;

      if (isExistingParent) {
        setState(() => _isLoading = false);

        if (_usePhoneAsLogin &&
            oldParentEmail.isNotEmpty &&
            !oldParentEmail.contains('@trideta.com')) {
          try {
            final response = await _supabase.functions.invoke(
              'migrate-parent-email',
              body: {'oldEmail': oldParentEmail, 'newEmail': exactLoginId},
            );
            if (response.data != null && response.data['error'] != null) {
              setState(() => _isLoading = false);
              showAuthErrorDialog(
                "Migration Failed: ${response.data['error']}",
              );
              return;
            }
          } catch (e) {
            setState(() => _isLoading = false);
            showAuthErrorDialog(
              "Migration Error.\n\nCould not migrate existing email account to phone number.",
            );
            return;
          }
        }

        bool proceed = await showTConfirm(
          context,
          icon: Icons.family_restroom_rounded,
          title: "Sibling found",
          message:
              "We found a parent account with this ${_usePhoneAsLogin ? 'phone number' : 'email address'} ${siblingName != null && siblingName.isNotEmpty ? '(child: $siblingName)' : '(their child is at another school on Trideta)'}.\n\nLink this new student to the same parent account? The parent will see all their children in one app.",
          confirmLabel: "Link sibling",
        );

        if (!proceed) {
          setState(() => _isLoading = false);
          return;
        }

        setState(() => _isLoading = true);
        if (!accountAlreadyCreated) {
          try {
            await _supabase.functions.invoke(
              'create-parent-account',
              body: {
                'email': _usePhoneAsLogin ? '' : exactLoginId,
                'password': pwd,
                'phone': _usePhoneAsLogin
                    ? rawLoginPhone
                    : _parentPhoneController.text.trim(),
                'studentName': _firstNameController.text.trim(),
                'usePhoneForLogin': _usePhoneAsLogin,
              },
            );
            accountAlreadyCreated = true;
          } catch (e) {
            if (e.toString().contains("already exists")) {
              accountAlreadyCreated = true;
            } else {
              setState(() => _isLoading = false);
              showAuthErrorDialog(_friendlyFunctionError(e, "Auth Link Error"));
              return;
            }
          }
        } else {
          finalLoginIdToSave = oldParentEmail.isNotEmpty
              ? oldParentEmail
              : exactLoginId;
        }
      } else {
        if (!_usePhoneAsLogin && await _isStaffEmail(exactLoginId)) {
          setState(() => _isLoading = false);
          showAuthErrorDialog(_staffEmailMessage);
          return;
        }
        try {
          await _supabase.functions.invoke(
            'create-parent-account',
            body: {
              'email': _usePhoneAsLogin ? '' : exactLoginId,
              'password': pwd,
              'phone': _usePhoneAsLogin
                  ? rawLoginPhone
                  : _parentPhoneController.text.trim(),
              'studentName': _firstNameController.text.trim(),
              'usePhoneForLogin': _usePhoneAsLogin,
            },
          );
          accountAlreadyCreated = true;
          finalLoginIdToSave = exactLoginId;
        } catch (e) {
          if (e.toString().contains("already exists")) {
            setState(() => _isLoading = false);
            showAuthErrorDialog(
              "Account Collision.\n\nThis exact login already exists.",
            );
            return;
          }
          setState(() => _isLoading = false);
          showAuthErrorDialog(_friendlyFunctionError(e, "Auth Creation Error"));
          return;
        }
      }

      String finalID = _generatedID.replaceAll(
        'XXX',
        DateTime.now().millisecondsSinceEpoch.toString().substring(9),
      );
      final fileExt = _pickedFile!.name.split('.').last;
      final fileName = '$_schoolId/${finalID.replaceAll('/', '_')}.$fileExt';

      String passportUrl = await PhotoStore.upload(
        bytes: _webImage!,
        kind: PhotoStore.kindStudent,
        schoolId: _schoolId.toString(),
        legacyPath: fileName,
      );

      await _supabase.from('students').insert({
        'school_id': _schoolId,
        'first_name': _firstNameController.text.trim(),
        'middle_name': _middleNameController.text.trim(),
        'last_name': _lastNameController.text.trim(),
        'admission_no': finalID,
        'class_id': _classNameToIdMap[_selectedClass],
        'class_level': _selectedClass,
        'department': _selectedDepartment,
        'gender': _selectedGender,
        'dob': _dobController.text.trim(),
        'passport_url': passportUrl,
        'parent_name': _parentNameController.text.trim(),
        'parent_email': finalLoginIdToSave,
        'parent_phone': searchPhone,
        'address': _addressController.text.trim(),
        'category': _studentCategory,
        'session_admitted': _resolvedSession,
        'parent_account_created': accountAlreadyCreated,
      });

      if (mounted) {
        showSuccessDialog(
          "Admission Successful",
          "Student $finalID has been registered${isExistingParent ? ' and linked as a sibling' : ''}.",
        );
        _clearForm();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog(
          "Failed to admit student.\n\nPlease check your internet connection.",
        );
      }
    }
  }

  void _clearForm() {
    setState(() {
      _firstNameController.clear();
      _middleNameController.clear();
      _lastNameController.clear();
      _dobController.clear();
      _parentNameController.clear();
      _parentEmailController.clear();
      _loginPhoneController.clear();
      _parentPhoneController.clear();
      _addressController.clear();
      _parentPasswordController.clear();
      _parentConfirmPasswordController.clear();
      _pickedFile = null;
      _webImage = null;
      _isExistingParentFound = false;
      _nameFromLookup = false;
      _pwdHasMinLength = false;
      _pwdHasNumber = false;
      _pwdMatch = false;
      _isLoading = false;
      _selectedAdmissionYear = null; // 🚨 Resets the year to avoid lock-in
      _updateSmartID();
    });
  }

  // ===========================================================================
  // 🚨 MODULAR UI COMPOSITION
  // ===========================================================================
  @override
  Widget build(BuildContext context) {
    if (_isLoading && _activeClasses.isEmpty) {
      return const TLoading(title: "Admit student");
    }
    if (!_hasClasses) {
      return TPage(
        title: "Admit student",
        children: [
          TEmpty(
            icon: Icons.class_rounded,
            title: "Set up classes first",
            message: "Add your classes in School Configuration before admitting students.",
            action: TButton(
              "Open setup",
              expand: false,
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const SchoolConfigurationScreen()),
              ).then((_) {
                setState(() => _isLoading = true);
                _fetchSchoolConfig();
              }),
            ),
          ),
        ],
      );
    }

    final bool isDark = TD.dark(context);
    final Color primaryColor = TD.ink(isDark);
    final Color cardColor = TD.card(isDark);
    final Color textColor = TD.ink(isDark);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 6),
              child: THeader(title: "Admit student"),
            ),
            Expanded(
              child: Form(
                key: _formKey,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                  children: [
                    TMaxWidth(
                      maxWidth: 680,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AdmissionHeaderWidget(
                            webImage: _webImage,
                            onPickImage: _pickImage,
                            generatedID: _generatedID,
                            primaryColor: primaryColor,
                            isDark: isDark,
                            textColor: textColor,
                          ),
                          AcademicSetupWidget(
                            activeClasses: _activeClasses,
                            selectedClass: _selectedClass,
                            resolvedSession: _resolvedSession,
                            resolvedTerm: _resolvedTerm,
                            selectedDepartment: _selectedDepartment,
                            studentCategory: _studentCategory,
                            selectedAdmissionYear: _selectedAdmissionYear,
                            onAdmissionYearChanged: (v) {
                              setState(() => _selectedAdmissionYear = v);
                              _updateSmartID();
                            },
                            primaryColor: primaryColor,
                            isDark: isDark,
                            cardColor: cardColor,
                            onClassChanged: _resolveSessionForClass,
                            onDepartmentChanged: (v) => setState(() => _selectedDepartment = v),
                            onCategoryChanged: (v) => setState(() => _studentCategory = v),
                          ),
                          StudentBiodataWidget(
                            firstNameController: _firstNameController,
                            middleNameController: _middleNameController,
                            lastNameController: _lastNameController,
                            dobController: _dobController,
                            selectedGender: _selectedGender,
                            onGenderChanged: (v) => setState(() => _selectedGender = v),
                            onDateTap: () async {
                              final DateTime? picked = await showDatePicker(
                                context: context,
                                initialDate: DateTime.now().subtract(const Duration(days: 365 * 3)),
                                firstDate: DateTime(1990),
                                lastDate: DateTime.now(),
                              );
                              if (picked != null) {
                                setState(
                                  () => _dobController.text =
                                      "${picked.day.toString().padLeft(2, '0')}/${picked.month.toString().padLeft(2, '0')}/${picked.year}",
                                );
                              }
                            },
                            primaryColor: primaryColor,
                            isDark: isDark,
                            cardColor: cardColor,
                          ),
                          ParentRoutingWidget(
                            usePhoneAsLogin: _usePhoneAsLogin,
                            onLoginMethodChanged: (v) => setState(() {
                              _usePhoneAsLogin = v;
                              if (v) {
                                _parentEmailController.clear();
                              } else {
                                _loginPhoneController.clear();
                              }
                            }),
                            isExistingParentFound: _isExistingParentFound,
                            parentNameController: _parentNameController,
                            parentEmailController: _parentEmailController,
                            loginPhoneController: _loginPhoneController,
                            parentPhoneController: _parentPhoneController,
                            addressController: _addressController,
                            parentPasswordController: _parentPasswordController,
                            parentConfirmPasswordController: _parentConfirmPasswordController,
                            isObscure1: _isObscure1,
                            isObscure2: _isObscure2,
                            onObscure1Changed: (v) => setState(() => _isObscure1 = v),
                            onObscure2Changed: (v) => setState(() => _isObscure2 = v),
                            pwdHasMinLength: _pwdHasMinLength,
                            pwdHasNumber: _pwdHasNumber,
                            pwdMatch: _pwdMatch,
                            onParentLoginChanged: _onParentLoginChanged,
                            primaryColor: primaryColor,
                            isDark: isDark,
                            cardColor: cardColor,
                            textColor: textColor,
                          ),
                          const SizedBox(height: 28),
                          TButton(
                            _isLoading ? "Saving…" : "Admit student",
                            icon: Icons.check_circle_rounded,
                            loading: _isLoading,
                            onPressed: _isLoading ? null : _registerStudent,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
