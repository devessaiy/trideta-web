import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/utils/input_kind.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:flutter/services.dart';

class ParentRoutingWidget extends StatelessWidget {
  final bool usePhoneAsLogin;
  final Function(bool) onLoginMethodChanged;
  final bool isExistingParentFound;

  final TextEditingController parentNameController;
  final TextEditingController parentEmailController;
  final TextEditingController loginPhoneController;
  final TextEditingController parentPhoneController;
  final TextEditingController addressController;
  final TextEditingController parentPasswordController;
  final TextEditingController parentConfirmPasswordController;

  final bool isObscure1;
  final bool isObscure2;
  final Function(bool) onObscure1Changed;
  final Function(bool) onObscure2Changed;

  final bool pwdHasMinLength;
  final bool pwdHasNumber;
  final bool pwdMatch;
  final Function(String) onParentLoginChanged;

  final Color primaryColor;
  final bool isDark;
  final Color cardColor;
  final Color textColor;

  const ParentRoutingWidget({
    super.key,
    required this.usePhoneAsLogin,
    required this.onLoginMethodChanged,
    required this.isExistingParentFound,
    required this.parentNameController,
    required this.parentEmailController,
    required this.loginPhoneController,
    required this.parentPhoneController,
    required this.addressController,
    required this.parentPasswordController,
    required this.parentConfirmPasswordController,
    required this.isObscure1,
    required this.isObscure2,
    required this.onObscure1Changed,
    required this.onObscure2Changed,
    required this.pwdHasMinLength,
    required this.pwdHasNumber,
    required this.pwdMatch,
    required this.onParentLoginChanged,
    required this.primaryColor,
    required this.isDark,
    required this.cardColor,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TLabel("Parent / guardian"),
        TSegmented(
          labels: const ["Email login", "Phone login"],
          index: usePhoneAsLogin ? 1 : 0,
          onChanged: (i) => onLoginMethodChanged(i == 1),
        ),
        const SizedBox(height: 14),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SizeTransition(sizeFactor: animation, child: child),
          ),
          child: usePhoneAsLogin ? _buildPhoneLoginFields() : _buildEmailLoginFields(),
        ),
        const SizedBox(height: 12),
        if (isExistingParentFound)
          const TNotice(
            "Name filled in from the existing parent account. No new password is needed.",
            title: "Parent account found",
            tone: TTone.success,
            icon: Icons.verified_user_rounded,
          ),
        _buildTextField(
          parentNameController,
          "Parent Full Name",
          Icons.account_circle_rounded,
          readOnly: isExistingParentFound,
        ),
        const SizedBox(height: 12),
        _buildTextField(addressController, "Home Address", Icons.location_on_rounded, maxLines: 2),
        if (!isExistingParentFound) ...[
          const TLabel("Parent app password"),
          _buildPasswordField(parentPasswordController, "Create Parent Password", isObscure1, onObscure1Changed),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _trackerChip("6+ characters", pwdHasMinLength),
              _trackerChip("A number", pwdHasNumber),
              _trackerChip("Passwords match", pwdMatch),
            ],
          ),
          const SizedBox(height: 10),
          _buildPasswordField(parentConfirmPasswordController, "Confirm Password", isObscure2, onObscure2Changed),
        ],
      ],
    );
  }

  Widget _trackerChip(String label, bool isValid) => TTag(
    label,
    tone: isValid ? TTone.success : TTone.neutral,
    icon: isValid ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
  );

  Widget _buildEmailLoginFields() {
    return Column(
      key: const ValueKey('email_login'),
      children: [
        _buildTextField(
          parentEmailController,
          "Parent Login Email",
          Icons.email_rounded,
          onChanged: onParentLoginChanged,
        ),
        const SizedBox(height: 12),
        _buildTextField(
          parentPhoneController,
          "Contact Phone Number (Optional)",
          Icons.phone_rounded,
          isRequired: false,
        ),
      ],
    );
  }

  Widget _buildPhoneLoginFields() {
    return Column(
      key: const ValueKey('phone_login'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: loginPhoneController,
          keyboardType: TextInputType.phone,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: onParentLoginChanged,
          validator: (v) => v!.trim().isEmpty ? "Phone required for login" : null,
          decoration: InputDecoration(
            labelText: "Login Phone Number",
            hintText: "08012345678",
            prefixIcon: Padding(
              padding: const EdgeInsets.fromLTRB(18, 15, 10, 15),
              child: Text(
                "+234",
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: TD.ink(isDark)),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        const TNotice(
          "Parents will log in with this number exactly as entered.",
          tone: TTone.warning,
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
    Function(String)? onChanged,
  }) {
    return TextFormField(
      controller: ctrl,
      maxLines: maxLines,
      keyboardType: InputKind.keyboard(label, maxLines: maxLines),
      textCapitalization: InputKind.caps(label, maxLines: maxLines),
      inputFormatters: InputKind.formatters(label),
      readOnly: readOnly,
      onChanged: onChanged,
      validator: isRequired ? (v) => v!.trim().isEmpty ? "Required field" : null : null,
      style: readOnly ? TextStyle(color: TD.muted(isDark)) : null,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: icon != null ? Icon(icon, size: 20) : null,
        suffixIcon: readOnly ? const Icon(Icons.lock_outline_rounded, size: 18) : null,
      ),
    );
  }

  Widget _buildPasswordField(
    TextEditingController ctrl,
    String label,
    bool isObscure,
    Function(bool) onToggle,
  ) {
    return TextFormField(
      controller: ctrl,
      obscureText: isObscure,
      validator: (v) {
        if (v!.isEmpty) return "Password required";
        if (v.length < 6) return "Must be at least 6 chars";
        if (ctrl == parentConfirmPasswordController && v != parentPasswordController.text) {
          return "Passwords do not match";
        }
        return null;
      },
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(Icons.lock_rounded, size: 20),
        suffixIcon: IconButton(
          icon: Icon(isObscure ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 20),
          onPressed: () => onToggle(!isObscure),
        ),
      ),
    );
  }
}
