import 'package:trideta_v2/services/holiday_gate.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/utils/resilient_request.dart';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/services/lookup_cache.dart';

class EndOfTermProceedingsScreen extends StatefulWidget {
  const EndOfTermProceedingsScreen({super.key});

  @override
  State<EndOfTermProceedingsScreen> createState() =>
      _EndOfTermProceedingsScreenState();
}

class _EndOfTermProceedingsScreenState extends State<EndOfTermProceedingsScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  bool _isLoading = true;
  bool _isAdvancing = false;
  HolidayGate? _gate;
  bool _confirmCheck = false;

  String? _schoolId;
  String _currentSession = "";
  String _currentTerm = "";
  String _nextTerm = "";

  @override
  void initState() {
    super.initState();
    _fetchSchoolStatus();
  }

  Future<void> _fetchSchoolStatus() async {
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;

      final profile = await _supabase
          .from('profiles')
          .select('school_id')
          .eq('id', user.id)
          .single();
      _schoolId = profile['school_id'];

      final school = await _supabase
          .from('schools')
          .select(
            'current_session, current_term, is_on_holiday, holiday_resumes_on, holiday_gate_enabled',
          )
          .eq('id', _schoolId!)
          .single();

      _currentSession = school['current_session'] ?? "";
      _currentTerm = school['current_term'] ?? "1st Term";
      _gate = HolidayGate.fromSchool(school);

      // Calculate the next term
      if (_currentTerm == '1st Term') {
        _nextTerm = '2nd Term';
      } else if (_currentTerm == '2nd Term') {
        _nextTerm = '3rd Term';
      } else {
        _nextTerm = 'End of Year'; // Will trigger the lock
      }

      if (mounted) setState(() => _isLoading = false);
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        showAuthErrorDialog("Failed to load school calendar data.");
      }
    }
  }

  // 🚨 ADVANCEMENT ENGINE
  Future<void> _advanceTerm() async {
    if (!_confirmCheck || _nextTerm == 'End of Year' || _schoolId == null) {
      return;
    }

    final confirmController = TextEditingController();
    final bool isConfirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setD) => TDialog(
              icon: Icons.fast_forward_rounded,
              danger: true,
              title: "Move to $_nextTerm?",
              message:
                  "The whole school moves to the $_nextTerm. Attendance, scores and report cards for the $_currentTerm are frozen. This cannot be undone. Type CONFIRM to continue.",
              content: TextField(
                controller: confirmController,
                textCapitalization: TextCapitalization.characters,
                autocorrect: false,
                onChanged: (_) => setD(() {}),
                decoration: const InputDecoration(hintText: "Type CONFIRM"),
              ),
              actions: [
                Expanded(
                  child: TButton("Cancel", secondary: true, height: 52, onPressed: () => Navigator.pop(ctx, false)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TButton(
                    "Move on",
                    danger: true,
                    height: 52,
                    onPressed: confirmController.text.trim().toUpperCase() == "CONFIRM"
                        ? () => Navigator.pop(ctx, true)
                        : null,
                  ),
                ),
              ],
            ),
          ),
        ) ??
        false;

    if (!isConfirmed) return;

    setState(() => _isAdvancing = true);

    try {
      // =======================================================================
      // 🚨 FINANCIAL ROLLOVER ENGINE
      // Converts any unpaid fees for the closing term into perpetual wallet debt.
      // =======================================================================
      // The database works out what each student still owes on this term's
      // fees (the same rule as the student profile and the debtors list) and
      // moves it to their wallet. The app no longer sends amounts.
      final List<Map<String, dynamic>> debits = [];

      // =======================================================================
      // 🚨 ONE ALL-OR-NOTHING STEP
      // The wallet debits and the new term are saved together by the database.
      // If the connection drops, nothing changes. Running it again after a
      // success changes nothing either, so nobody is charged twice.
      // =======================================================================
      final result = await retryIdempotent(
        () async => await _supabase.rpc(
          'apply_term_rollover',
          params: {
            'p_school_id': _schoolId,
            'p_session': _currentSession,
            'p_from_term': _currentTerm,
            'p_next_term': _nextTerm,
            'p_debits': debits,
          },
        ),
        timeout: const Duration(seconds: 45),
      );
      // New term and new balances: drop saved lookups, reload finance screens.
      FinanceSignal.changed();
      final bool alreadyAdvanced =
          result is Map && result['status'] == 'already_advanced';
      final int carriedStudents = result is Map
          ? ((result['students_updated'] ?? 0) as num).toInt()
          : 0;
      final double carriedTotal = result is Map
          ? ((result['total_carried'] ?? 0) as num).toDouble()
          : 0.0;
      final String carriedText = carriedStudents == 0
          ? "No student had unpaid fees for this term."
          : "Unpaid fees of ₦${carriedTotal.toStringAsFixed(2)} for $carriedStudents ${carriedStudents == 1 ? 'student were' : 'students were'} moved to past arrears.";

      if (mounted) {
        setState(() => _isAdvancing = false);
        showSuccessDialog(
          "Term Advanced Successfully",
          alreadyAdvanced
              ? "The school had already moved to the next term, so nothing was changed and nobody was charged twice."
              : "The school is now operating in the $_nextTerm of $_currentSession. Attendance, Grades, and Broadsheets have been reset for the new term. $carriedText",
          onOkay: () => Navigator.pop(context),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isAdvancing = false);
        showAuthErrorDialog(
          friendlyHolidayError(e) ??
              "Failed to advance term. Nothing was changed. Please check your connection and try again.",
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = TD.dark(context);
    if (_isLoading) return const TLoading(title: "End of term");

    final bool isLocked = _currentTerm == '3rd Term';
    final bool canRun = _confirmCheck && !_isAdvancing && (_gate?.canRun ?? true);

    return TPage(
      title: "End of term",
      bottom: isLocked
          ? null
          : TButton(
              _isAdvancing ? "Working…" : "Move to $_nextTerm",
              icon: Icons.fast_forward_rounded,
              loading: _isAdvancing,
              onPressed: canRun ? _advanceTerm : null,
            ),
      children: [
        TMaxWidth(
          maxWidth: 700,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              THero(
                color: isLocked ? TD.red(isDark) : TD.blue(isDark),
                label: "Now running",
                value: _currentTerm,
                caption: _currentSession,
                trailing: TChip(icon: isLocked ? Icons.lock_rounded : Icons.change_circle_rounded, size: 44),
              ),
              if (isLocked)
                const TNotice(
                  "The 3rd term is the last one. To close the year and promote students, use End of Year instead.",
                  title: "Use End of Year",
                  tone: TTone.danger,
                  icon: Icons.block_rounded,
                )
              else ...[
                TLabel("What happens when you move to $_nextTerm"),
                TGroup(
                  children: [
                    TRow(
                      leading: TChip(icon: Icons.ac_unit_rounded, size: 44, background: TD.blue(isDark)),
                      title: "Freeze this term",
                      subtitle: "Attendance, behaviour, scores and report cards for $_currentTerm are locked.",
                      subtitleLines: 3,
                    ),
                    TRow(
                      leading: TChip(icon: Icons.post_add_rounded, size: 44, background: TD.mint(isDark)),
                      title: "Fresh start",
                      subtitle: "Teachers get empty registers and score sheets for $_nextTerm.",
                      subtitleLines: 3,
                    ),
                    TRow(
                      leading: TChip(icon: Icons.account_balance_wallet_rounded, size: 44, background: TD.yellow(isDark)),
                      title: "Carry fees forward",
                      subtitle: "Unpaid fees for this term move to each student's past arrears.",
                      subtitleLines: 3,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                TCard(
                  color: _confirmCheck ? TD.mint(isDark) : TD.card(isDark),
                  onTap: () => setState(() => _confirmCheck = !_confirmCheck),
                  child: Row(
                    children: [
                      Checkbox(value: _confirmCheck, onChanged: (val) => setState(() => _confirmCheck = val!)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          "All report cards are published and I am ready to move the school to the next term.",
                          style: TD.t(isDark).copyWith(fontSize: 14, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_gate != null && !_gate!.canRun) HolidayGateBanner(gate: _gate!),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
