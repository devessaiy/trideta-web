import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:flutter/foundation.dart'; // Required for kIsWeb
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/services/lookup_cache.dart';
import 'package:image_picker/image_picker.dart';
import '../../main.dart';
import '../../dashboard.dart';

class SetupWizardScreen extends StatefulWidget {
  const SetupWizardScreen({super.key});

  @override
  State<SetupWizardScreen> createState() => _SetupWizardScreenState();
}

class _SetupWizardScreenState extends State<SetupWizardScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  int _currentStep = 1;
  final int _totalSteps = 4;
  bool _isLoading = false;
  bool _isChecking = true;
  String? _schoolId;

  // --- STEP 1: TIMELINE ---
  // The session list follows today's date: three sessions back and three
  // ahead, starting on the session a school is in today. A Nigerian
  // session starts in September, so January 2027 is in 2026/2027.
  static int _currentSessionStartYear() {
    final now = DateTime.now();
    return now.month >= 9 ? now.year : now.year - 1;
  }

  static List<String> _generateDynamicSessions() {
    final int start = _currentSessionStartYear();
    return [for (int y = start - 3; y <= start + 3; y++) "$y/${y + 1}"];
  }

  String _selectedSession =
      "${_currentSessionStartYear()}/${_currentSessionStartYear() + 1}";
  String _selectedTerm = "1st Term";

  // --- STEP 2: CLASSES (Relational State) ---
  final List<Map<String, dynamic>> _classes = [];
  final _classController = TextEditingController();

  // --- STEP 3: SUBJECTS (Relational State) ---
  final List<Map<String, dynamic>> _classSubjects = [];
  final _subjectController = TextEditingController();
  String? _selectedClassForSubject;
  String _subjectType = 'Compulsory';

  // --- STEP 4: PROFILE (SLIMMED) ---
  XFile? _pickedFile;
  Uint8List? _webImage; // Display bytes for Chrome compatibility
  final _addressController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _fetchSchoolId();
  }

  Future<void> _fetchSchoolId() async {
    try {
      final user = _supabase.auth.currentUser;
      if (user != null) {
        final profile = await _supabase
            .from('profiles')
            .select('school_id')
            .eq('id', user.id)
            .single();
        _schoolId = profile['school_id'];

        final school = await _supabase
            .from('schools')
            .select('current_session, current_term')
            .eq('id', _schoolId!)
            .single();

        // If the school already has a session and term, they finished setup!
        if (school['current_session'] != null &&
            school['current_term'] != null) {
          if (mounted) {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(
                builder: (_) => const DashboardScreen(userRole: "Admin"),
              ),
            );
          }
        } else {
          if (mounted) setState(() => _isChecking = false);
        }
      }
    } catch (e) {
      if (mounted) setState(() => _isChecking = false);
    }
  }

  Future<void> _pickImage() async {
    setState(() => isInteractingWithSystem = true);

    final ImagePicker picker = ImagePicker();
    final XFile? image = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
    );

    setState(() => isInteractingWithSystem = false);

    if (image != null) {
      final bytes = await image.readAsBytes();
      setState(() {
        _pickedFile = image;
        _webImage = bytes;
      });
    }
  }

  // --- 🚨 FIXED: RELATIONAL SAVE ENGINE ---
  Future<void> _finishSetup() async {
    setState(() => _isLoading = true);
    const bucketName = 'school_logos';

    try {
      String? logoUrl;

      // 1. Upload Logo if selected
      if (_pickedFile != null && _webImage != null) {
        final fileExt = _pickedFile!.name.split('.').last;
        final fileName =
            'logo_${_schoolId}_${DateTime.now().millisecondsSinceEpoch}.$fileExt';
        final path = 'logos/$fileName';

        try {
          logoUrl = await PhotoStore.upload(
            bytes: _webImage!,
            kind: PhotoStore.kindLogo,
            schoolId: _schoolId.toString(),
            legacyPath: path,
          );
        } catch (storageError) {
          if (storageError.toString().contains("bucket not found")) {
            throw "We couldn't find the cloud folder '$bucketName'. Please ensure it's created and public in your Supabase dashboard.";
          }
          rethrow;
        }
      }

      // 2. Update Basic School Info
      await _supabase
          .from('schools')
          .update({
            'current_session': _selectedSession,
            'current_term': _selectedTerm,
            'address': _addressController.text.trim().isNotEmpty
                ? _addressController.text.trim()
                : null,
            'logo_url': logoUrl,
            'setup_completed': true,
          })
          .eq('id', _schoolId!);
      LookupCache.clear(); // the session and term may have changed

      // 3. Save Classes to Relational Table
      List<Map<String, dynamic>> classesToInsert = [];
      for (int i = 0; i < _classes.length; i++) {
        classesToInsert.add({
          'school_id': _schoolId,
          'name': _classes[i]['name'],
          'list_order': i,
        });
      }

      // 🚨 ADDED: Dictionary to grab the newly created class UUIDs
      Map<String, String> classNameToId = {};

      if (classesToInsert.isNotEmpty) {
        // 🚨 ADDED: .select('id, name') to fetch the UUIDs right after creating them
        final insertedClasses = await _supabase
            .from('classes')
            .upsert(classesToInsert)
            .select('id, name');

        for (var c in insertedClasses) {
          classNameToId[c['name'].toString()] = c['id'].toString();
        }
      }

      // 4. Save Subjects to Relational Table
      List<Map<String, dynamic>> subjectsToInsert = [];
      for (var s in _classSubjects) {
        subjectsToInsert.add({
          'school_id': _schoolId,
          'class_name': s['class_name'],
          'class_id':
              classNameToId[s['class_name']], // 🚨 ADDED: Link the UUID directly!
          'subject_name': s['subject_name'],
          'type': s['type'],
        });
      }
      if (subjectsToInsert.isNotEmpty) {
        await _supabase.from('class_subjects').upsert(subjectsToInsert);
      }

      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => const DashboardScreen(userRole: "Admin"),
          ),
        );
      }
    } catch (e) {
      setState(() => _isLoading = false);

      String displayError = "Setup failed. Please try again.";
      if (e.toString().contains("cloud folder")) displayError = e.toString();
      if (e.toString().contains("network")) {
        displayError = "Connection error. Please check your internet.";
      }

      showAuthErrorDialog(displayError);
    }
  }

  void _showDuplicateAlert(String message) {
    showTNotice(context, icon: Icons.info_outline_rounded, title: "Already added", message: message);
  }

  // --- UPDATED CLASS LOGIC (RELATIONAL MAPS) ---
  void _addClass() {
    final clsName = _classController.text.trim().toUpperCase();
    if (clsName.isEmpty) return;

    if (_classes.any((c) => c['name'].toString().toUpperCase() == clsName)) {
      _showDuplicateAlert("'$clsName' is already added.");
      return;
    }

    setState(() {
      _classes.add({'name': clsName, 'list_order': _classes.length});
      _selectedClassForSubject ??= clsName;
      _classController.clear();
    });
  }

  void _removeClass(Map<String, dynamic> cls) {
    setState(() {
      _classes.remove(cls);

      // Cascade Remove subjects for this class
      _classSubjects.removeWhere((s) => s['class_name'] == cls['name']);

      if (_selectedClassForSubject == cls['name']) {
        _selectedClassForSubject = _classes.isNotEmpty
            ? _classes.first['name']
            : null;
      }
    });
  }

  // --- UPDATED SUBJECT LOGIC (RELATIONAL MAPS) ---
  void _addSubject() {
    final subName = _subjectController.text.trim().toUpperCase();
    if (subName.isEmpty || _selectedClassForSubject == null) return;

    bool exists = _classSubjects.any(
      (s) =>
          s['class_name'] == _selectedClassForSubject &&
          s['subject_name'].toString().toUpperCase() == subName,
    );

    if (exists) {
      _showDuplicateAlert(
        "'$subName' is already a $_subjectType subject here.",
      );
      return;
    }

    setState(() {
      _classSubjects.add({
        'subject_name': subName,
        'type': _subjectType,
        'class_name': _selectedClassForSubject,
      });
      _subjectController.clear();
    });
  }

  void _removeSubject(Map<String, dynamic> subject) {
    setState(() {
      _classSubjects.remove(subject);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isChecking) return const TLoading(title: "Setting up");
    final d = TD.dark(context);
    final steps = ["Term", "Classes", "Subjects", "Finish"];

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text("Step $_currentStep of $_totalSteps", style: TD.u(d, size: 13)),
                        const SizedBox(height: 2),
                        Text(_getStepTitle(), style: TD.h(d, size: 28)),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            for (int i = 0; i < steps.length; i++) ...[
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    AnimatedContainer(
                                      duration: const Duration(milliseconds: 250),
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: i < _currentStep ? TD.ink(d) : TD.chip(d),
                                        borderRadius: BorderRadius.circular(3),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      steps[i],
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: i + 1 == _currentStep ? FontWeight.w800 : FontWeight.w500,
                                        color: i < _currentStep ? TD.ink(d) : TD.muted(d),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (i < steps.length - 1) const SizedBox(width: 6),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: Padding(
                        key: ValueKey<int>(_currentStep),
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                        child: _buildCurrentStepContent(d),
                      ),
                    ),
                  ),
                  _buildBottomControls(d),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentStepContent(bool d) {
    switch (_currentStep) {
      case 1:
        return _buildSessionStep(d);
      case 2:
        return _buildClassStep(d);
      case 3:
        return _buildSubjectStep(d);
      case 4:
        return _buildProfileStep(d);
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildSessionStep(bool d) {
    return ListView(
      children: [
        TCard(
          color: TD.blue(d),
          icon: Icons.calendar_month_rounded,
          title: "Where is your school now?",
          subtitle: "Pick the session and term you are in today.",
        ),
        const SizedBox(height: 6),
        TDropdown<String>(
          label: "Current session",
          icon: Icons.calendar_today_rounded,
          items: _generateDynamicSessions(),
          value: _selectedSession,
          onChanged: (val) => setState(() => _selectedSession = val ?? _selectedSession),
        ),
        TDropdown<String>(
          label: "Current term",
          icon: Icons.timer_outlined,
          items: const ["1st Term", "2nd Term", "3rd Term"],
          value: _selectedTerm,
          onChanged: (val) => setState(() => _selectedTerm = val ?? _selectedTerm),
        ),
      ],
    );
  }

  Widget _addButton(bool d, VoidCallback onTap, String tip) => TRoundButton(
    icon: Icons.add_rounded,
    size: 54,
    background: TD.ink(d),
    color: TD.onInk(d),
    tooltip: tip,
    onTap: onTap,
  );

  Widget _buildClassStep(bool d) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text("Add your classes, lowest first. Drag to reorder.", style: TD.u(d, size: 13.5)),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _classController,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: "e.g. NURSERY 1", prefixIcon: Icon(Icons.school_rounded)),
                onSubmitted: (_) => _addClass(),
              ),
            ),
            const SizedBox(width: 10),
            _addButton(d, _addClass, "Add class"),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: _classes.isEmpty
              ? const TEmpty(icon: Icons.school_outlined, title: "No classes yet")
              : ReorderableListView.builder(
                  itemCount: _classes.length,
                  onReorder: (oldIdx, newIdx) {
                    setState(() {
                      if (newIdx > oldIdx) newIdx -= 1;
                      _classes.insert(newIdx, _classes.removeAt(oldIdx));
                    });
                  },
                  itemBuilder: (ctx, i) => Container(
                    key: ValueKey(_classes[i]['name']),
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(color: TD.card(d), borderRadius: BorderRadius.circular(20)),
                    child: TRow(
                      leading: TChip(letter: "${i + 1}", size: 38),
                      title: _classes[i]['name'],
                      chevron: false,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TRoundButton(
                            icon: Icons.delete_outline_rounded,
                            size: 36,
                            tooltip: "Remove",
                            background: TD.red(d),
                            color: TD.danger(d),
                            onTap: () => _removeClass(_classes[i]),
                          ),
                          const SizedBox(width: 6),
                          Icon(Icons.drag_indicator_rounded, color: TD.muted(d)),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildSubjectStep(bool d) {
    if (_classes.isEmpty) {
      return const TEmpty(icon: Icons.arrow_back_rounded, title: "Add a class first", message: "Go back one step and add at least one class.");
    }
    return ListView(
      children: [
        TDropdown<String>(
          label: "Class",
          icon: Icons.class_rounded,
          items: [for (final c in _classes) c['name'].toString()],
          value: _selectedClassForSubject,
          onChanged: (val) => setState(() => _selectedClassForSubject = val),
        ),
        TSegmented(
          labels: const ['Compulsory', 'Elective'],
          index: _subjectType == 'Elective' ? 1 : 0,
          onChanged: (i) => setState(() => _subjectType = i == 0 ? 'Compulsory' : 'Elective'),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _subjectController,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: "Subject name", prefixIcon: Icon(Icons.book_rounded)),
                onSubmitted: (_) => _addSubject(),
              ),
            ),
            const SizedBox(width: 10),
            _addButton(d, _addSubject, "Add subject"),
          ],
        ),
        if (_selectedClassForSubject == null)
          const TEmpty(icon: Icons.touch_app_outlined, title: "Pick a class")
        else ...[
          _buildSubjectChipWrap(d, "Compulsory", 'Compulsory'),
          _buildSubjectChipWrap(d, "Elective", 'Elective'),
        ],
      ],
    );
  }

  Widget _buildSubjectChipWrap(bool d, String label, String type) {
    final subjects = _classSubjects.where((s) => s['class_name'] == _selectedClassForSubject && s['type'] == type).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TLabel("$label · ${subjects.length}"),
        if (subjects.isEmpty)
          Text("None added yet.", style: TD.u(d, size: 13))
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in subjects)
                TPill(
                  s['subject_name'],
                  small: true,
                  background: type == 'Compulsory' ? TD.mint(d) : TD.blue(d),
                  leading: Icon(Icons.close_rounded, size: 14, color: TD.danger(d)),
                  onTap: () => _removeSubject(s),
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildProfileStep(bool d) {
    return ListView(
      children: [
        Text("Last step: your school logo and address.", style: TD.u(d, size: 13.5)),
        const SizedBox(height: 16),
        Center(
          child: GestureDetector(
            onTap: _pickImage,
            child: Container(
              width: 132,
              height: 132,
              decoration: BoxDecoration(
                color: TD.blue(d),
                borderRadius: BorderRadius.circular(36),
                image: _webImage != null ? DecorationImage(image: MemoryImage(_webImage!), fit: BoxFit.cover) : null,
              ),
              child: _webImage == null ? Icon(Icons.add_a_photo_rounded, color: TD.ink(d), size: 36) : null,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Center(child: TPill(_webImage == null ? "Add logo" : "Change logo", small: true, onTap: _pickImage)),
        const SizedBox(height: 22),
        TextField(
          controller: _addressController,
          textCapitalization: TextCapitalization.words,
          maxLines: 3,
          decoration: const InputDecoration(labelText: "School address", prefixIcon: Icon(Icons.location_on_rounded)),
        ),
      ],
    );
  }

  Widget _buildBottomControls(bool d) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: Row(
        children: [
          if (_currentStep > 1) ...[
            Expanded(child: TButton("Back", secondary: true, onPressed: () => setState(() => _currentStep--))),
            const SizedBox(width: 10),
          ],
          Expanded(
            flex: 2,
            child: TButton(
              _currentStep == _totalSteps ? "Finish setup" : "Continue",
              icon: _currentStep == _totalSteps ? Icons.check_rounded : Icons.arrow_forward_rounded,
              loading: _isLoading,
              onPressed: _isLoading ? null : _nextStep,
            ),
          ),
        ],
      ),
    );
  }

  String _getStepTitle() {
    switch (_currentStep) {
      case 1:
        return "Session and term";
      case 2:
        return "Classes";
      case 3:
        return "Subjects";
      case 4:
        return "Logo and address";
      default:
        return "";
    }
  }

  void _nextStep() async {
    if (_currentStep == 1) {
      bool confirm = await _showSessionConfirmation();
      if (!confirm) return;
    }
    if (_currentStep < _totalSteps) {
      setState(() => _currentStep++);
    } else {
      _finishSetup();
    }
  }

  Future<bool> _showSessionConfirmation() {
    return showTConfirm(
      context,
      icon: Icons.lock_clock_rounded,
      title: "Lock this term?",
      message: "Setting $_selectedSession, $_selectedTerm is permanent.",
      confirmLabel: "Yes, lock it",
      cancelLabel: "Edit",
      barrierDismissible: false,
    );
  }
}
