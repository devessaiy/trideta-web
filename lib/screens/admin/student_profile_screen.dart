import 'dart:convert';
import 'package:trideta_v2/utils/fetch_all.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart' show PdfColors, PdfPageFormat;
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:pro_image_editor/pro_image_editor.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/screens/admin/components/student_profile/parent_security_dialogs.dart';
import 'package:trideta_v2/screens/admin/components/student_profile/profile_academic_tab.dart';
import 'package:trideta_v2/screens/admin/components/student_profile/profile_edit_form.dart';
import 'package:trideta_v2/screens/admin/components/student_profile/profile_hero_header.dart';
import 'package:trideta_v2/screens/admin/components/student_profile/profile_records_tab.dart';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/utils/student_finance.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/utils/lock_gate.dart';
import 'package:trideta_v2/screens/admin/record_payment_screen.dart';
import 'package:url_launcher/url_launcher.dart';

class StudentProfileScreen extends StatefulWidget {
  final String name;
  final String id;
  final String studentClass;
  final String? imagePath;
  final String? parentPhone;
  final String? parentEmail;

  const StudentProfileScreen({
    super.key,
    required this.name,
    required this.id,
    required this.studentClass,
    this.imagePath,
    this.parentPhone,
    this.parentEmail,
  });

  @override
  State<StudentProfileScreen> createState() => _StudentProfileScreenState();
}

class _StudentProfileScreenState extends State<StudentProfileScreen>
    with SingleTickerProviderStateMixin, AuthErrorHandler {
  final _supabase = Supabase.instance.client;
  late TabController _tabController;

  bool _isCheckingStatus = true;
  String? _admissionNo;
  String? _schoolId;
  String? _classId;
  String? _classLevel;

  String? _dbParentEmail;
  String? _dbParentPhone;

  String _currentSession = "";
  String _currentTerm = "1st Term";
  double _walletBalance = 0.0;
  double _outstandingDebt = 0.0;
  double _pastArrears =
      0.0; // debt carried from earlier terms (negative wallet)
  double _thisTermOwed =
      0.0; // still owed on this term's fees, after any credit

  bool _isFetchingAcademics = true;
  String _attendancePercentage = "N/A";
  String _gradeAverage = "N/A";
  List<Map<String, dynamic>> _subjectGrades = [];

  bool _isGeneratingRecord = false;
  List<Map<String, dynamic>> _siblings = [];

  bool _isEditing = false;
  bool _isSaving = false;
  // ignore: unused_field
  bool _isInteractingWithSystem = false;

  final _firstNameController = TextEditingController();
  final _middleNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _dobController = TextEditingController();
  final _addressController = TextEditingController();

  String _selectedGender = "Male";
  String _selectedDepartment = "General";
  String _studentCategory = "Regular";

  String _currentNameDisplay = "";
  String? _currentImagePath;

  XFile? _pickedFile;
  Uint8List? _webImage;
  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _checkAccountStatus();
  }

  String _standardizeClass(String val) {
    String v = val.replaceAll(' ', '').toLowerCase();
    v = v
        .replaceAll('one', '1')
        .replaceAll('two', '2')
        .replaceAll('three', '3');
    v = v
        .replaceAll('four', '4')
        .replaceAll('five', '5')
        .replaceAll('six', '6');
    v = v
        .replaceAll('seven', '7')
        .replaceAll('eight', '8')
        .replaceAll('nine', '9');
    return v;
  }

  bool _doesItApply(
    dynamic columnData,
    String studentData, {
    bool isCategory = false,
  }) {
    String cleanStudentData = isCategory
        ? studentData.replaceAll(' ', '').toLowerCase()
        : _standardizeClass(studentData);
    if (isCategory &&
        (cleanStudentData.isEmpty || cleanStudentData == 'notfound')) {
      cleanStudentData = 'regular';
    }
    if (cleanStudentData.isEmpty || cleanStudentData == 'notfound') {
      return false;
    }
    if (columnData == null) return true;

    if (columnData is String && columnData.startsWith('[')) {
      try {
        List<dynamic> parsedList = jsonDecode(columnData);
        if (parsedList.isEmpty) return true;
        for (var item in parsedList) {
          String cleanItem = isCategory
              ? item.toString().replaceAll(' ', '').toLowerCase()
              : _standardizeClass(item.toString());
          if (cleanItem == 'all' || cleanItem == cleanStudentData) return true;
        }
        return false;
      } catch (e) {
        // Fallback
      }
    }

    String colStr = isCategory
        ? columnData.toString().replaceAll(' ', '').toLowerCase()
        : _standardizeClass(columnData.toString());
    if (colStr.isEmpty ||
        colStr == 'all' ||
        colStr == '[]' ||
        colStr == '["all"]') {
      return true;
    }
    return colStr.contains(cleanStudentData);
  }

  Future<void> _checkAccountStatus() async {
    try {
      final data = await _supabase
          .from('students')
          .select(
            'school_id, class_id, class_level, parent_account_created, admission_no, parent_email, parent_phone, first_name, middle_name, last_name, passport_url, dob, gender, department, category, address, wallet_balance, schools(current_session, current_term)',
          )
          .eq('id', widget.id)
          .single();

      if (mounted) {
        setState(() {
          _schoolId = data['school_id'];
          _classId = data['class_id'];
          _classLevel = data['class_level']?.toString();
          _admissionNo = data['admission_no']?.toString();
          _dbParentEmail = data['parent_email']?.toString();
          _dbParentPhone = data['parent_phone']?.toString();
          _firstNameController.text = data['first_name'] ?? '';
          _middleNameController.text = data['middle_name'] ?? '';
          _lastNameController.text = data['last_name'] ?? '';
          _dobController.text = data['dob'] ?? '';
          _addressController.text = data['address'] ?? '';
          _selectedGender = data['gender'] ?? 'Male';
          _selectedDepartment = data['department'] ?? 'General';
          _studentCategory = data['category'] ?? 'Regular';
          _walletBalance = (data['wallet_balance'] ?? 0).toDouble();
          _currentNameDisplay = widget.name;
          _currentImagePath = widget.imagePath ?? data['passport_url'];

          if (data['schools'] != null) {
            _currentSession = data['schools']['current_session'] ?? "";
            _currentTerm = data['schools']['current_term'] ?? "1st Term";
          }

          _isCheckingStatus = false;
        });
      }

      await Future.wait([
        _fetchAcademicData(),
        _fetchFinancialData(),
        _fetchSiblings(),
      ]);
    } catch (e) {
      if (mounted) setState(() => _isCheckingStatus = false);
    }
  }

  Future<void> _fetchFinancialData() async {
    try {
      // Same calculation the receipts use: past terms (negative wallet) plus
      // what is still owed on this term's fees. "Past Arrears" payments are
      // not counted as payments towards this term's fees.
      final fin = await StudentFinanceCalculator.forStudent(
        _supabase,
        widget.id,
      );
      if (mounted) {
        setState(() {
          _pastArrears = fin.pastArrears;
          _thisTermOwed = fin.thisTermOwed;
          _outstandingDebt = fin.totalOwed;
        });
      }
    } catch (e) {
      debugPrint("Finance Error: $e");
    }
  }

  Future<void> _fetchAcademicData() async {
    if (_schoolId == null || _currentSession.isEmpty) return;
    try {
      // School days = days attendance was taken for this student's class (the
      // parent app counts the same way), read page by page.
      final schoolAttRes = await fetchAllRows(() {
        var q = _supabase
            .from('attendance')
            .select('date')
            .eq('school_id', _schoolId!)
            .eq('academic_session', _currentSession)
            .eq('term', _currentTerm);
        if ((_classLevel ?? '').isNotEmpty) {
          q = q.eq('class_level', _classLevel!);
        }
        return q;
      });

      int totalSchoolDays = schoolAttRes
          .map((r) => r['date'].toString())
          .toSet()
          .length;

      final stuAttRes = await _supabase
          .from('attendance')
          .select('status')
          .eq('student_id', widget.id)
          .eq('academic_session', _currentSession)
          .eq('term', _currentTerm);

      int presentCount = stuAttRes
          .where((r) => r['status'] == 'Punctual' || r['status'] == 'Late')
          .length;

      if (totalSchoolDays > 0) {
        _attendancePercentage =
            "${((presentCount / totalSchoolDays) * 100).toStringAsFixed(1)}% ($presentCount/$totalSchoolDays Days)";
      } else {
        _attendancePercentage = "No Class Records";
      }

      final scoresRes = await _supabase
          .from('exam_scores')
          .select('subject_name, total_score, grade')
          .eq('student_id', widget.id)
          .eq('academic_session', _currentSession)
          .eq('term', _currentTerm);

      if (scoresRes.isNotEmpty) {
        double totalSum = 0;
        List<Map<String, dynamic>> parsedGrades = [];
        for (var score in scoresRes) {
          double tot = (score['total_score'] as num?)?.toDouble() ?? 0.0;
          totalSum += tot;
          parsedGrades.add({
            'subject': score['subject_name'].toString(),
            'score': tot.toStringAsFixed(0),
            'grade': score['grade'].toString(),
          });
        }
        _gradeAverage = "${(totalSum / scoresRes.length).toStringAsFixed(1)}%";
        parsedGrades.sort((a, b) => a['subject'].compareTo(b['subject']));
        _subjectGrades = parsedGrades;
      }
      if (mounted) setState(() => _isFetchingAcademics = false);
    } catch (e) {
      if (mounted) setState(() => _isFetchingAcademics = false);
    }
  }

  void _showImagePreview(String imageUrl) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: EdgeInsets.zero,
        child: Stack(
          alignment: Alignment.center,
          children: [
            InteractiveViewer(
              child: Image(image: PhotoStore.image(imageUrl),
                fit: BoxFit.contain,
                width: double.infinity,
                height: double.infinity,
              ),
            ),
            Positioned(
              top: 40,
              left: 20,
              child: TRoundButton(
                icon: Icons.arrow_back_rounded,
                background: Colors.white24,
                color: Colors.white,
                tooltip: "Back",
                onTap: () => Navigator.pop(ctx),
              ),
            ),
            Positioned(
              bottom: 40,
              child: Column(
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white24,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () async {
                      final Uri url = Uri.parse(imageUrl);
                      if (await canLaunchUrl(url)) {
                        await launchUrl(
                          url,
                          mode: LaunchMode.externalApplication,
                        );
                      }
                    },
                    icon: const Icon(Icons.download_rounded),
                    label: const Text("Save to device"),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                    ),
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await _pickImage();
                      if (_pickedFile != null) {
                        await _saveQuickPhotoChange();
                      }
                    },
                    icon: const Icon(Icons.edit_rounded),
                    label: const Text("Change photo"),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickImage() async {
    setState(() => _isInteractingWithSystem = true);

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

        Uint8List imageToEdit = bytes;

        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (_) =>
              const Center(child: TridetaLoader(color: Colors.white)),
        );

        try {
          final request = http.MultipartRequest(
            'POST',
            Uri.parse('https://api.remove.bg/v1.0/removebg'),
          );

          request.headers['X-Api-Key'] = 'xDZscf4d861ip44UcfKRuaYN';
          request.files.add(
            http.MultipartFile.fromBytes(
              'image_file',
              bytes,
              filename: 'upload.jpg',
            ),
          );

          final response = await request.send();

          if (response.statusCode == 200) {
            final transparentBytes = await response.stream.toBytes();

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

            imageToEdit = byteData!.buffer.asUint8List();
          } else {
            debugPrint("Cloud API Failed. Status: ${response.statusCode}");
          }
        } catch (error) {
          debugPrint("Background Removal Skipped (Network Error): $error");
        }

        if (mounted) Navigator.pop(context);

        bool hasPopped = false;

        final Uint8List? editedBytes = await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (editorContext) => ProImageEditor.memory(
              imageToEdit,
              callbacks: ProImageEditorCallbacks(
                onImageEditingComplete: (Uint8List result) async {
                  if (!hasPopped) {
                    hasPopped = true;
                    Navigator.pop(editorContext, result);
                  }
                },
                onCloseEditor: (mode) {
                  if (!hasPopped) {
                    hasPopped = true;
                    Navigator.pop(editorContext, null);
                  }
                },
              ),
            ),
          ),
        );

        if (editedBytes != null) {
          if (editedBytes.lengthInBytes > 500 * 1024) {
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
      if (mounted) setState(() => _isInteractingWithSystem = false);
    }
  }

  Future<void> _saveQuickPhotoChange() async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: TridetaLoader(color: Colors.white)),
    );
    try {
      if (_pickedFile != null && _webImage != null && _schoolId != null) {
        final fileExt = _pickedFile!.name.split('.').last;
        final fileName =
            '$_schoolId/${widget.id}_update_${DateTime.now().millisecondsSinceEpoch}.$fileExt';
        String newPassportUrl = await PhotoStore.upload(
          bytes: _webImage!,
          kind: PhotoStore.kindStudent,
          schoolId: _schoolId.toString(),
          legacyPath: fileName,
          legacyUpsert: true,
        );

        await _supabase
            .from('students')
            .update({'passport_url': newPassportUrl})
            .eq('id', widget.id);

        if (mounted) {
          setState(() {
            _currentImagePath = newPassportUrl;
          });
          Navigator.pop(context);
          showSuccessDialog(
            "Photo Updated",
            "Student profile picture has been successfully updated.",
          );
        }
      } else {
        if (mounted) Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        showAuthErrorDialog("Failed to update photo: $e");
      }
    }
  }

  Future<void> _saveProfileChanges() async {
    if (_firstNameController.text.trim().isEmpty ||
        _lastNameController.text.trim().isEmpty) {
      showAuthErrorDialog("First Name and Surname cannot be empty.");
      return;
    }
    setState(() => _isSaving = true);
    try {
      String? newPassportUrl = _currentImagePath;
      if (_pickedFile != null && _webImage != null && _schoolId != null) {
        final fileExt = _pickedFile!.name.split('.').last;
        final fileName =
            '$_schoolId/${widget.id}_update_${DateTime.now().millisecondsSinceEpoch}.$fileExt';
        newPassportUrl = await PhotoStore.upload(
          bytes: _webImage!,
          kind: PhotoStore.kindStudent,
          schoolId: _schoolId.toString(),
          legacyPath: fileName,
          legacyUpsert: true,
        );
      }
      await _supabase
          .from('students')
          .update({
            'first_name': _firstNameController.text.trim(),
            'middle_name': _middleNameController.text.trim(),
            'last_name': _lastNameController.text.trim(),
            'dob': _dobController.text.trim(),
            'gender': _selectedGender,
            'department': _selectedDepartment,
            'category': _studentCategory,
            'address': _addressController.text.trim(),
            'passport_url': newPassportUrl,
          })
          .eq('id', widget.id);
      String updatedName =
          "${_firstNameController.text.trim()} ${_middleNameController.text.trim()} ${_lastNameController.text.trim()}"
              .replaceAll('  ', ' ')
              .trim();
      if (mounted) {
        setState(() {
          _currentNameDisplay = updatedName;
          _currentImagePath = newPassportUrl;
          _isEditing = false;
        });
        showSuccessDialog(
          "Profile Updated",
          "Student biodata has been successfully updated.",
        );
      }
    } catch (e) {
      if (mounted) showAuthErrorDialog("Failed to update profile: $e");
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _generateComprehensiveRecord() async {
    setState(() => _isGeneratingRecord = true);
    try {
      final schoolData = await _supabase
          .from('schools')
          .select('name, address, logo_url')
          .eq('id', _schoolId!)
          .single();

      final termResults = await _supabase
          .from('term_results')
          .select()
          .eq('student_id', widget.id)
          .order('academic_session', ascending: false);

      pw.ImageProvider? logoProvider;
      if (schoolData['logo_url'] != null) {
        try {
          logoProvider = await PhotoStore.pdfImage(schoolData['logo_url']);
        } catch (_) {}
      }

      pw.ImageProvider? studentPhotoProvider;
      if (widget.imagePath != null && PhotoStore.isUsable(widget.imagePath!)) {
        try {
          studentPhotoProvider = await PhotoStore.pdfImage(widget.imagePath!);
        } catch (_) {}
      }

      final pdf = pw.Document();
      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(32),
          build: (pw.Context context) => [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                if (logoProvider != null)
                  pw.Container(
                    width: 60,
                    height: 60,
                    child: pw.Image(logoProvider, fit: pw.BoxFit.contain),
                  )
                else
                  pw.SizedBox(width: 60, height: 60),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      pw.Text(
                        (schoolData['name'] ?? 'School').toUpperCase(),
                        style: pw.TextStyle(
                          fontSize: 20,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.blue900,
                        ),
                        textAlign: pw.TextAlign.center,
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        schoolData['address'] ?? '',
                        style: pw.TextStyle(
                          fontSize: 10,
                          color: PdfColors.grey700,
                        ),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(width: 60),
              ],
            ),
            pw.SizedBox(height: 15),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.symmetric(vertical: 8),
              decoration: pw.BoxDecoration(
                color: PdfColors.blue800,
                borderRadius: pw.BorderRadius.circular(5),
              ),
              child: pw.Text(
                "COMPREHENSIVE STUDENT DOSSIER",
                style: pw.TextStyle(
                  color: PdfColors.white,
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 14,
                ),
                textAlign: pw.TextAlign.center,
              ),
            ),
            pw.SizedBox(height: 20),
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400),
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Row(
                children: [
                  if (studentPhotoProvider != null)
                    pw.Container(
                      width: 50,
                      height: 50,
                      margin: const pw.EdgeInsets.only(right: 15),
                      decoration: pw.BoxDecoration(
                        border: pw.Border.all(color: PdfColors.grey400),
                        image: pw.DecorationImage(
                          image: studentPhotoProvider,
                          fit: pw.BoxFit.cover,
                        ),
                      ),
                    )
                  else
                    pw.Container(
                      width: 50,
                      height: 50,
                      margin: const pw.EdgeInsets.only(right: 15),
                      color: PdfColors.grey200,
                    ),
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          "Name: ${widget.name.toUpperCase()}",
                          style: pw.TextStyle(
                            fontSize: 12,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          "Admission No: ${_admissionNo ?? 'N/A'}",
                          style: pw.TextStyle(fontSize: 11),
                        ),
                        pw.Text(
                          "Class: ${widget.studentClass}",
                          style: pw.TextStyle(fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 25),
            pw.Text(
              "ACADEMIC HISTORY",
              style: pw.TextStyle(
                fontSize: 12,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.blue800,
              ),
            ),
            pw.SizedBox(height: 8),
            if (termResults.isEmpty)
              pw.Text(
                "No term results recorded yet.",
                style: pw.TextStyle(fontSize: 10, color: PdfColors.grey),
              )
            else
              pw.TableHelper.fromTextArray(
                headers: [
                  'Session',
                  'Term',
                  'Class',
                  'Average Score',
                  'Position',
                ],
                data: termResults
                    .map(
                      (r) => [
                        r['academic_session'] ?? '',
                        r['term'] ?? '',
                        r['class_level'] ?? '',
                        "${r['average_score'] ?? 0}%",
                        "${r['position'] ?? '-'}${r['position_suffix'] ?? ''}",
                      ],
                    )
                    .toList(),
                headerStyle: pw.TextStyle(
                  color: PdfColors.white,
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 10,
                ),
                headerDecoration: const pw.BoxDecoration(
                  color: PdfColors.blueGrey600,
                ),
                cellStyle: const pw.TextStyle(fontSize: 10),
              ),
          ],
        ),
      );

      final bytes = await pdf.save();
      if (mounted) {
        setState(() => _isGeneratingRecord = false);
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => Scaffold(
              body: SafeArea(
                child: Column(
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 8, 20, 6),
                      child: THeader(title: "Student dossier"),
                    ),
                    Expanded(
                      child: PdfPreview(
                        build: (format) => bytes,
                        pdfFileName: "${widget.name.replaceAll(' ', '_')}_Dossier.pdf",
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isGeneratingRecord = false);
        showAuthErrorDialog("Error generating dossier: $e");
      }
    }
  }

  void _handleSecurityTap(Color primaryColor) {
    if (_dbParentEmail == null || _dbParentEmail!.isEmpty) {
      showAuthErrorDialog("Error: Missing login credentials in database.");
      return;
    }
    ParentSecurityDialogs.showCredentialPopup(
      context: context,
      targetLoginId: _dbParentEmail!,
      dbParentPhone: _dbParentPhone,
      createdPassword: "******** (Hidden for security)",
      primaryColor: primaryColor,
      supabase: _supabase,
      onError: showAuthErrorDialog,
      onSuccess: showSuccessDialog,
    );
  }

  Future<void> _deleteStudent(bool deleteAuth) async {
    try {
      await _supabase.from('students').delete().eq('id', widget.id);
      bool loginKept = false;
      if (deleteAuth && _dbParentEmail != null) {
        try {
          await _supabase.functions.invoke(
            'manage-user-auth',
            body: {'action': 'delete', 'email': _dbParentEmail},
          );
        } catch (_) {
          // Refused (e.g. the parent has a child in another school) or offline.
          loginKept = true;
        }
      }
      if (mounted) {
        Navigator.pop(context);
        showSuccessDialog(
          "Student Removed",
          "${widget.name} has been deleted. Their payment receipts and "
          "results are kept for your school's records."
          "${loginKept ? " The parent's login was not removed, because it is still needed for another child or the connection failed." : ""}",
          onOkay: () => Navigator.pop(context),
        );
      }
    } catch (e) {
      showAuthErrorDialog(
        "This student could not be deleted. Please check your connection "
        "and try again. If it keeps failing, contact Trideta IT Support.",
      );
    }
  }

  // True only when this student's parent has no other child in the school.
  // A sibling means the login is still needed, so it must not be removed.
  // If the check fails, we treat it as "has a sibling" (the safe side).
  Future<bool> _parentHasNoOtherChild() async {
    final email = _dbParentEmail?.trim() ?? '';
    if (email.isEmpty) return false;
    try {
      final others = await _supabase
          .from('students')
          .select('id')
          .ilike('parent_email', email)
          .neq('id', widget.id)
          .limit(1);
      return (others as List).isEmpty;
    } catch (_) {
      return false;
    }
  }

  // 🚨 UI FIX: Security check added to require typing "CONFIRM"
  Future<void> _confirmDeletion(bool isDark) async {
    bool shouldDeleteAuth = false;
    String confirmText = "";
    final bool canRemoveParentLogin = await _parentHasNoOtherChild();
    if (!mounted) return;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => TDialog(
          icon: Icons.person_off_rounded,
          danger: true,
          title: "Delete record?",
          message:
              "Are you sure you want to delete ${widget.name}? They will be "
              "removed from all lists. Their payment receipts and results "
              "are kept for your school's records.",
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (canRemoveParentLogin)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    "Also remove parent login credentials?",
                    style: TextStyle(fontSize: 14),
                  ),
                  value: shouldDeleteAuth,
                  onChanged: (v) => setS(() => shouldDeleteAuth = v!),
                ),
              const SizedBox(height: 8),
              TextField(
                onChanged: (val) => setS(() => confirmText = val),
                textCapitalization: TextCapitalization.characters,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: "Type CONFIRM to continue",
                ),
              ),
            ],
          ),
          actions: [
            Expanded(
              child: TButton(
                "Cancel",
                secondary: true,
                height: 52,
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TButton(
                "Delete",
                danger: true,
                height: 52,
                onPressed: confirmText == "CONFIRM"
                    ? () {
                        Navigator.pop(ctx);
                        _deleteStudent(shouldDeleteAuth);
                      }
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _callParent() async {
    if (_dbParentPhone == null) return;
    final Uri url = Uri(scheme: 'tel', path: _dbParentPhone!);
    if (await canLaunchUrl(url)) await launchUrl(url);
  }


  // ---------------------------------------------------------------------------
  // Siblings and record-payment shortcuts
  // ---------------------------------------------------------------------------

  /// Other children of the same parent in this school (same parent login
  /// email, or the same parent phone number).
  Future<void> _fetchSiblings() async {
    final email = _dbParentEmail?.trim() ?? '';
    final phone = _dbParentPhone?.trim() ?? '';
    if (_schoolId == null || (email.isEmpty && phone.length < 7)) return;
    const cols = 'id, first_name, last_name, class_level, passport_url, parent_phone, parent_email';
    try {
      final found = <String, Map<String, dynamic>>{};
      if (email.isNotEmpty) {
        final safe = email
            .replaceAll(r'\', r'\\')
            .replaceAll('%', r'\%')
            .replaceAll('_', r'\_');
        final res = await _supabase
            .from('students')
            .select(cols)
            .eq('school_id', _schoolId!)
            .neq('id', widget.id)
            .ilike('parent_email', safe)
            .limit(20);
        for (final r in res) {
          found[r['id'].toString()] = Map<String, dynamic>.from(r);
        }
      }
      if (phone.length >= 7) {
        final res = await _supabase
            .from('students')
            .select(cols)
            .eq('school_id', _schoolId!)
            .neq('id', widget.id)
            .eq('parent_phone', phone)
            .limit(20);
        for (final r in res) {
          found[r['id'].toString()] = Map<String, dynamic>.from(r);
        }
      }
      final list = found.values.toList()
        ..sort(
          (a, b) => (a['first_name'] ?? '').toString().compareTo(
            (b['first_name'] ?? '').toString(),
          ),
        );
      if (mounted) setState(() => _siblings = list);
    } catch (e) {
      debugPrint("Siblings error: $e");
    }
  }

  void _openSibling(Map<String, dynamic> s) {
    final name = "${s['first_name'] ?? ''} ${s['last_name'] ?? ''}".trim();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StudentProfileScreen(
          name: name,
          id: s['id'].toString(),
          studentClass: (s['class_level'] ?? '').toString(),
          imagePath: s['passport_url']?.toString(),
          parentPhone: s['parent_phone']?.toString(),
          parentEmail: s['parent_email']?.toString(),
        ),
      ),
    );
  }

  /// Opens Record Payment with this student already chosen. Same phone-lock
  /// check as the Finance Centre.
  Future<void> _recordPayment() async {
    final ok = await requireDeviceLock(
      context,
      'Authenticate to record a payment.',
    );
    if (!ok || !mounted) return;
    final parts = (_currentNameDisplay.isEmpty ? widget.name : _currentNameDisplay)
        .trim()
        .split(RegExp(r'\s+'));
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RecordPaymentScreen(
          initialStudent: {
            'id': widget.id,
            'first_name': _firstNameController.text.isNotEmpty
                ? _firstNameController.text
                : parts.first,
            'last_name': _lastNameController.text.isNotEmpty
                ? _lastNameController.text
                : (parts.length > 1 ? parts.last : ''),
            'admission_no': _admissionNo,
            'class_level': _classLevel ?? widget.studentClass,
          },
        ),
      ),
    );
    // Balances may have changed.
    if (mounted) await _refreshBalances();
  }

  Future<void> _refreshBalances() async {
    try {
      final row = await _supabase
          .from('students')
          .select('wallet_balance')
          .eq('id', widget.id)
          .single();
      if (mounted) {
        setState(
          () => _walletBalance = (row['wallet_balance'] ?? 0).toDouble(),
        );
      }
    } catch (_) {}
    await _fetchFinancialData();
  }

  // ---------------------------------------------------------------------------
  // UI — presentation only below. Data loading, photo editing, saving, the
  // dossier PDF and the delete flow above are unchanged.
  // ---------------------------------------------------------------------------

  Widget _buildHero(bool d, bool isDesktop) {
    return ProfileHeroHeader(
      id: widget.id,
      displayName: _currentNameDisplay.isEmpty ? widget.name : _currentNameDisplay,
      studentClass: widget.studentClass,
      admissionNo: _admissionNo,
      displayImagePath: _currentImagePath ?? widget.imagePath ?? "",
      primaryColor: TD.ink(d),
      cardColor: TD.mint(d),
      isDark: d,
      isDesktop: isDesktop,
      onImageTap: () {
        if (_currentImagePath != null && PhotoStore.isUsable(_currentImagePath!)) {
          _showImagePreview(_currentImagePath!);
        } else if (widget.imagePath != null && PhotoStore.isUsable(widget.imagePath!)) {
          _showImagePreview(widget.imagePath!);
        } else {
          _pickImage().then((_) {
            if (_pickedFile != null) _saveQuickPhotoChange();
          });
        }
      },
    );
  }

  Widget _actionTile({
    required bool d,
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback? onTap,
  }) {
    return Expanded(
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TChip(icon: icon, size: 44),
                const SizedBox(height: 10),
                Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                    color: TD.ink(d),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActions(bool d) {
    final hasPhone = _dbParentPhone != null && _dbParentPhone!.isNotEmpty;
    return Row(
      children: [
        _actionTile(
          d: d,
          icon: Icons.payments_rounded,
          label: "Record payment",
          color: TD.yellow(d),
          onTap: _isCheckingStatus ? null : _recordPayment,
        ),
        const SizedBox(width: 10),
        _actionTile(
          d: d,
          icon: Icons.phone_in_talk_rounded,
          label: hasPhone ? "Call parent" : "No phone",
          color: TD.blue(d),
          onTap: hasPhone ? _callParent : null,
        ),
        const SizedBox(width: 10),
        _actionTile(
          d: d,
          icon: Icons.shield_rounded,
          label: "Parent login",
          color: TD.purple(d),
          onTap: _isCheckingStatus ? null : () => _handleSecurityTap(TD.ink(d)),
        ),
      ],
    );
  }

  Widget _buildFinancialCard(bool d) {
    if (_isCheckingStatus) return const SizedBox.shrink();
    final f = NumberFormat.currency(symbol: '₦', decimalDigits: 0);
    final owes = _outstandingDebt > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TLabel("Fees"),
        THero(
          color: owes ? TD.red(d) : TD.mint(d),
          label: owes ? "Outstanding" : "All paid",
          value: f.format(_outstandingDebt),
          caption: _pastArrears > 0
              ? "Past terms ${f.format(_pastArrears)} + $_currentTerm ${f.format(_thisTermOwed)}"
              : "For $_currentTerm${_currentSession.isEmpty ? '' : ', $_currentSession'}",
          trailing: TTag(
            owes ? "Owing" : "Cleared",
            tone: owes ? TTone.danger : TTone.success,
            icon: owes ? Icons.error_outline_rounded : Icons.check_circle_rounded,
          ),
          children: [
            Row(
              children: [
                Expanded(
                  child: TMiniStat(
                    label: _walletBalance < 0 ? "Wallet (arrears)" : "Wallet credit",
                    value: f.format(_walletBalance),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TMiniStat(
                    label: "This term owed",
                    value: f.format(_thisTermOwed),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSiblings(bool d) {
    if (_siblings.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TLabel(_siblings.length == 1 ? "Sibling" : "Siblings (${_siblings.length})"),
        TGroup(
          children: [
            for (final s in _siblings)
              TRow(
                leading: TAvatar(
                  imageUrl: s['passport_url']?.toString(),
                  name: (s['first_name'] ?? '').toString(),
                  size: 44,
                ),
                title: "${s['first_name'] ?? ''} ${s['last_name'] ?? ''}".trim(),
                subtitle: (s['class_level'] ?? 'No class').toString(),
                chevron: true,
                onTap: () => _openSibling(s),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildRemoveTile(bool d) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TLabel("Danger zone"),
        TCard(
          color: TD.red(d),
          leading: TChip(icon: Icons.delete_outline_rounded, color: TD.danger(d)),
          title: "Remove student",
          titleColor: TD.danger(d),
          subtitle: "Receipts and results are kept",
          trailing: Icon(Icons.chevron_right_rounded, color: TD.danger(d)),
          onTap: () => _confirmDeletion(d),
        ),
      ],
    );
  }

  Widget _buildTabs(bool d) {
    return AnimatedBuilder(
      animation: _tabController,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 18),
          TSegmented(
            labels: const ["Academics", "Records"],
            index: _tabController.index,
            onChanged: (i) => _tabController.animateTo(i),
          ),
          _tabController.index == 0
              ? ProfileAcademicTab(
                  isFetchingAcademics: _isFetchingAcademics,
                  attendancePercentage: _attendancePercentage,
                  gradeAverage: _gradeAverage,
                  subjectGrades: _subjectGrades,
                  primaryColor: TD.ink(d),
                  cardColor: TD.card(d),
                  textColor: TD.ink(d),
                  isDark: d,
                )
              : ProfileRecordsTab(
                  isGeneratingRecord: _isGeneratingRecord,
                  onGenerateTap: _generateComprehensiveRecord,
                  primaryColor: TD.ink(d),
                  cardColor: TD.card(d),
                  isDark: d,
                ),
        ],
      ),
    );
  }

  Widget _buildEditForm(bool d) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 850),
        child: ProfileEditForm(
          webImage: _webImage,
          displayImagePath: _currentImagePath ?? widget.imagePath ?? "",
          onPickImage: _pickImage,
          firstNameController: _firstNameController,
          middleNameController: _middleNameController,
          lastNameController: _lastNameController,
          dobController: _dobController,
          addressController: _addressController,
          studentClass: widget.studentClass,
          selectedGender: _selectedGender,
          onGenderChanged: (v) => setState(() => _selectedGender = v),
          selectedDepartment: _selectedDepartment,
          onDepartmentChanged: (v) => setState(() => _selectedDepartment = v),
          studentCategory: _studentCategory,
          onCategoryChanged: (v) => setState(() => _studentCategory = v),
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
          primaryColor: TD.ink(d),
          cardColor: TD.bg(d),
          textColor: TD.ink(d),
          isDark: d,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);

    final Widget headerAction = _isEditing
        ? TRoundButton(
            icon: _isSaving ? Icons.hourglass_top_rounded : Icons.check_rounded,
            background: TD.ink(d),
            color: TD.onInk(d),
            tooltip: "Save",
            onTap: _isSaving ? null : _saveProfileChanges,
          )
        : TRoundButton(
            icon: Icons.edit_rounded,
            tooltip: "Edit profile",
            onTap: () => setState(() => _isEditing = true),
          );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
              child: THeader(
                title: _isEditing ? "Edit profile" : "Student profile",
                trailing: headerAction,
                onBack: _isEditing
                    ? () => setState(() => _isEditing = false)
                    : null,
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final bool isDesktop = constraints.maxWidth > 800;
                  if (_isEditing) return _buildEditForm(d);

                  final left = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildHero(d, isDesktop),
                      const SizedBox(height: 10),
                      _buildActions(d),
                      _buildFinancialCard(d),
                      _buildSiblings(d),
                      if (isDesktop) _buildRemoveTile(d),
                    ],
                  );

                  return RefreshIndicator(
                    onRefresh: () async {
                      await _refreshBalances();
                      await _fetchSiblings();
                    },
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(
                        parent: BouncingScrollPhysics(),
                      ),
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                      children: [
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1000),
                            child: isDesktop
                                ? Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      SizedBox(width: 380, child: left),
                                      const SizedBox(width: 24),
                                      Expanded(child: _buildTabs(d)),
                                    ],
                                  )
                                : Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      left,
                                      _buildTabs(d),
                                      _buildRemoveTile(d),
                                    ],
                                  ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
