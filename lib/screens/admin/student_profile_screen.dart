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
import 'package:trideta_v2/widgets/trideta_ui_kit.dart';
import 'package:url_launcher/url_launcher.dart';

class ParentSecurityCard extends StatelessWidget {
  final bool isCheckingStatus;
  final String? dbParentPhone;
  final VoidCallback onSecurityTap;
  final VoidCallback onCallTap;
  final Color primaryColor;
  final bool isDesktop;
  final bool isDark;

  const ParentSecurityCard({
    super.key,
    required this.isCheckingStatus,
    this.dbParentPhone,
    required this.onSecurityTap,
    required this.onCallTap,
    required this.primaryColor,
    required this.isDesktop,
    required this.isDark,
  });

  Widget _row({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool chevron = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PCard(
        radius: 24,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        onTap: onTap,
        child: Row(
          children: [
            PIconBadge(icon: icon, color: color, size: 46, iconSize: 22),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15.5,
                      color: PUi.ink(isDark),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: PUi.muted(isDark)),
                  ),
                ],
              ),
            ),
            if (chevron)
              Icon(Icons.chevron_right_rounded, color: PUi.muted(isDark)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isCheckingStatus) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: CircularProgressIndicator(),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (dbParentPhone != null && dbParentPhone!.isNotEmpty)
          _row(
            icon: Icons.phone_in_talk_rounded,
            color: Colors.green,
            title: "Call Parent",
            subtitle: dbParentPhone!,
            onTap: onCallTap,
          ),
        _row(
          icon: Icons.shield_rounded,
          color: primaryColor,
          title: "Parent App Security",
          subtitle: "Manage portal access & passwords",
          onTap: onSecurityTap,
          chevron: true,
        ),
      ],
    );
  }
}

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

      await Future.wait([_fetchAcademicData(), _fetchFinancialData()]);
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
              child: IconButton(
                icon: const Icon(
                  Icons.arrow_back_rounded,
                  color: Colors.white,
                  size: 30,
                ),
                onPressed: () => Navigator.pop(ctx),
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
                    label: const Text("SAVE TO DEVICE"),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Theme.of(context).primaryColor,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await _pickImage();
                      if (_pickedFile != null) {
                        await _saveQuickPhotoChange();
                      }
                    },
                    icon: const Icon(Icons.edit_rounded),
                    label: const Text("CHANGE PHOTO"),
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
              appBar: AppBar(title: const Text("Student Dossier")),
              body: PdfPreview(
                build: (format) => bytes,
                pdfFileName: "${widget.name.replaceAll(' ', '_')}_Dossier.pdf",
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
        builder: (ctx, setS) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Row(
            children: [
              Icon(Icons.person_off_rounded, color: Colors.red),
              SizedBox(width: 10),
              Text(
                "Delete Record?",
                style: TextStyle(
                  color: Colors.red,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                "Are you sure you want to delete ${widget.name}? They will be "
                "removed from all lists. Their payment receipts and results "
                "are kept for your school's records.",
              ),
              if (canRemoveParentLogin) ...[
                const SizedBox(height: 15),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    "Also remove parent login credentials?",
                    style: TextStyle(fontSize: 13),
                  ),
                  value: shouldDeleteAuth,
                  onChanged: (v) => setS(() => shouldDeleteAuth = v!),
                  activeColor: Colors.red,
                ),
              ],
              const SizedBox(height: 15),
              TextField(
                onChanged: (val) => setS(() => confirmText = val),
                decoration: InputDecoration(
                  labelText: "Type CONFIRM to continue",
                  labelStyle: TextStyle(color: Colors.red.shade300),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Colors.red, width: 2),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("CANCEL", style: TextStyle(color: Colors.grey)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.red,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: confirmText == "CONFIRM"
                  ? () {
                      Navigator.pop(ctx);
                      _deleteStudent(shouldDeleteAuth);
                    }
                  : null,
              child: const Text(
                "CONFIRM DELETE",
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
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

  // 🖼️ UI ONLY — presentation below (wallet / debt cards, page layout and tab
  // bar). Student data loading, photo editing, saving, the dossier PDF and the
  // delete flow above are untouched.
  Widget _buildFinancialCard(bool isDark, Color primaryColor) {
    if (_isCheckingStatus) return const SizedBox.shrink();

    final currencyFmt = NumberFormat.currency(symbol: '₦', decimalDigits: 0);

    Widget tile({
      required IconData icon,
      required Color color,
      required String title,
      required String subtitle,
      required String amount,
    }) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: PCard(
          radius: 24,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              PIconBadge(icon: icon, color: color, size: 46, iconSize: 22),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15.5,
                        color: PUi.ink(isDark),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: PUi.muted(isDark)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                amount,
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  color: color,
                  fontSize: 16,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tile(
          icon: Icons.account_balance_wallet_rounded,
          color: Colors.blue,
          title: "Wallet Balance",
          subtitle: _walletBalance < 0
              ? "Past arrears (owed from earlier terms)"
              : "Available credit",
          amount: currencyFmt.format(_walletBalance),
        ),
        tile(
          icon: _outstandingDebt > 0
              ? Icons.warning_rounded
              : Icons.check_circle_rounded,
          color: _outstandingDebt > 0 ? Colors.redAccent : Colors.green,
          title: "Outstanding Debt",
          subtitle: _pastArrears > 0
              ? "Past terms ${currencyFmt.format(_pastArrears)} + $_currentTerm ${currencyFmt.format(_thisTermOwed)}"
              : "For $_currentTerm",
          amount: currencyFmt.format(_outstandingDebt),
        ),
      ],
    );
  }

  Widget _buildRemoveTile(bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PCard(
        radius: 24,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        borderColor: Colors.red.withValues(alpha: 0.3),
        onTap: () => _confirmDeletion(isDark),
        child: const Row(
          children: [
            PIconBadge(
              icon: Icons.delete_outline_rounded,
              color: Colors.red,
              size: 46,
              iconSize: 22,
            ),
            SizedBox(width: 14),
            Text(
              "Remove Student",
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.red,
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  TabBar _buildPillTabBar(Color primaryColor, bool isDark) {
    return TabBar(
      controller: _tabController,
      dividerColor: Colors.transparent,
      indicatorSize: TabBarIndicatorSize.tab,
      splashBorderRadius: BorderRadius.circular(40),
      indicator: BoxDecoration(
        color: primaryColor,
        borderRadius: BorderRadius.circular(40),
      ),
      labelColor: Colors.white,
      unselectedLabelColor: PUi.muted(isDark),
      labelStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
      unselectedLabelStyle: const TextStyle(
        fontWeight: FontWeight.w700,
        fontSize: 13.5,
      ),
      tabs: const [
        Tab(height: 42, text: "Academics"),
        Tab(height: 42, text: "Records"),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color primaryColor = Theme.of(context).primaryColor;

    Color bgColor = PUi.bg(isDark);
    Color textColor = PUi.ink(isDark);

    return Scaffold(
      backgroundColor: bgColor,
      body: PBackdrop(
        accent: primaryColor,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // ─── TOP BAR ───
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 16, 0),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.maybePop(context),
                      style: IconButton.styleFrom(
                        backgroundColor: PUi.surface(isDark),
                        side: BorderSide(color: PUi.border(isDark)),
                        minimumSize: const Size(44, 44),
                      ),
                      icon: Icon(Icons.arrow_back_rounded, color: textColor),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _isEditing ? "Edit Profile" : "Student Info",
                        style: PUi.title(isDark, size: 22),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (_isEditing)
                      IconButton(
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.green,
                          minimumSize: const Size(46, 46),
                        ),
                        icon: _isSaving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: TridetaLoader(color: Colors.white),
                              )
                            : const Icon(
                                Icons.check_rounded,
                                color: Colors.white,
                              ),
                        onPressed: _isSaving ? null : _saveProfileChanges,
                      )
                    else
                      IconButton(
                        style: IconButton.styleFrom(
                          backgroundColor: PUi.tint(primaryColor, isDark, 0.12),
                          minimumSize: const Size(46, 46),
                        ),
                        icon: Icon(Icons.edit_rounded, color: primaryColor),
                        onPressed: () => setState(() => _isEditing = true),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    bool isDesktop = constraints.maxWidth > 800;

                    if (_isEditing) {
                      return Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 850),
                          child: ProfileEditForm(
                            webImage: _webImage,
                            displayImagePath:
                                _currentImagePath ?? widget.imagePath ?? "",
                            onPickImage: _pickImage,
                            firstNameController: _firstNameController,
                            middleNameController: _middleNameController,
                            lastNameController: _lastNameController,
                            dobController: _dobController,
                            addressController: _addressController,
                            studentClass: widget.studentClass,
                            selectedGender: _selectedGender,
                            onGenderChanged: (v) =>
                                setState(() => _selectedGender = v),
                            selectedDepartment: _selectedDepartment,
                            onDepartmentChanged: (v) =>
                                setState(() => _selectedDepartment = v),
                            studentCategory: _studentCategory,
                            onCategoryChanged: (v) =>
                                setState(() => _studentCategory = v),
                            onDateTap: () async {
                              final DateTime? picked = await showDatePicker(
                                context: context,
                                initialDate: DateTime.now().subtract(
                                  const Duration(days: 365 * 3),
                                ),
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
                            cardColor: bgColor,
                            textColor: textColor,
                            isDark: isDark,
                          ),
                        ),
                      );
                    }

                    // One verbatim copy of the photo-tap behaviour (preview an
                    // existing photo, otherwise pick + quick-save a new one).
                    void onHeroImageTap() {
                      if (_currentImagePath != null &&
                          PhotoStore.isUsable(_currentImagePath!)) {
                        _showImagePreview(_currentImagePath!);
                      } else if (widget.imagePath != null &&
                          PhotoStore.isUsable(widget.imagePath!)) {
                        _showImagePreview(widget.imagePath!);
                      } else {
                        _pickImage().then((_) {
                          if (_pickedFile != null) {
                            _saveQuickPhotoChange();
                          }
                        });
                      }
                    }

                    final Widget hero = ProfileHeroHeader(
                      id: widget.id,
                      displayName: _currentNameDisplay.isEmpty
                          ? widget.name
                          : _currentNameDisplay,
                      studentClass: widget.studentClass,
                      admissionNo: _admissionNo,
                      displayImagePath:
                          _currentImagePath ?? widget.imagePath ?? "",
                      primaryColor: primaryColor,
                      cardColor: bgColor,
                      isDark: isDark,
                      isDesktop: isDesktop,
                      onImageTap: onHeroImageTap,
                    );

                    final Widget infoCards = Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildFinancialCard(isDark, primaryColor),
                        ParentSecurityCard(
                          isCheckingStatus: _isCheckingStatus,
                          dbParentPhone: _dbParentPhone,
                          onSecurityTap: () => _handleSecurityTap(primaryColor),
                          onCallTap: _callParent,
                          primaryColor: primaryColor,
                          isDesktop: isDesktop,
                          isDark: isDark,
                        ),
                        _buildRemoveTile(isDark),
                      ],
                    );

                    // The whole page is ONE scrollable (so the mouse wheel or a
                    // swipe works anywhere), with the tab bar pinned on top.
                    return CustomScrollView(
                      slivers: [
                        SliverToBoxAdapter(
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 900),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  14,
                                  20,
                                  0,
                                ),
                                child: isDesktop
                                    ? Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          SizedBox(width: 340, child: hero),
                                          const SizedBox(width: 18),
                                          Expanded(child: infoCards),
                                        ],
                                      )
                                    : Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          hero,
                                          const SizedBox(height: 14),
                                          infoCards,
                                        ],
                                      ),
                              ),
                            ),
                          ),
                        ),
                        SliverPersistentHeader(
                          pinned: true,
                          delegate: _SliverAppBarDelegate(
                            _buildPillTabBar(primaryColor, isDark),
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 900),
                              child: AnimatedBuilder(
                                animation: _tabController,
                                builder: (context, _) {
                                  return _tabController.index == 0
                                      ? ProfileAcademicTab(
                                          isFetchingAcademics:
                                              _isFetchingAcademics,
                                          attendancePercentage:
                                              _attendancePercentage,
                                          gradeAverage: _gradeAverage,
                                          subjectGrades: _subjectGrades,
                                          primaryColor: primaryColor,
                                          cardColor: bgColor,
                                          textColor: textColor,
                                          isDark: isDark,
                                        )
                                      : ProfileRecordsTab(
                                          isGeneratingRecord:
                                              _isGeneratingRecord,
                                          onGenerateTap:
                                              _generateComprehensiveRecord,
                                          primaryColor: primaryColor,
                                          cardColor: bgColor,
                                          isDark: isDark,
                                        );
                                },
                              ),
                            ),
                          ),
                        ),
                        const SliverToBoxAdapter(child: SizedBox(height: 40)),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SliverAppBarDelegate extends SliverPersistentHeaderDelegate {
  _SliverAppBarDelegate(this._tabBar);

  final TabBar _tabBar;

  // Tab bar height + the padding around the pill track
  @override
  double get minExtent => _tabBar.preferredSize.height + 26;
  @override
  double get maxExtent => _tabBar.preferredSize.height + 26;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      color: PUi.bg(isDark),
      alignment: Alignment.center,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: PUi.surfaceAlt(isDark),
              borderRadius: BorderRadius.circular(40),
            ),
            child: _tabBar,
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(_SliverAppBarDelegate oldDelegate) {
    return false;
  }
}
