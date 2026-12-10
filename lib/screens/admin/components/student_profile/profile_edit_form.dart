import 'dart:io';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/utils/input_kind.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';

class ProfileEditForm extends StatelessWidget {
  final Uint8List? webImage;
  final String displayImagePath;
  final VoidCallback onPickImage;
  final TextEditingController firstNameController;
  final TextEditingController middleNameController;
  final TextEditingController lastNameController;
  final TextEditingController dobController;
  final TextEditingController addressController;

  final String studentClass;
  final String selectedGender;
  final Function(String) onGenderChanged;
  final String selectedDepartment;
  final Function(String) onDepartmentChanged;
  final String studentCategory;
  final Function(String) onCategoryChanged;

  final VoidCallback onDateTap;
  final Color primaryColor;
  final Color cardColor;
  final Color textColor;
  final bool isDark;

  const ProfileEditForm({
    super.key,
    required this.webImage,
    required this.displayImagePath,
    required this.onPickImage,
    required this.firstNameController,
    required this.middleNameController,
    required this.lastNameController,
    required this.dobController,
    required this.addressController,
    required this.studentClass,
    required this.selectedGender,
    required this.onGenderChanged,
    required this.selectedDepartment,
    required this.onDepartmentChanged,
    required this.studentCategory,
    required this.onCategoryChanged,
    required this.onDateTap,
    required this.primaryColor,
    required this.cardColor,
    required this.textColor,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final bool isSeniorSecondary =
        studentClass.toUpperCase().contains("SS") &&
        !studentClass.toUpperCase().contains("JSS");
    const categories = [
      'Regular',
      'Transfer',
      'Scholarship',
      'Special',
      'Staff Child',
      'Orphan',
    ];

    final ImageProvider? img = webImage != null
        ? MemoryImage(webImage!)
        : (displayImagePath.isNotEmpty)
        ? (PhotoStore.isUsable(displayImagePath)
              ? PhotoStore.image(displayImagePath)
              : FileImage(File(displayImagePath)))
        : null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: TD.mint(d),
            borderRadius: BorderRadius.circular(32),
          ),
          child: Row(
            children: [
              GestureDetector(
                onTap: onPickImage,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    TAvatar(name: firstNameController.text, image: img, size: 76),
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: TD.ink(d),
                          shape: BoxShape.circle,
                          border: Border.all(color: TD.mint(d), width: 3),
                        ),
                        child: Icon(Icons.camera_alt_rounded, size: 14, color: TD.onInk(d)),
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
                    Text("Profile photo", style: TD.t(d)),
                    const SizedBox(height: 4),
                    Text("Tap the photo to change it.", style: TD.u(d, size: 13)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const TLabel("Student biodata"),
        TFieldPair(
          minFieldWidth: 200,
          first: _buildTextField(firstNameController, "First Name", Icons.badge_rounded),
          second: _buildTextField(middleNameController, "Middle Name", null, isRequired: false),
        ),
        const SizedBox(height: 12),
        _buildTextField(lastNameController, "Surname (Last Name)", Icons.badge_outlined),
        const SizedBox(height: 12),
        TFieldPair(
          minFieldWidth: 150,
          firstFlex: 3,
          secondFlex: 2,
          first: _buildTextField(
            dobController,
            "Date of Birth",
            Icons.cake_rounded,
            readOnly: true,
            onTap: onDateTap,
          ),
          second: _buildDropdown("Gender", ['Male', 'Female'], selectedGender, (v) => onGenderChanged(v!)),
        ),
        const SizedBox(height: 12),
        if (isSeniorSecondary)
          TFieldPair(
            minFieldWidth: 160,
            first: _buildDropdown(
              "Department",
              ['General', 'Science', 'Art', 'Commercial'],
              selectedDepartment,
              (v) => onDepartmentChanged(v!),
            ),
            second: _buildDropdown("Category", [...categories], studentCategory, (v) => onCategoryChanged(v!)),
          )
        else
          _buildDropdown("Category", [...categories], studentCategory, (v) => onCategoryChanged(v!)),
        const SizedBox(height: 12),
        _buildTextField(
          addressController,
          "Home Address",
          Icons.location_on_rounded,
          maxLines: 2,
          isRequired: false,
        ),
        const SizedBox(height: 16),
        TCard(
          color: TD.yellow(d),
          leading: TChip(icon: Icons.lock_outline_rounded, size: 40, color: TD.warning(d)),
          title: "Parent login is locked here",
          subtitle:
              "Parent email and phone are changed from \"Parent login\" on the profile, so brothers and sisters stay linked.",
        ),
      ],
    );
  }

  Widget _buildTextField(
    TextEditingController ctrl,
    String label,
    IconData? icon, {
    bool isRequired = true,
    int maxLines = 1,
    bool readOnly = false,
    VoidCallback? onTap,
  }) {
    return TextFormField(
      controller: ctrl,
      maxLines: maxLines,
      keyboardType: InputKind.keyboard(label, maxLines: maxLines),
      textCapitalization: InputKind.caps(label, maxLines: maxLines),
      inputFormatters: InputKind.formatters(label),
      readOnly: readOnly,
      onTap: onTap,
      validator: isRequired ? (v) => v!.trim().isEmpty ? "Required field" : null : null,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: icon != null ? Icon(icon, size: 20) : null,
      ),
    );
  }

  Widget _buildDropdown(
    String label,
    List<String> items,
    String? value,
    Function(String?) onChanged,
  ) {
    if (value != null && !items.contains(value)) items.add(value);
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      icon: const Icon(Icons.keyboard_arrow_down_rounded),
      items: items
          .map(
            (e) => DropdownMenuItem(
              value: e,
              child: Text(e, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          )
          .toList(),
      onChanged: onChanged,
    );
  }
}
