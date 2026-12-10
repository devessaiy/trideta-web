import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/utils/input_kind.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:url_launcher/url_launcher.dart'; // 🚨 NEW IMPORT FOR PRIVACY LINK

// 🚨 MODULAR IMPORTS
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/screens/auth/login_screen.dart';
import 'package:trideta_v2/services/auth_service.dart';

class SchoolRegistrationScreen extends StatefulWidget {
  const SchoolRegistrationScreen({super.key});

  @override
  State<SchoolRegistrationScreen> createState() =>
      _SchoolRegistrationScreenState();
}

class _SchoolRegistrationScreenState extends State<SchoolRegistrationScreen>
    with AuthErrorHandler {
  final _formKey = GlobalKey<FormState>();
  final _schoolNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();

  // Password Controllers
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  // Backend Service
  final _authService = AuthService();
  bool _isLoading = false;

  // Google registration mode (email comes from the verified Google account)
  bool _googleMode = false;
  bool _keepSession = false; // true once the school was created
  String _googleEmail = '';

  // Privacy Agreement State
  bool _isAgreed = false;
  bool _isFreeTierAgreed = false;

  // Password State Variables
  bool _isObscure1 = true;
  bool _isObscure2 = true;
  String _passwordStrength = "";
  Color _strengthColor = Colors.transparent;
  String _matchStatus = "";
  Color _matchColor = Colors.transparent;

  @override
  void initState() {
    super.initState();
    // Web: returning from Google's page with a session but no profile yet
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _resumeGoogleIfSignedIn(),
    );
  }

  @override
  void dispose() {
    // Leaving mid-way must never leave a half-registered Google session behind
    if (_googleMode && !_keepSession) {
      _authService.signOutSession();
    }
    _schoolNameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _checkPasswordStrength(String password) {
    setState(() {
      if (password.isEmpty) {
        _passwordStrength = "";
        _strengthColor = Colors.transparent;
      } else if (password.length < 6) {
        _passwordStrength = "Weak (Too Short)";
        _strengthColor = Colors.red;
      } else if (!RegExp(r'[A-Z]').hasMatch(password) ||
          !RegExp(r'[0-9]').hasMatch(password)) {
        _passwordStrength = "Medium (Add Uppercase & Number)";
        _strengthColor = Colors.orange;
      } else {
        _passwordStrength = "Strong";
        _strengthColor = Colors.green;
      }
    });
    _checkPasswordMatch(_confirmPasswordController.text);
  }

  void _checkPasswordMatch(String confirmPassword) {
    setState(() {
      if (confirmPassword.isEmpty) {
        _matchStatus = "";
        _matchColor = Colors.transparent;
      } else if (confirmPassword == _passwordController.text) {
        _matchStatus = "Passwords Match ✓";
        _matchColor = Colors.green;
      } else {
        _matchStatus = "Passwords do not match";
        _matchColor = Colors.red;
      }
    });
  }

  void _showPrivacyDialog() {
    showDialog(
      context: context,
      builder: (context) => _buildPrivacyAgreement(context),
    );
  }

  void _showFreeTierDialog() {
    showDialog(
      context: context,
      builder: (context) => _buildFreeTierAgreement(context),
    );
  }

  Future<void> _handleRegistration() async {
    if (!_formKey.currentState!.validate()) return;
    if (_passwordController.text != _confirmPasswordController.text) {
      showAuthErrorDialog("Passwords do not match. Please verify.");
      return;
    }
    if (!_isAgreed) {
      showAuthErrorDialog(
        "You must agree to the Terms & Privacy Policy to register.",
      );
      return;
    }
    if (!_isFreeTierAgreed) {
      showAuthErrorDialog(
        "You must acknowledge the Free Trial Limitations to register.",
      );
      return;
    }

    setState(() => _isLoading = true);

    String formattedPhone = _phoneController.text.trim().replaceAll(' ', '');
    if (formattedPhone.startsWith('0')) {
      formattedPhone = '+234${formattedPhone.substring(1)}';
    } else if (!formattedPhone.startsWith('+')) {
      formattedPhone = '+234$formattedPhone';
    }

    try {
      String? error = await _authService.registerSchool(
        schoolName: _schoolNameController.text.trim(),
        email: _emailController.text.trim(),
        phone: formattedPhone,
        password: _passwordController.text,
      );

      if (error == null) {
        if (mounted) {
          showSuccessDialog(
            "Registration Successful!",
            "Your school has been registered. Log in and take a live photo at the school so Trideta can verify it.",
          );
          Future.delayed(const Duration(seconds: 2), () {
            if (mounted) {
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (_) => const LoginScreen()),
              );
            }
          });
        }
      } else {
        setState(() => _isLoading = false);
        showAuthErrorDialog(error);
      }
    } catch (e) {
      setState(() => _isLoading = false);
      showAuthErrorDialog(e.toString());
    }
  }

  Future<void> _resumeGoogleIfSignedIn() async {
    final email = _authService.currentEmail;
    if (email == null || _googleMode) return;
    if (await _authService.currentUserHasProfile()) return;
    if (!mounted) return;
    setState(() {
      _googleMode = true;
      _googleEmail = email;
      _emailController.text = email;
    });
  }

  Future<void> _startGoogle() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);

    final error = await _authService.signInWithGoogle(forRegistration: true);
    if (!mounted) return;

    if (error == AuthService.googleCancelled) {
      setState(() => _isLoading = false);
      return;
    }
    if (error != null) {
      setState(() => _isLoading = false);
      showAuthErrorDialog(error);
      return;
    }

    // Existing account? Then just sign in. A second account is never created.
    if (await _authService.currentUserHasProfile()) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      showSuccessDialog(
        "Welcome back!",
        "This Google account already has a Trideta account, so we are signing you in instead of creating a new school.",
      );
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => const LoginScreen()),
          );
        }
      });
      return;
    }

    final email = _authService.currentEmail ?? '';
    if (!mounted) return;
    setState(() {
      _googleMode = true;
      _googleEmail = email;
      _emailController.text = email;
      _isLoading = false;
    });
  }

  Future<void> _cancelGoogleMode() async {
    await _authService.signOutSession();
    if (!mounted) return;
    setState(() {
      _googleMode = false;
      _googleEmail = '';
      _emailController.clear();
    });
  }

  Future<bool> _confirmNewSchool() async {
    return showTConfirm(
      context,
      icon: Icons.domain_add_rounded,
      title: "Create a new school?",
      message:
          "You are about to create a brand-new school account with $_googleEmail.\n\nParents and teachers do not register here. Their school adds them, and they sign in from the login screen.",
      confirmLabel: "Yes, create school",
      barrierDismissible: false,
    );
  }

  Future<void> _handleGoogleRegistration() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_isAgreed) {
      showAuthErrorDialog(
        "You must agree to the Terms & Privacy Policy to register.",
      );
      return;
    }
    if (!_isFreeTierAgreed) {
      showAuthErrorDialog(
        "You must acknowledge the Free Trial Limitations to register.",
      );
      return;
    }

    final confirmed = await _confirmNewSchool();
    if (!confirmed || !mounted) return;

    setState(() => _isLoading = true);

    String formattedPhone = _phoneController.text.trim().replaceAll(' ', '');
    if (formattedPhone.startsWith('0')) {
      formattedPhone = '+234${formattedPhone.substring(1)}';
    } else if (!formattedPhone.startsWith('+')) {
      formattedPhone = '+234$formattedPhone';
    }

    try {
      final error = await _authService.registerSchoolWithGoogle(
        schoolName: _schoolNameController.text.trim(),
        phone: formattedPhone,
      );

      if (error == null) {
        _keepSession = true;
        if (mounted) {
          showSuccessDialog(
            "Registration Successful!",
            "Your school has been registered. Next, take a live photo at the school so Trideta can verify it.",
          );
          Future.delayed(const Duration(seconds: 2), () {
            if (mounted) {
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (_) => const LoginScreen()),
              );
            }
          });
        }
      } else {
        if (mounted) setState(() => _isLoading = false);
        showAuthErrorDialog(error);
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
      showAuthErrorDialog(e.toString());
    }
  }

  /// Strength and match colours shown as theme tones (readable in both modes).
  TTone _toneOf(Color c) {
    if (c == Colors.red) return TTone.danger;
    if (c == Colors.orange) return TTone.warning;
    if (c == Colors.green) return TTone.success;
    return TTone.info;
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);

    return TPage(
      title: "Register school",
      children: [
        TMaxWidth(
          maxWidth: 520,
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                THero(
                  color: TD.mint(d),
                  label: "New school",
                  value: "Create your admin account",
                  caption: "Parents and teachers don't register here. Their school adds them.",
                  trailing: const TChip(icon: Icons.domain_add_rounded, size: 48),
                ),
                if (!_googleMode) ...[
                  TButton(
                    "Register with Google",
                    icon: Icons.g_mobiledata_rounded,
                    secondary: true,
                    onPressed: _isLoading ? null : _startGoogle,
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(child: Divider(color: TD.line(d))),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text("or fill in the form", style: TD.u(d, size: 12.5)),
                      ),
                      Expanded(child: Divider(color: TD.line(d))),
                    ],
                  ),
                  const SizedBox(height: 14),
                ] else ...[
                  TCard(
                    color: TD.blue(d),
                    icon: Icons.verified_user_rounded,
                    title: "Signed in with Google",
                    subtitle: _googleEmail,
                    trailing: TPill("Change", small: true, background: TD.card(d), onTap: _isLoading ? null : _cancelGoogleMode),
                  ),
                  const SizedBox(height: 6),
                ],
                const TLabel("School"),
                _buildTextField(
                  controller: _schoolNameController,
                  label: "Full school name",
                  icon: Icons.account_balance_rounded,
                  validator: (val) => val == null || val.length < 5 ? 'Enter a valid school name (min 5 chars)' : null,
                ),
                const SizedBox(height: 12),
                _buildTextField(
                  controller: _emailController,
                  readOnly: _googleMode,
                  label: "Official school email",
                  icon: Icons.email_rounded,
                  inputType: TextInputType.emailAddress,
                  validator: (val) => val == null || !val.contains('@') ? 'Enter a valid email address' : null,
                ),
                const SizedBox(height: 12),
                _buildTextField(
                  controller: _phoneController,
                  label: "Admin phone number",
                  icon: Icons.phone_rounded,
                  inputType: TextInputType.phone,
                  validator: (val) => val == null || val.length < 10 ? 'Enter a valid phone number' : null,
                ),
                if (!_googleMode) ...[
                  const TLabel("Password"),
                  TextFormField(
                    controller: _passwordController,
                    obscureText: _isObscure1,
                    onChanged: _checkPasswordStrength,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.lock_rounded),
                      suffixIcon: IconButton(
                        icon: Icon(_isObscure1 ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                        onPressed: () => setState(() => _isObscure1 = !_isObscure1),
                      ),
                      labelText: "Admin password",
                    ),
                    validator: (val) => val == null || val.length < 6 ? 'Password must be at least 6 characters' : null,
                  ),
                  if (_passwordStrength.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Align(alignment: Alignment.centerLeft, child: TTag(_passwordStrength, tone: _toneOf(_strengthColor))),
                    ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _confirmPasswordController,
                    obscureText: _isObscure2,
                    onChanged: _checkPasswordMatch,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.lock_clock_rounded),
                      suffixIcon: IconButton(
                        icon: Icon(_isObscure2 ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                        onPressed: () => setState(() => _isObscure2 = !_isObscure2),
                      ),
                      labelText: "Confirm password",
                    ),
                  ),
                  if (_matchStatus.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Align(alignment: Alignment.centerLeft, child: TTag(_matchStatus, tone: _toneOf(_matchColor))),
                    ),
                ],
                const TLabel("Agreements"),
                TGroup(
                  children: [
                    _agreeRow(
                      value: _isAgreed,
                      onChanged: (v) => setState(() => _isAgreed = v),
                      lead: "I agree to the ",
                      link: "Privacy policy",
                      onLink: _showPrivacyDialog,
                    ),
                    _agreeRow(
                      value: _isFreeTierAgreed,
                      onChanged: (v) => setState(() => _isFreeTierAgreed = v),
                      lead: "I accept the ",
                      link: "Free tier limits",
                      onLink: _showFreeTierDialog,
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                TButton(
                  "Register school",
                  icon: Icons.check_rounded,
                  loading: _isLoading,
                  onPressed: _isLoading ? null : (_googleMode ? _handleGoogleRegistration : _handleRegistration),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _agreeRow({
    required bool value,
    required ValueChanged<bool> onChanged,
    required String lead,
    required String link,
    required VoidCallback onLink,
  }) {
    final d = TD.dark(context);
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          children: [
            Checkbox(
              value: value,
              activeColor: TD.ink(d),
              checkColor: TD.onInk(d),
              onChanged: (v) => onChanged(v ?? false),
            ),
            Expanded(
              child: Wrap(
                children: [
                  Text(lead, style: TextStyle(fontSize: 14, color: TD.ink(d))),
                  GestureDetector(
                    onTap: onLink,
                    child: Text(
                      link,
                      style: TextStyle(fontSize: 14, color: TD.ink(d), fontWeight: FontWeight.w800, decoration: TextDecoration.underline),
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

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    TextInputType inputType = TextInputType.text,
    bool readOnly = false,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      readOnly: readOnly,
      keyboardType: inputType,
      textCapitalization: inputType == TextInputType.text ? InputKind.caps(label) : TextCapitalization.none,
      decoration: InputDecoration(prefixIcon: Icon(icon), labelText: label),
      validator: validator,
    );
  }

  Widget _buildPrivacyAgreement(BuildContext context) {
    final d = TD.dark(context);
    return TDialog(
      icon: Icons.privacy_tip_rounded,
      iconBackground: TD.blue(d),
      title: "Terms and privacy policy",
      message:
          "By registering your school on Trideta, you agree to our Terms of Service and Privacy Policy, which set out how we handle your school's data, messages and security.",
      content: Center(
        child: TPill(
          "Read the full policy",
          leading: const Icon(Icons.open_in_new_rounded, size: 15),
          onTap: () async {
            final Uri url = Uri.parse('https://trideta.vercel.app/privacy-policy.html');
            if (await canLaunchUrl(url)) {
              await launchUrl(url, mode: LaunchMode.externalApplication);
            } else if (context.mounted) {
              showAuthErrorDialog("Could not open the privacy policy link.");
            }
          },
        ),
      ),
      actions: [Expanded(child: TButton("I understand", height: 52, onPressed: () => Navigator.pop(context)))],
    );
  }

  Widget _buildFreeTierAgreement(BuildContext context) {
    final d = TD.dark(context);
    return TDialog(
      icon: Icons.star_outline_rounded,
      iconBackground: TD.yellow(d),
      title: "Free tier limits",
      message: "Your school starts on the Free tier. It has these limits:",
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TGroup(
            color: TD.bg(d),
            children: [
              _buildLimitItem(Icons.people_rounded, "Up to 50 students"),
              _buildLimitItem(Icons.storage_rounded, "500 MB data storage"),
              _buildLimitItem(Icons.message_rounded, "No mass SMS messaging"),
              _buildLimitItem(Icons.support_agent_rounded, "Standard support response times"),
            ],
          ),
          const SizedBox(height: 10),
          Text("You can upgrade to Premium at any time from the admin dashboard to lift these limits.", style: TD.u(d, size: 13)),
        ],
      ),
      actions: [Expanded(child: TButton("I understand", height: 52, onPressed: () => Navigator.pop(context)))],
    );
  }

  Widget _buildLimitItem(IconData icon, String text) => TRow(icon: icon, title: text, chevron: false);
}
