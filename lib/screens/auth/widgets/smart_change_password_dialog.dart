import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

class SmartChangePasswordDialog extends StatefulWidget {
  const SmartChangePasswordDialog({super.key});

  @override
  State<SmartChangePasswordDialog> createState() =>
      _SmartChangePasswordDialogState();
}

class _SmartChangePasswordDialogState extends State<SmartChangePasswordDialog> {
  final _newPasswordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();

  bool _isSaving = false;
  bool _obscureNew = true;
  bool _obscureConfirm = true;

  // Live Tracking States
  double _strength = 0.0;
  String _strengthLabel = "Weak";
  bool _passwordsMatch = false;

  @override
  void initState() {
    super.initState();
    _newPasswordCtrl.addListener(_evaluatePassword);
    _confirmPasswordCtrl.addListener(_evaluatePassword);
  }

  @override
  void dispose() {
    _newPasswordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    super.dispose();
  }

  void _evaluatePassword() {
    String pass = _newPasswordCtrl.text;
    String confirm = _confirmPasswordCtrl.text;

    // 1. Calculate Strength
    double score = 0;
    if (pass.length >= 8) score += 0.25; // Length
    if (RegExp(r'[A-Z]').hasMatch(pass)) score += 0.25; // Uppercase
    if (RegExp(r'[0-9]').hasMatch(pass)) score += 0.25; // Number
    if (RegExp(r'[!@#\$&*~`%\^()_\-+=|{}\[\]:;\"<>,.?\/]').hasMatch(pass)) {
      score += 0.25; // Special Char
    }

    String label = "Weak";

    if (pass.isEmpty) {
      score = 0;
      label = "Enter a password";
    } else if (score <= 0.25) {
      label = "Weak";
    } else if (score <= 0.5) {
      label = "Fair";
    } else if (score <= 0.75) {
      label = "Good";
    } else {
      label = "Strong";
    }

    setState(() {
      _strength = score;
      _strengthLabel = label;
      _passwordsMatch = pass.isNotEmpty && pass == confirm;
    });
  }

  Future<void> _updatePassword() async {
    if (_strength < 0.75 || !_passwordsMatch) {
      return; // Prevent weak/mismatched submissions
    }

    setState(() => _isSaving = true);
    try {
      await Supabase.instance.client.auth.updateUser(
        UserAttributes(password: _newPasswordCtrl.text),
      );
      if (mounted) {
        Navigator.pop(context);
        showTSnack(context, "Password updated.");
      }
    } catch (e) {
      setState(() => _isSaving = false);
      if (mounted) {
        showTSnack(context, "Could not update the password: $e", error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final TTone tone = switch (_strengthLabel) {
      'Strong' => TTone.success,
      'Good' => TTone.info,
      'Fair' => TTone.warning,
      'Enter a password' => TTone.neutral,
      _ => TTone.danger,
    };

    return TDialog(
      icon: Icons.lock_reset_rounded,
      iconBackground: TD.yellow(d),
      title: "Change password",
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _newPasswordCtrl,
            obscureText: _obscureNew,
            decoration: InputDecoration(
              labelText: "New password",
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              suffixIcon: IconButton(
                icon: Icon(_obscureNew ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                onPressed: () => setState(() => _obscureNew = !_obscureNew),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: LinearProgressIndicator(
                    value: _strength,
                    backgroundColor: TD.chip(d),
                    valueColor: AlwaysStoppedAnimation<Color>(TD.toneFg(tone, d)),
                    minHeight: 8,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              TTag(_strengthLabel, tone: tone),
            ],
          ),
          const SizedBox(height: 6),
          Text("Use 8+ characters with a capital letter, a number and a symbol.", style: TD.u(d, size: 12)),
          const SizedBox(height: 14),
          TextField(
            controller: _confirmPasswordCtrl,
            obscureText: _obscureConfirm,
            decoration: InputDecoration(
              labelText: "Confirm password",
              prefixIcon: const Icon(Icons.check_circle_outline_rounded),
              suffixIcon: _confirmPasswordCtrl.text.isNotEmpty
                  ? Icon(
                      _passwordsMatch ? Icons.check_circle_rounded : Icons.cancel_rounded,
                      color: _passwordsMatch ? TD.success(d) : TD.danger(d),
                    )
                  : IconButton(
                      icon: Icon(_obscureConfirm ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                      onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
                    ),
            ),
          ),
        ],
      ),
      actions: [
        Expanded(child: TButton("Cancel", secondary: true, height: 52, onPressed: _isSaving ? null : () => Navigator.pop(context))),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: TButton(
            "Update",
            height: 52,
            loading: _isSaving,
            onPressed: (_isSaving || _strength < 0.75 || !_passwordsMatch) ? null : _updatePassword,
          ),
        ),
      ],
    );
  }
}
