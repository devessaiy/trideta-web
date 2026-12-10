import 'dart:typed_data';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:trideta_v2/services/read_through.dart';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'dart:ui' as ui;
import 'package:pro_image_editor/pro_image_editor.dart';

class StaffProfileScreen extends StatefulWidget {
  final Map<String, dynamic> staffData;

  const StaffProfileScreen({super.key, required this.staffData});

  @override
  State<StaffProfileScreen> createState() => _StaffProfileScreenState();
}

class _StaffProfileScreenState extends State<StaffProfileScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  bool _isLoading = true;
  String? _schoolId;
  List<Map<String, dynamic>> _myAssignments = [];

  // RELATIONAL STATE DATA
  List<String> _activeClasses = [];
  List<String> _activeSubjects = [];
  final Map<String, List<String>> _subjectToClassMap = {};

  // 🚨 DP EDITOR STATE
  String? _currentImagePath;
  // ignore: unused_field
  bool _isInteractingWithSystem = false;
  XFile? _pickedFile;
  Uint8List? _webImage;
  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _currentImagePath = widget.staffData['passport_url'];
    _fetchData();
  }

  // --- DATA FETCHING LOGIC ---
  Future<void> _fetchData() async {
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;

      final profile = await _supabase
          .from('profiles')
          .select('school_id')
          .eq('id', user.id)
          .single();

      final schoolId = profile['school_id'];
      if (schoolId == null) {
        throw StateError('School ID not found for current user.');
      }
      _schoolId = schoolId.toString();

      // 1. Fetch active classes from relational table
      final classesData = await _supabase
          .from('classes')
          .select('name')
          .eq('school_id', _schoolId!)
          .order('list_order', ascending: true);

      // 2. Fetch subjects from relational table
      final subjectsData = await _supabase
          .from('class_subjects')
          .select('class_name, subject_name')
          .eq('school_id', _schoolId!);

      // 3. Fetch the staff's current roles
      final assignmentsData = await _supabase
          .from('staff_assignments')
          .select()
          .eq('staff_id', widget.staffData['id'])
          .order('class_assigned');

      // Process Relational Data
      _activeClasses = classesData.map((c) => c['name'].toString()).toList();

      Set<String> uniqueSubjects = {};
      _subjectToClassMap.clear();

      for (var row in subjectsData) {
        String sName = row['subject_name'].toString();
        String cName = row['class_name'].toString();

        uniqueSubjects.add(sName);

        if (!_subjectToClassMap.containsKey(sName)) {
          _subjectToClassMap[sName] = [];
        }
        if (!_subjectToClassMap[sName]!.contains(cName)) {
          _subjectToClassMap[sName]!.add(cName);
        }
      }

      if (mounted) {
        setState(() {
          _activeSubjects = uniqueSubjects.toList()..sort();
          _myAssignments = List<Map<String, dynamic>>.from(assignmentsData);
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("Fetch Error: $e");
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog("Failed to load staff data.");
      }
    }
  }

  // --- DP PREVIEW & EDITOR ENGINE ---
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
              child: Image(
                image: PhotoStore.image(imageUrl),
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
                onTap: () => Navigator.pop(ctx),
              ),
            ),
            Positioned(
              bottom: 40,
              left: 24,
              right: 24,
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white24,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(54),
                      ),
                      onPressed: () async {
                        final Uri url = Uri.parse(imageUrl);
                        if (await canLaunchUrl(url)) {
                          await launchUrl(url, mode: LaunchMode.externalApplication);
                        }
                      },
                      icon: const Icon(Icons.download_rounded),
                      label: const Text("Save"),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black,
                        minimumSize: const Size.fromHeight(54),
                      ),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _pickImage();
                        if (_pickedFile != null) await _saveQuickPhotoChange();
                      },
                      icon: const Icon(Icons.edit_rounded),
                      label: const Text("Change photo"),
                    ),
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
            if (mounted) setState(() => _isInteractingWithSystem = false);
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
            '$_schoolId/staff_${widget.staffData['id']}_update_${DateTime.now().millisecondsSinceEpoch}.$fileExt';

        String newPassportUrl = await PhotoStore.upload(
          bytes: _webImage!,
          kind: PhotoStore.kindStaff,
          schoolId: _schoolId.toString(),
          legacyPath: fileName,
          legacyUpsert: true,
        );

        await _supabase
            .from('profiles')
            .update({'passport_url': newPassportUrl})
            .eq('id', widget.staffData['id']);

        if (mounted) {
          setState(() {
            _currentImagePath = newPassportUrl;
          });
          Navigator.pop(context);
          showSuccessDialog(
            "Photo Updated",
            "Staff profile picture has been successfully updated.",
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

  // --- VALIDATION CHECKER ---
  Future<String?> _checkAvailability(
    String className,
    String? subjectName,
  ) async {
    try {
      final user = _supabase.auth.currentUser!;
      final profile = await _supabase
          .from('profiles')
          .select('school_id')
          .eq('id', user.id)
          .single();

      var query = _supabase
          .from('staff_assignments')
          .select('staff_id, profiles!inner(full_name)')
          .eq('school_id', profile['school_id'])
          .eq('class_assigned', className);

      if (subjectName == null) {
        query = query.filter('subject_assigned', 'is', null);
      } else {
        query = query.eq('subject_assigned', subjectName);
      }

      final response = await query.maybeSingle();

      if (response != null && response['profiles'] != null) {
        return response['profiles']['full_name'];
      }
      return null;
    } catch (e) {
      debugPrint("Availability Check Error: $e");
      return null;
    }
  }

  // --- THE UI MODAL ---
  Future<void> _showAddResponsibilityModal() async {
    String roleType = 'class_teacher';
    String? selectedClass;
    String? selectedSubject;
    Map<String, String?> classAvailabilityStatus = {};
    List<String> selectedClassesForSubject = [];
    String? classTeacherError;
    bool isChecking = false;

    final bool isDark = TD.dark(context);

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 600),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            List<String> validClasses = _activeClasses;
            if (roleType == 'subject_teacher' && selectedSubject != null) {
              if (_subjectToClassMap.containsKey(selectedSubject)) {
                validClasses = _subjectToClassMap[selectedSubject]!
                    .where((c) => _activeClasses.contains(c))
                    .toList();
              } else {
                validClasses = [];
              }
            }

            Widget pick(String label, IconData icon, bool sel, VoidCallback onTap) => Expanded(
                  child: TCard(
                    color: sel ? TD.mint(isDark) : TD.bg(isDark),
                    margin: EdgeInsets.zero,
                    onTap: onTap,
                    child: Column(
                      children: [
                        Icon(icon, color: TD.ink(isDark), size: 26),
                        const SizedBox(height: 8),
                        Text(label, textAlign: TextAlign.center, style: TD.t(isDark).copyWith(fontSize: 14)),
                      ],
                    ),
                  ),
                );

            return Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text("Assign a role", style: TD.h(isDark, size: 20)),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        pick("Class teacher", Icons.star_border_rounded, roleType == 'class_teacher', () {
                          setModalState(() {
                            roleType = 'class_teacher';
                            selectedClass = null;
                            classTeacherError = null;
                          });
                        }),
                        const SizedBox(width: 10),
                        pick("Subject teacher", Icons.menu_book_rounded, roleType == 'subject_teacher', () {
                          setModalState(() {
                            roleType = 'subject_teacher';
                            selectedSubject = null;
                            selectedClassesForSubject.clear();
                          });
                        }),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (roleType == 'class_teacher') ...[
                      TDropdown<String>(
                        label: "Class",
                        icon: Icons.class_rounded,
                        items: _activeClasses,
                        value: selectedClass,
                        onChanged: (val) async {
                          if (val == null) return;
                          setModalState(() {
                            selectedClass = val;
                            isChecking = true;
                            classTeacherError = null;
                          });
                          final takenBy = await _checkAvailability(val, null);
                          setModalState(() {
                            isChecking = false;
                            if (takenBy != null) classTeacherError = "$val already has a class teacher: $takenBy";
                          });
                        },
                      ),
                      if (isChecking)
                        LinearProgressIndicator(minHeight: 2, color: TD.ink(isDark), backgroundColor: TD.chip(isDark)),
                      if (classTeacherError != null)
                        TNotice(classTeacherError!, tone: TTone.danger, icon: Icons.warning_amber_rounded),
                    ],
                    if (roleType == 'subject_teacher') ...[
                      TDropdown<String>(
                        label: "Subject",
                        icon: Icons.menu_book_rounded,
                        items: _activeSubjects,
                        value: selectedSubject,
                        onChanged: (val) {
                          setModalState(() {
                            selectedSubject = val;
                            selectedClassesForSubject.clear();
                            classAvailabilityStatus.clear();
                          });
                        },
                      ),
                      const TLabel("Classes"),
                      if (selectedSubject == null)
                        Text("Pick a subject first.", style: TD.u(isDark, size: 13.5))
                      else if (validClasses.isEmpty)
                        Text("No class offers this subject.", style: TextStyle(color: TD.danger(isDark), fontSize: 13.5))
                      else
                        Container(
                          constraints: const BoxConstraints(maxHeight: 260),
                          decoration: BoxDecoration(color: TD.bg(isDark), borderRadius: BorderRadius.circular(20)),
                          clipBehavior: Clip.antiAlias,
                          child: ListView(
                            shrinkWrap: true,
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            children: [
                              for (final className in validClasses)
                                CheckboxListTile(
                                  title: Text(
                                    className,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w500,
                                      color: classAvailabilityStatus[className] != null ? TD.muted(isDark) : TD.ink(isDark),
                                    ),
                                  ),
                                  subtitle: classAvailabilityStatus[className] != null
                                      ? Text(
                                          classAvailabilityStatus[className]!,
                                          style: TextStyle(color: TD.danger(isDark), fontSize: 12),
                                        )
                                      : null,
                                  value: selectedClassesForSubject.contains(className),
                                  onChanged: classAvailabilityStatus[className] != null &&
                                          !selectedClassesForSubject.contains(className)
                                      ? null
                                      : (checked) async {
                                          if (checked == true) {
                                            final takenBy = await _checkAvailability(className, selectedSubject);
                                            if (takenBy != null) {
                                              setModalState(() => classAvailabilityStatus[className] = "Taken by $takenBy");
                                            } else {
                                              setModalState(() {
                                                classAvailabilityStatus.remove(className);
                                                selectedClassesForSubject.add(className);
                                              });
                                            }
                                          } else {
                                            setModalState(() {
                                              selectedClassesForSubject.remove(className);
                                              classAvailabilityStatus.remove(className);
                                            });
                                          }
                                        },
                                ),
                            ],
                          ),
                        ),
                    ],
                    const SizedBox(height: 20),
                    TButton(
                      "Assign role",
                      icon: Icons.check_rounded,
                      onPressed: (isChecking || classTeacherError != null)
                          ? null
                          : () {
                              if (roleType == 'class_teacher') {
                                if (selectedClass == null) return;
                                _saveAssignments([selectedClass!], null);
                              } else {
                                if (selectedSubject == null || selectedClassesForSubject.isEmpty) return;
                                _saveAssignments(selectedClassesForSubject, selectedSubject);
                              }
                              Navigator.pop(context);
                            },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _saveAssignments(List<String> classes, String? subject) async {
    setState(() => _isLoading = true);
    try {
      final user = _supabase.auth.currentUser!;
      final profile = await _supabase
          .from('profiles')
          .select('school_id')
          .eq('id', user.id)
          .single();

      final List<Map<String, dynamic>> updates = classes.map((className) {
        return {
          'school_id': profile['school_id'],
          'staff_id': widget.staffData['id'],
          'class_assigned': className,
          'subject_assigned': subject,
        };
      }).toList();

      await _supabase.from('staff_assignments').insert(updates);
      ReadThrough.invalidateAll(); // class assignments changed
      if (mounted) {
        _fetchData();
        showSuccessDialog(
          "Role Assigned",
          "The role was successfully assigned to this staff member.",
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog(
          "Failed to assign role. Please check your network connection.",
        );
      }
    }
  }

  Future<void> _deleteAssignment(String id) async {
    try {
      await _supabase.from('staff_assignments').delete().eq('id', id);
      _fetchData();
    } catch (e) {
      debugPrint("Error deleting: $e");
    }
  }

  Future<void> _deleteStaffProfile() async {
    String confirmText = "";

    final bool confirm = await showDialog<bool>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setS) => TDialog(
              icon: Icons.person_off_rounded,
              danger: true,
              title: "Remove ${widget.staffData['full_name'] ?? 'this staff member'}?",
              message: "They lose access to the app straight away. Type CONFIRM to continue.",
              content: TextField(
                onChanged: (val) => setS(() => confirmText = val),
                textCapitalization: TextCapitalization.characters,
                autocorrect: false,
                decoration: const InputDecoration(hintText: "Type CONFIRM"),
              ),
              actions: [
                Expanded(
                  child: TButton("Cancel", secondary: true, height: 52, onPressed: () => Navigator.pop(ctx, false)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TButton(
                    "Remove",
                    danger: true,
                    height: 52,
                    onPressed: confirmText.trim().toUpperCase() == "CONFIRM" ? () => Navigator.pop(ctx, true) : null,
                  ),
                ),
              ],
            ),
          ),
        ) ??
        false;

    if (!confirm) return;

    try {
      setState(() => _isLoading = true);

      await _supabase.from('staff_assignments').delete().eq('staff_id', widget.staffData['id']);
      await _supabase.from('profiles').delete().eq('id', widget.staffData['id']);

      if (mounted) {
        showSuccessDialog(
          "Staff Removed",
          "The staff member has been completely removed from the system.",
          onOkay: () {
            Navigator.pop(context, true);
          },
        );
      }
    } catch (e) {
      setState(() => _isLoading = false);
      showAuthErrorDialog("Failed to remove staff member. They might have active dependencies.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = TD.dark(context);

    final staff = widget.staffData;
    final String fullName = staff['full_name'] ?? "Staff member";
    final String rawRole = staff['role']?.toString().toLowerCase() ?? 'staff';
    final String displayRole = staff['designation'] ?? (rawRole.isEmpty ? 'Staff' : rawRole[0].toUpperCase() + rawRole.substring(1));
    final String id = staff['id'].toString();
    final String staffEmail = staff['email'] ?? 'No email';
    final bool isBursar = rawRole == 'bursar' || rawRole == 'finance';
    final bool hasPhoto = _currentImagePath != null && PhotoStore.isUsable(_currentImagePath!);

    return TPage(
      title: "Staff profile",
      children: [
        TMaxWidth(
          maxWidth: 640,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: isBursar ? TD.mint(isDark) : TD.purple(isDark),
                  borderRadius: BorderRadius.circular(32),
                ),
                child: Column(
                  children: [
                    Hero(
                      tag: 'staff_avatar_$id',
                      child: GestureDetector(
                        onTap: () {
                          if (hasPhoto) {
                            _showImagePreview(_currentImagePath!);
                          } else {
                            _pickImage().then((_) {
                              if (_pickedFile != null) _saveQuickPhotoChange();
                            });
                          }
                        },
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            TAvatar(imageUrl: hasPhoto ? _currentImagePath : null, name: fullName, size: 96),
                            Positioned(
                              right: -2,
                              bottom: -2,
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: TD.ink(isDark),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: isBursar ? TD.mint(isDark) : TD.purple(isDark), width: 3),
                                ),
                                child: Icon(
                                  hasPhoto ? Icons.zoom_in_rounded : Icons.camera_alt_rounded,
                                  size: 15,
                                  color: TD.onInk(isDark),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(fullName, textAlign: TextAlign.center, style: TD.h(isDark, size: 22)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        TPill(displayRole, small: true),
                        TPill(staffEmail, small: true, leading: const Icon(Icons.mail_outline_rounded, size: 14)),
                      ],
                    ),
                  ],
                ),
              ),
              if (isBursar) ...[
                const TLabel("Access"),
                TCard(
                  icon: Icons.account_balance_wallet_rounded,
                  title: "Finance access",
                  subtitle: "Can record payments and view fees in the Finance Centre.",
                ),
              ] else ...[
                const TLabel("Classes and subjects"),
                TGroup(
                  children: [
                    TRow(
                      leading: TChip(icon: Icons.add_rounded, size: 44, background: TD.yellow(isDark)),
                      title: "Assign a role",
                      subtitle: "Class teacher or subject teacher",
                      chevron: true,
                      onTap: _showAddResponsibilityModal,
                    ),
                    if (_isLoading)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator(strokeWidth: 2.6, color: TD.ink(isDark))),
                      )
                    else if (_myAssignments.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text("No class or subject yet.", textAlign: TextAlign.center, style: TD.u(isDark)),
                      )
                    else
                      for (final item in _myAssignments)
                        TRow(
                          leading: TChip(
                            icon: item['subject_assigned'] == null ? Icons.star_rounded : Icons.menu_book_rounded,
                            size: 44,
                            background: item['subject_assigned'] == null ? TD.mint(isDark) : TD.blue(isDark),
                          ),
                          title: item['class_assigned'],
                          subtitle: item['subject_assigned'] == null ? "Class teacher" : "${item['subject_assigned']} teacher",
                          trailing: TRoundButton(
                            icon: Icons.remove_rounded,
                            tooltip: "Remove role",
                            color: TD.danger(isDark),
                            background: TD.red(isDark),
                            size: 38,
                            onTap: () => _deleteAssignment(item['id']),
                          ),
                        ),
                  ],
                ),
              ],
              const TLabel("Danger zone"),
              TCard(
                color: TD.red(isDark),
                leading: TChip(icon: Icons.person_off_rounded, size: 44, color: TD.danger(isDark)),
                title: "Remove staff member",
                titleColor: TD.danger(isDark),
                subtitle: "Takes away their access to the app.",
                onTap: _deleteStaffProfile,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
