import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:trideta_v2/services/read_through.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:trideta_v2/utils/photo_crop.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/main.dart'; // To access isInteractingWithSystem

class AddStaffScreen extends StatefulWidget {
  const AddStaffScreen({super.key});

  @override
  State<AddStaffScreen> createState() => _AddStaffScreenState();
}

class _AddStaffScreenState extends State<AddStaffScreen> with AuthErrorHandler {
  final _formKey = GlobalKey<FormState>();
  final _supabase = Supabase.instance.client;

  // --- CONTROLLERS ---
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _designationController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  // --- STATE ---
  bool _isLoading = false;
  bool _isObscure1 = true;
  bool _isObscure2 = true;

  String _passwordStrength = "";
  Color _strengthColor = Colors.grey;
  bool _passwordsMatch = true;

  String _selectedRole = 'Teacher';

  XFile? _pickedFile;
  Uint8List? _webImage;

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _designationController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  // --- 1. PICK PASSPORT IMAGE WITH COMPRESSION ---
  Future<void> _pickImage() async {
    setState(() => isInteractingWithSystem = true);
    final ImagePicker picker = ImagePicker();

    // Auto-compression to prevent massive 5MB+ photos
    final XFile? image = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
      maxWidth: 1600,
      maxHeight: 1600,
    );

    setState(() => isInteractingWithSystem = false);

    if (image != null) {
      if (!mounted) return;
      // Crop and rotate (the phone's own cropper; see photo_crop.dart).
      final picked = await image.readAsBytes();
      if (!mounted) return;
      setState(() => isInteractingWithSystem = true);
      final Uint8List? bytes = await cropPhoto(context, picked);
      setState(() => isInteractingWithSystem = false);
      if (bytes == null) return;

      // Safety net: Reject if it somehow remains over 500KB
      if (bytes.lengthInBytes > 500 * 1024) {
        showAuthErrorDialog(
          "Image is too large. Please select a smaller photo.",
        );
        return;
      }

      setState(() {
        _pickedFile = image;
        _webImage = bytes;
      });
    }
  }

  // --- 2. PASSWORD LOGIC ---
  void _checkPasswordStrength(String val, Color primaryColor) {
    if (val.isEmpty) {
      setState(() => _passwordStrength = "");
      _checkMatch(_confirmPasswordController.text);
      return;
    }

    bool hasLetters = RegExp(r'[a-zA-Z]').hasMatch(val);
    bool hasNumbers = RegExp(r'[0-9]').hasMatch(val);
    bool hasSpecial = RegExp(r'[!@#\$&*~%]').hasMatch(val);

    if (val.length < 6) {
      _passwordStrength = "Too short (Min 6 characters)";
      _strengthColor = TD.danger(TD.dark(context));
    } else if (!hasLetters || !hasNumbers) {
      _passwordStrength = "Weak (Add letters & numbers)";
      _strengthColor = TD.warning(TD.dark(context));
    } else if (hasLetters && hasNumbers && !hasSpecial && val.length >= 6) {
      _passwordStrength = "Good Password";
      _strengthColor = TD.info(TD.dark(context));
    } else if (hasLetters && hasNumbers && hasSpecial && val.length >= 8) {
      _passwordStrength = "Strong Password";
      _strengthColor = TD.success(TD.dark(context));
    } else {
      _passwordStrength = "Good Password";
      _strengthColor = TD.info(TD.dark(context));
    }

    setState(() {});
    _checkMatch(_confirmPasswordController.text);
  }

  void _checkMatch(String val) {
    if (val.isEmpty) {
      setState(() => _passwordsMatch = true);
      return;
    }
    setState(() {
      _passwordsMatch = val == _passwordController.text;
    });
  }

  // --- 3. SUBMIT FORM (EDGE FUNCTION TRIGGER) ---
  Future<void> _saveStaff() async {
    if (!_formKey.currentState!.validate()) return;

    String pwd = _passwordController.text;
    if (pwd.length < 6) {
      showAuthErrorDialog("Password must be at least 6 characters.");
      return;
    }
    if (pwd != _confirmPasswordController.text) {
      showAuthErrorDialog("Passwords do not match.");
      return;
    }

    setState(() => _isLoading = true);

    try {
      final user = _supabase.auth.currentUser;
      final profile = await _supabase
          .from('profiles')
          .select('school_id')
          .eq('id', user!.id)
          .single();
      final schoolId = profile['school_id'];

      String? avatarUrl;

      // Upload image if selected
      if (_pickedFile != null && _webImage != null) {
        final fileExt = _pickedFile!.name.split('.').last;
        final fileName =
            'staff_${DateTime.now().millisecondsSinceEpoch}.$fileExt';

        final path = '$schoolId/$fileName';

        // Storing inside staff_passports bucket
        avatarUrl = await PhotoStore.upload(
          bytes: _webImage!,
          kind: PhotoStore.kindStaff,
          schoolId: schoolId.toString(),
          legacyPath: path,
        );
      }

      // 🚨 PERFECTLY ALIGNED EDGE FUNCTION TRIGGER 🚨
      await _supabase.functions.invoke(
        'create-staff-account',
        body: {
          'email': _emailController.text.trim(),
          'password': _passwordController.text.trim(),
          'first_name': _firstNameController.text.trim(),
          'last_name': _lastNameController.text.trim(),
          'school_id': schoolId,
          'role': _selectedRole.toLowerCase(),
          'phone': _phoneController.text.trim(),
          'designation': _designationController.text.trim(),
          'passport_url': avatarUrl,
        },
      );

      if (mounted) {
        ReadThrough.invalidateAll(); // staff lists changed
        setState(() => _isLoading = false);
        showSuccessDialog(
          "Staff Added",
          "Successfully registered ${_firstNameController.text} as a $_selectedRole.",
          onOkay: () =>
              Navigator.pop(context, true), // Returns true to refresh list
        );
      }
    } on FunctionException catch (e) {
      setState(() => _isLoading = false);
      showAuthErrorDialog("Server Error: ${e.details ?? e.reasonPhrase}");
    } catch (e) {
      setState(() => _isLoading = false);
      String errorMsg = e.toString();
      if (errorMsg.contains("already registered") ||
          errorMsg.contains("User already exists")) {
        errorMsg = "An account with this email already exists.";
      }
      showAuthErrorDialog("Failed to add staff: $errorMsg");
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = TD.dark(context);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 6),
              child: THeader(title: "Add staff"),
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
                        children: _formChildren(isDark),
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

  List<Widget> _formChildren(bool isDark) {
    final bool wide = MediaQuery.of(context).size.width > 700;
    return [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: TD.purple(isDark), borderRadius: BorderRadius.circular(32)),
        child: Row(
          children: [
            GestureDetector(
              onTap: _pickImage,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  TAvatar(
                    name: _firstNameController.text.isEmpty ? "+" : _firstNameController.text,
                    image: _webImage != null ? MemoryImage(_webImage!) : null,
                    size: 76,
                  ),
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: TD.ink(isDark),
                        shape: BoxShape.circle,
                        border: Border.all(color: TD.purple(isDark), width: 3),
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
                  Text("Staff photo", style: TD.t(isDark).copyWith(fontSize: 16)),
                  const SizedBox(height: 4),
                  Text("Tap to add a clear face photo. It appears on their staff ID.", style: TD.u(isDark, size: 13)),
                ],
              ),
            ),
          ],
        ),
      ),
      const TLabel("Job"),
      TDropdown<String>(
        label: "Role",
        icon: Icons.work_outline_rounded,
        items: const ['Teacher', 'Bursar'],
        value: _selectedRole,
        onChanged: (v) => setState(() => _selectedRole = v!),
      ),
      _buildTextField(_designationController, "Title (e.g. Head of Science)", Icons.badge_outlined, isDark, isRequired: false),
      const TLabel("Personal details"),
      TFieldPair(
        minFieldWidth: wide ? 200 : 10000,
        first: _buildTextField(_firstNameController, "First name", Icons.person_outline_rounded, isDark),
        second: _buildTextField(_lastNameController, "Last name", Icons.person_outline_rounded, isDark),
      ),
      _buildTextField(_phoneController, "Phone number", Icons.phone_outlined, isDark, isNumber: true),
      const TLabel("Sign-in"),
      _buildTextField(_emailController, "Email address", Icons.email_outlined, isDark, isEmail: true),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          controller: _passwordController,
          obscureText: _isObscure1,
          onChanged: (val) => _checkPasswordStrength(val, TD.ink(isDark)),
          validator: (v) {
            if (v!.isEmpty) return "Required";
            if (v.length < 6) return "Use at least 6 characters";
            return null;
          },
          decoration: InputDecoration(
            labelText: "Password",
            prefixIcon: const Icon(Icons.lock_outline_rounded),
            suffixIcon: IconButton(
              icon: Icon(_isObscure1 ? Icons.visibility_off_rounded : Icons.visibility_rounded),
              onPressed: () => setState(() => _isObscure1 = !_isObscure1),
            ),
            helperText: _passwordStrength.isEmpty ? null : _passwordStrength,
            helperStyle: TextStyle(color: _strengthColor, fontWeight: FontWeight.w600),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          controller: _confirmPasswordController,
          obscureText: _isObscure2,
          onChanged: _checkMatch,
          validator: (v) => v!.isEmpty ? "Required" : null,
          decoration: InputDecoration(
            labelText: "Confirm password",
            prefixIcon: const Icon(Icons.lock_outline_rounded),
            suffixIcon: IconButton(
              icon: Icon(_isObscure2 ? Icons.visibility_off_rounded : Icons.visibility_rounded),
              onPressed: () => setState(() => _isObscure2 = !_isObscure2),
            ),
            helperText: (!_passwordsMatch && _confirmPasswordController.text.isNotEmpty) ? "Passwords do not match" : null,
            helperStyle: TextStyle(color: TD.danger(isDark), fontWeight: FontWeight.w600),
          ),
        ),
      ),
      const SizedBox(height: 16),
      TButton("Add staff", icon: Icons.person_add_alt_1_rounded, loading: _isLoading, onPressed: _isLoading ? null : _saveStaff),
    ];
  }

  Widget _buildTextField(
    TextEditingController ctrl,
    String label,
    IconData? icon,
    bool isDark, {
    bool isRequired = true,
    bool isEmail = false,
    bool isNumber = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: ctrl,
        textCapitalization: (isEmail || isNumber) ? TextCapitalization.none : TextCapitalization.words,
        keyboardType: isEmail ? TextInputType.emailAddress : (isNumber ? TextInputType.phone : TextInputType.text),
        inputFormatters: isNumber ? [FilteringTextInputFormatter.digitsOnly] : null,
        validator: isRequired ? (v) => v!.trim().isEmpty ? "Required" : null : null,
        decoration: InputDecoration(labelText: label, prefixIcon: icon != null ? Icon(icon) : null),
      ),
    );
  }
}
