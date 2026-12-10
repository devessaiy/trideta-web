import 'dart:async';
import 'package:trideta_v2/utils/input_kind.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

// ============================================================================
// 1. REQUEST OTP SCREEN
// ============================================================================
class ForgotPasswordScreen extends StatefulWidget {
  final String initialEmail;
  static DateTime? globalLastOtpRequestTime;
  static String? globalLastOtpRequestEmail;

  const ForgotPasswordScreen({super.key, required this.initialEmail});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen>
    with AuthErrorHandler {
  late TextEditingController _emailController;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  void _showRateLimitCountdownDialog(int initialSeconds) {
    Timer? dialogTimer;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        int secondsLeft = initialSeconds;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            dialogTimer ??= Timer.periodic(const Duration(seconds: 1), (t) {
              if (secondsLeft > 0) {
                setDialogState(() => secondsLeft--);
              } else {
                t.cancel();
                if (Navigator.canPop(ctx)) Navigator.pop(ctx);
              }
            });
            final d = TD.dark(context);
            return TDialog(
              icon: Icons.timer_rounded,
              iconBackground: TD.yellow(d),
              title: "Please wait",
              message: "You recently asked for a code. Please wait before asking for another one.",
              content: Center(
                child: Text("00:${secondsLeft.toString().padLeft(2, '0')}", style: TD.h(d, size: 34)),
              ),
              actions: [
                Expanded(
                  child: TButton(
                    "Got it",
                    height: 52,
                    onPressed: () {
                      dialogTimer?.cancel();
                      Navigator.pop(ctx);
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    ).then((_) => dialogTimer?.cancel());
  }

  Future<void> _requestOTP() async {
    final email = _emailController.text.trim();
    if (email.isEmpty) {
      showAuthErrorDialog("Please enter your Login ID first.");
      return;
    }

    // 🚨 REQUIREMENT 3: ADMIN INTERCEPT FOR PHONE LOGINS
    final isPhoneLogin = !email.contains('@');

    if (isPhoneLogin) {
      // Phone logins cannot be reset by SMS: send them to the school admin.
      await showTNotice(
        context,
        icon: Icons.admin_panel_settings_rounded,
        title: "Ask your school admin",
        message: "For security, phone number logins cannot be reset by SMS.\n\nPlease contact your school administrator to reset your password.",
        buttonLabel: "Got it",
      );
      return;
    }

    if (ForgotPasswordScreen.globalLastOtpRequestTime != null &&
        ForgotPasswordScreen.globalLastOtpRequestEmail == email) {
      final secondsPassed = DateTime.now()
          .difference(ForgotPasswordScreen.globalLastOtpRequestTime!)
          .inSeconds;
      if (secondsPassed < 60) {
        showSuccessDialog(
          "Code Already Sent",
          "We recently sent a code. Please check your inbox and spam folder.",
          onOkay: () {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(
                builder: (_) => OtpVerificationScreen(email: email),
              ),
            );
          },
        );
        return;
      }
    }

    bool? proceed = await showTSheet<bool>(
      context,
      builder: (ctx) {
        final d = TD.dark(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text("Which account?", style: TD.h(d, size: 20)),
            const SizedBox(height: 14),
            TGroup(
              color: TD.bg(d),
              children: [
                TRow(
                  leading: TChip(icon: Icons.admin_panel_settings_rounded, background: TD.blue(d)),
                  title: "School staff account",
                  subtitle: "Admin, bursar or teacher",
                  onTap: () => Navigator.pop(ctx, true),
                ),
                TRow(
                  leading: TChip(icon: Icons.family_restroom_rounded, background: TD.mint(d)),
                  title: "Parent account",
                  onTap: () => Navigator.pop(ctx, true),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const TNotice(
              "If you use this email for both a staff and a parent account, the new password works for both.",
              tone: TTone.info,
              icon: Icons.info_outline_rounded,
            ),
          ],
        );
      },
    );

    if (proceed != true) return;

    setState(() => _isLoading = true);
    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(email);
      ForgotPasswordScreen.globalLastOtpRequestTime = DateTime.now();
      ForgotPasswordScreen.globalLastOtpRequestEmail = email;

      if (mounted) {
        setState(() => _isLoading = false);
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => OtpVerificationScreen(email: email),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        if (e.toString().toLowerCase().contains("rate limit")) {
          _showRateLimitCountdownDialog(60);
        } else {
          showAuthErrorDialog(e.toString());
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return TPage(
      title: "Reset password",
      children: [
        TMaxWidth(
          maxWidth: 500,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              THero(
                color: TD.blue(d),
                label: "Forgot your password?",
                value: "We'll send a code",
                caption: "Enter the email you log in with. Phone number logins are reset by the school admin.",
                trailing: const TChip(icon: Icons.lock_reset_rounded, size: 48),
              ),
              TextField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: "Email or phone number", prefixIcon: Icon(Icons.person_outline_rounded)),
              ),
              const SizedBox(height: 20),
              TButton("Send recovery code", icon: Icons.send_rounded, loading: _isLoading, onPressed: _isLoading ? null : _requestOTP),
            ],
          ),
        ),
      ],
    );
  }
}

// ============================================================================
// 2. VERIFY OTP SCREEN
// ============================================================================
class OtpVerificationScreen extends StatefulWidget {
  final String email;
  const OtpVerificationScreen({super.key, required this.email});

  @override
  State<OtpVerificationScreen> createState() => _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends State<OtpVerificationScreen>
    with AuthErrorHandler {
  String _otpCode = "";
  bool _isLoading = false;
  Timer? _timer;
  int _start = 60;

  @override
  void initState() {
    super.initState();
    if (ForgotPasswordScreen.globalLastOtpRequestTime != null) {
      final secondsPassed = DateTime.now()
          .difference(ForgotPasswordScreen.globalLastOtpRequestTime!)
          .inSeconds;
      _start = 60 - secondsPassed;
      if (_start < 0) _start = 0;
    }
    if (_start > 0) _startTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (Timer timer) {
      if (_start == 0) {
        setState(() => timer.cancel());
      } else {
        setState(() => _start--);
      }
    });
  }

  Future<void> _resendCode() async {
    setState(() => _isLoading = true);
    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(widget.email);
      ForgotPasswordScreen.globalLastOtpRequestTime = DateTime.now();
      ForgotPasswordScreen.globalLastOtpRequestEmail = widget.email;

      if (mounted) {
        showSuccessDialog(
          "Code Resent",
          "A new 6-digit code has been sent to ${widget.email}.",
        );
        setState(() => _start = 60);
        _startTimer();
      }
    } catch (e) {
      if (mounted) showAuthErrorDialog(e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _verifyCode() async {
    if (_otpCode.length != 6) {
      showAuthErrorDialog("Please enter all 6 digits of the code we sent you.");
      return;
    }

    setState(() => _isLoading = true);
    try {
      await Supabase.instance.client.auth.verifyOTP(
        type: OtpType.recovery,
        token: _otpCode,
        email: widget.email,
      );
      if (mounted) {
        setState(() => _isLoading = false);
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const SetNewPasswordScreen()),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog(e.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return TPage(
      title: "Enter code",
      children: [
        TMaxWidth(
          maxWidth: 500,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              THero(
                color: TD.mint(d),
                label: "Check your email",
                value: "6-digit code",
                caption: "We sent it to ${widget.email}. Look in spam too.",
                trailing: const TChip(icon: Icons.mark_email_read_rounded, size: 48),
              ),
              Stack(
                children: [
                  Row(
                    children: List.generate(6, (index) {
                      final bool isFilled = _otpCode.length > index;
                      final bool isNext = _otpCode.length == index;
                      return Expanded(
                        child: Container(
                          height: 62,
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: isFilled ? TD.mint(d) : TD.card(d),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: isNext ? TD.ink(d) : Colors.transparent, width: 2),
                          ),
                          child: Text(isFilled ? _otpCode[index] : "", style: TD.h(d, size: 24)),
                        ),
                      );
                    }),
                  ),
                  Positioned.fill(
                    child: TextField(
                      maxLength: 6,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      inputFormatters: InputKind.digits,
                      cursorColor: Colors.transparent,
                      style: const TextStyle(color: Colors.transparent),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        counterText: "",
                      ),
                      onChanged: (val) => setState(() => _otpCode = val),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Center(
                child: _start > 0
                    ? TPill("Resend code in 00:${_start.toString().padLeft(2, '0')}", leading: const Icon(Icons.timer_outlined, size: 15))
                    : TPill("Resend code", leading: const Icon(Icons.refresh_rounded, size: 15), onTap: _isLoading ? null : _resendCode),
              ),
              const SizedBox(height: 20),
              TButton("Verify code", icon: Icons.verified_rounded, loading: _isLoading, onPressed: _isLoading ? null : _verifyCode),
            ],
          ),
        ),
      ],
    );
  }
}

// ============================================================================
// 3. CREATE NEW PASSWORD SCREEN
// ============================================================================
class SetNewPasswordScreen extends StatefulWidget {
  const SetNewPasswordScreen({super.key});

  @override
  State<SetNewPasswordScreen> createState() => _SetNewPasswordScreenState();
}

class _SetNewPasswordScreenState extends State<SetNewPasswordScreen>
    with AuthErrorHandler {
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _isObscure1 = true;
  bool _isObscure2 = true;
  bool _isLoading = false;

  String _passwordStrength = "";
  Color _strengthColor = Colors.transparent;

  String _matchStatus = "";
  Color _matchColor = Colors.transparent;

  @override
  void dispose() {
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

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
      _strengthColor = Colors.red;
    } else if (!hasLetters || !hasNumbers) {
      _passwordStrength = "Weak (Add letters & numbers)";
      _strengthColor = Colors.orange;
    } else if (hasLetters && hasNumbers && !hasSpecial && val.length >= 6) {
      _passwordStrength = "Good Password";
      _strengthColor = primaryColor;
    } else if (hasLetters && hasNumbers && hasSpecial && val.length >= 8) {
      _passwordStrength = "Strong Password";
      _strengthColor = Colors.green;
    } else {
      _passwordStrength = "Good Password";
      _strengthColor = primaryColor;
    }

    setState(() {});
    _checkMatch(_confirmPasswordController.text);
  }

  void _checkMatch(String val) {
    if (val.isEmpty) {
      setState(() => _matchStatus = "");
      return;
    }
    if (val == _newPasswordController.text) {
      _matchStatus = "Passwords match";
      _matchColor = Colors.green;
    } else {
      _matchStatus = "Passwords do not match";
      _matchColor = Colors.red;
    }
    setState(() {});
  }

  Future<void> _updatePassword() async {
    String newPassword = _newPasswordController.text.trim();
    String confirmPassword = _confirmPasswordController.text.trim();

    if (newPassword.length < 6 ||
        !RegExp(r'[a-zA-Z]').hasMatch(newPassword) ||
        !RegExp(r'[0-9]').hasMatch(newPassword)) {
      showAuthErrorDialog("Please enter a valid, strong password.");
      return;
    }
    if (newPassword != confirmPassword) {
      showAuthErrorDialog("The passwords do not match.");
      return;
    }

    setState(() => _isLoading = true);
    try {
      await Supabase.instance.client.auth.updateUser(
        UserAttributes(password: newPassword),
      );
      await Supabase.instance.client.auth.signOut();
      if (mounted) {
        setState(() => _isLoading = false);
        showSuccessDialog(
          "Password Updated!",
          "Your password has been changed successfully. You can now log in securely.",
          onOkay: () =>
              Navigator.of(context).popUntil((route) => route.isFirst),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog(e.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final Color primaryColor = TD.ink(d);
    return TPage(
      title: "New password",
      showBack: false,
      children: [
        TMaxWidth(
          maxWidth: 500,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              THero(
                color: TD.purple(d),
                label: "Secure your account",
                value: "Choose a new password",
                caption: "At least 6 characters, with letters and numbers.",
                trailing: const TChip(icon: Icons.lock_reset_rounded, size: 48),
              ),
              TextField(
                controller: _newPasswordController,
                obscureText: _isObscure1,
                onChanged: (v) => _checkPasswordStrength(v, primaryColor),
                decoration: InputDecoration(
                  labelText: "New password",
                  prefixIcon: const Icon(Icons.lock_reset_rounded),
                  suffixIcon: IconButton(
                    icon: Icon(_isObscure1 ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                    onPressed: () => setState(() => _isObscure1 = !_isObscure1),
                  ),
                ),
              ),
              if (_passwordStrength.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(alignment: Alignment.centerLeft, child: TTag(_passwordStrength, tone: _toneOf(_strengthColor))),
                ),
              const SizedBox(height: 14),
              TextField(
                controller: _confirmPasswordController,
                obscureText: _isObscure2,
                onChanged: _checkMatch,
                decoration: InputDecoration(
                  labelText: "Confirm password",
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(
                    icon: Icon(_isObscure2 ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                    onPressed: () => setState(() => _isObscure2 = !_isObscure2),
                  ),
                ),
              ),
              if (_matchStatus.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(alignment: Alignment.centerLeft, child: TTag(_matchStatus, tone: _toneOf(_matchColor))),
                ),
              const SizedBox(height: 24),
              TButton("Update password", icon: Icons.check_rounded, loading: _isLoading, onPressed: _isLoading ? null : _updatePassword),
            ],
          ),
        ),
      ],
    );
  }

  /// Strength and match colours shown as theme tones (readable in both modes).
  TTone _toneOf(Color c) {
    if (c == Colors.red) return TTone.danger;
    if (c == Colors.orange) return TTone.warning;
    if (c == Colors.green) return TTone.success;
    return TTone.info;
  }
}
