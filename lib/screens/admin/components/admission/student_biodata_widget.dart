import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/utils/input_kind.dart';

class StudentBiodataWidget extends StatelessWidget {
  final TextEditingController firstNameController;
  final TextEditingController middleNameController;
  final TextEditingController lastNameController;
  final TextEditingController dobController;
  final String selectedGender;
  final Function(String) onGenderChanged;
  final VoidCallback onDateTap;
  final Color primaryColor;
  final bool isDark;
  final Color cardColor;

  const StudentBiodataWidget({
    super.key,
    required this.firstNameController,
    required this.middleNameController,
    required this.lastNameController,
    required this.dobController,
    required this.selectedGender,
    required this.onGenderChanged,
    required this.onDateTap,
    required this.primaryColor,
    required this.isDark,
    required this.cardColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const TLabel("Student biodata"),
        TFieldPair(
          minFieldWidth: 200,
                    first: _buildTextField(
                firstNameController,
                "First Name",
                Icons.person_outline_rounded,
                oneWord: true,
              ),
          second: _buildTextField(
                middleNameController,
                "Middle Name",
                null,
                isRequired: false,
                oneWord: true,
              ),
        ),
        const SizedBox(height: 16),
        _buildTextField(
          lastNameController,
          "Surname (Last Name)",
          Icons.badge_outlined,
          oneWord: true,
        ),
        const SizedBox(height: 16),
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
          second: _buildDropdown(
                "Gender",
                ['Male', 'Female'],
                selectedGender,
                (v) => onGenderChanged(v!),
              ),
        ),
      ],
    );
  }

  Widget _buildTextField(
    TextEditingController ctrl,
    String label,
    IconData? icon, {
    bool isRequired = true,
    bool readOnly = false,
    VoidCallback? onTap,
    bool oneWord = false,
  }) {
    return TextFormField(
      controller: ctrl,
      keyboardType: InputKind.keyboard(label),
      textCapitalization: InputKind.caps(label),
      inputFormatters: oneWord
          ? [FilteringTextInputFormatter.deny(RegExp(r'\s'))]
          : InputKind.formatters(label),
      readOnly: readOnly,
      onTap: onTap,
      validator: isRequired
          ? (v) => v!.trim().isEmpty ? "Required field" : null
          : null,
      decoration: InputDecoration(
        labelText: label,
        helperText: oneWord ? "One name only, no spaces" : null,
        prefixIcon: icon != null ? Icon(icon, size: 20) : null,
      ),
    );
  }

  Widget _buildDropdown(
    String hint,
    List<String> items,
    String? value,
    Function(String?) onChanged,
  ) => TDropdown<String>(label: hint, items: items, value: value, onChanged: onChanged);
}
