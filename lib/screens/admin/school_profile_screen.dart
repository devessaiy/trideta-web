import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:flutter/foundation.dart'; // Required for kIsWeb and Uint8List
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:trideta_v2/main.dart'; // 🚨 Imports your global 'isInteractingWithSystem'

class SchoolProfileScreen extends StatefulWidget {
  const SchoolProfileScreen({super.key});

  @override
  State<SchoolProfileScreen> createState() => _SchoolProfileScreenState();
}

class _SchoolProfileScreenState extends State<SchoolProfileScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  // 🚨 Removed the hardcoded tridetaBlue here!

  bool _isLoading = true;
  bool _isSaving = false;
  String? _schoolId;

  // Form Controllers
  final _nameController = TextEditingController();
  final _addressController = TextEditingController();
  final _emailController = TextEditingController(); // 🚨 NEW
  final _phoneController = TextEditingController(); // 🚨 NEW

  // Image Data
  String? _currentLogoUrl;
  XFile? _pickedFile;
  Uint8List? _webImage;

  @override
  void initState() {
    super.initState();
    _fetchSchoolProfile();
  }

  @override
  void dispose() {
    // 🚨 Added dispose to prevent memory leaks with the new controllers
    _nameController.dispose();
    _addressController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  // --- 1. FETCH EXACT DATA USED BY HOME SCREEN ---
  Future<void> _fetchSchoolProfile() async {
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
            .select(
              'name, address, contact_email, contact_phone, logo_url',
            ) // 🚨 NEW: Added email & phone
            .eq('id', _schoolId!)
            .single();

        if (mounted) {
          setState(() {
            _nameController.text = school['name'] ?? '';
            _addressController.text = school['address'] ?? '';
            _emailController.text = school['contact_email'] ?? ''; // 🚨 NEW
            _phoneController.text = school['contact_phone'] ?? ''; // 🚨 NEW
            _currentLogoUrl = school['logo_url'];
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog("Failed to load profile data.");
      }
    }
  }

  // --- 2. THE "HALL PASS" IMAGE PICKER ---
  Future<void> _pickImage() async {
    // 🚨 HALL PASS: Tell the app's security timer we are opening the OS Gallery
    isInteractingWithSystem = true;

    try {
      final ImagePicker picker = ImagePicker();
      final XFile? image = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
      );

      if (image != null) {
        final bytes = await image.readAsBytes();
        setState(() {
          _pickedFile = image;
          _webImage = bytes; // Use bytes for universal display (Web/Mobile)
        });
      }
    } catch (e) {
      debugPrint("Image Picker Error: $e");
    } finally {
      // 🚨 HALL PASS RETURNED: We are back in the app
      isInteractingWithSystem = false;
    }
  }

  // --- 3. SAVE TO DATABASE & CLOUD STORAGE ---
  Future<void> _saveProfile() async {
    if (_nameController.text.trim().isEmpty) {
      showAuthErrorDialog("School Name cannot be empty.");
      return;
    }

    setState(() => _isSaving = true);

    try {
      String? finalLogoUrl = _currentLogoUrl;

      // If a new image was picked, upload it to the 'school_logos' bucket
      if (_pickedFile != null && _webImage != null) {
        final fileExt = _pickedFile!.name.split('.').last;
        final fileName =
            'logo_${_schoolId}_${DateTime.now().millisecondsSinceEpoch}.$fileExt';
        final path = 'logos/$fileName';

        try {
          finalLogoUrl = await PhotoStore.upload(
            bytes: _webImage!,
            kind: PhotoStore.kindLogo,
            schoolId: _schoolId.toString(),
            legacyPath: path,
          );
        } catch (storageError) {
          if (storageError.toString().contains("bucket not found")) {
            throw "Storage bucket 'school_logos' is missing. Please contact TriDeta support.";
          }
          rethrow;
        }
      }

      // Update the main schools table (This is what the Home Screen reads from)
      await _supabase
          .from('schools')
          .update({
            'name': _nameController.text.trim(),
            'address': _addressController.text.trim(),
            'contact_email': _emailController.text.trim(), // 🚨 NEW
            'contact_phone': _phoneController.text.trim(), // 🚨 NEW
            'logo_url': finalLogoUrl,
          })
          .eq('id', _schoolId!);

      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("School Profile Updated!"),),
        );
        Navigator.pop(context); // Return to settings menu
      }
    } catch (e) {
      setState(() => _isSaving = false);
      showAuthErrorDialog(
        "Failed to update profile. Ensure your internet connection is active.",
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = TD.dark(context);
    if (_isLoading) return const TLoading(title: "School profile");

    final ImageProvider? logo = _webImage != null
        ? MemoryImage(_webImage!)
        : (_currentLogoUrl != null ? PhotoStore.image(_currentLogoUrl!) : null);

    return TPage(
      title: "School profile",
      bottom: TButton("Save changes", icon: Icons.check_rounded, loading: _isSaving, onPressed: _isSaving ? null : _saveProfile),
      children: [
        TMaxWidth(
          maxWidth: 640,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(color: TD.blue(isDark), borderRadius: BorderRadius.circular(32)),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: _pickImage,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          TAvatar(name: _nameController.text.isEmpty ? "S" : _nameController.text, image: logo, size: 80),
                          Positioned(
                            right: -2,
                            bottom: -2,
                            child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: TD.ink(isDark),
                                shape: BoxShape.circle,
                                border: Border.all(color: TD.blue(isDark), width: 3),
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
                          Text("School logo", style: TD.t(isDark).copyWith(fontSize: 16)),
                          const SizedBox(height: 4),
                          Text("Tap to change. It appears on report cards, receipts and IDs.", style: TD.u(isDark, size: 13)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const TLabel("School name"),
              TextField(
                controller: _nameController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: "School name", prefixIcon: Icon(Icons.account_balance_rounded)),
              ),
              const TLabel("Contact and address"),
              TextField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: "Official email", prefixIcon: Icon(Icons.email_outlined)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: "Phone", prefixIcon: Icon(Icons.phone_outlined)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _addressController,
                textCapitalization: TextCapitalization.words,
                maxLines: 3,
                decoration: const InputDecoration(labelText: "Address", prefixIcon: Icon(Icons.location_on_outlined)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
