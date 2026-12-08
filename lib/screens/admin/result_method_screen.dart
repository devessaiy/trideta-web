import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/services/read_through.dart';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/utils/db_messages.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';

import 'result_computation_screen.dart' show ScorePart;

/// Premium (Premium and Enterprise plans): how a subject's score is made up,
/// e.g. "1st CA + 2nd CA + Exam". The database checks the plan and that the
/// marks add up to 100; this screen only helps the admin choose.
class ResultMethodScreen extends StatefulWidget {
  const ResultMethodScreen({super.key});

  @override
  State<ResultMethodScreen> createState() => _ResultMethodScreenState();
}

enum _Preset { standard, twoCa }

class _ResultMethodScreenState extends State<ResultMethodScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  bool _isLoading = true;
  bool _isSaving = false;
  String? _loadError;

  String? _schoolId;
  bool _isAdmin = false;
  bool _hasFeature = false;
  int _scoresThisTerm = 0;
  String _session = '';
  String _term = '';

  _Preset _preset = _Preset.standard;
  _Preset _savedPreset = _Preset.standard;
  List<ScorePart> _savedParts = ScorePart.standard;

  // "1st CA + 2nd CA + Exam": which score column each part is kept in.
  static const _twoCaKeys = ['ca_assignment', 'ca_midterm', 'exam_score'];
  final _labelCtrls = [
    TextEditingController(text: '1st CA'),
    TextEditingController(text: '2nd CA'),
    TextEditingController(text: 'Exam'),
  ];
  final _maxCtrls = [
    TextEditingController(text: '20'),
    TextEditingController(text: '20'),
    TextEditingController(text: '60'),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [..._labelCtrls, ..._maxCtrls]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) throw Exception('Not signed in');
      final profile = await _supabase
          .from('profiles')
          .select('school_id, role')
          .eq('id', user.id)
          .single();
      _schoolId = profile['school_id'] as String?;
      _isAdmin = (profile['role'] ?? '').toString().toLowerCase() == 'admin';
      if (_schoolId == null) throw Exception('No school');

      final school = await _supabase
          .from('schools')
          .select('current_session, current_term, result_method')
          .eq('id', _schoolId!)
          .single();
      _session = (school['current_session'] ?? '').toString();
      _term = (school['current_term'] ?? '').toString();

      final feature = await _supabase.rpc(
        'school_has_feature',
        params: {'p_school_id': _schoolId, 'p_feature': 'result_methods'},
      );
      _hasFeature = feature == true;

      final scored = await _supabase
          .from('exam_scores')
          .select('id')
          .eq('school_id', _schoolId!)
          .eq('academic_session', _session)
          .eq('term', _term)
          .gt('total_score', 0)
          .limit(1000);
      _scoresThisTerm = (scored as List).length;

      final method = school['result_method'];
      final parts = method is Map ? method['parts'] : null;
      _savedParts = ScorePart.fromJson(parts);
      _savedPreset = _Preset.standard;
      if (parts is List && parts.length == 3) {
        final keys = _savedParts.map((p) => p.key).toList();
        if (keys.join(',') == _twoCaKeys.join(',')) {
          _savedPreset = _Preset.twoCa;
          for (var i = 0; i < 3; i++) {
            _labelCtrls[i].text = _savedParts[i].label;
            _maxCtrls[i].text = _fmt(_savedParts[i].max);
          }
        }
      }
      _preset = _savedPreset;
    } catch (e) {
      _loadError = 'Could not load the result method. Pull down or tap retry.';
    }
    if (mounted) setState(() => _isLoading = false);
  }

  String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  double get _twoCaTotal => _maxCtrls.fold(
    0.0,
    (s, c) => s + (double.tryParse(c.text.trim()) ?? 0),
  );

  /// The problem with the "1st CA + 2nd CA + Exam" entries, or null if fine.
  String? get _twoCaProblem {
    for (var i = 0; i < 3; i++) {
      final label = _labelCtrls[i].text.trim();
      if (label.isEmpty || label.length > 20) {
        return 'Each part needs a name of 1 to 20 letters.';
      }
      final max = double.tryParse(_maxCtrls[i].text.trim());
      if (max == null || max <= 0) {
        return 'Each part needs a maximum mark above 0.';
      }
    }
    if (_twoCaTotal != 100) {
      return 'The maximum marks must add up to 100 (now ${_fmt(_twoCaTotal)}).';
    }
    return null;
  }

  Future<void> _save() async {
    if (!_isAdmin || _schoolId == null) return;
    if (_preset == _Preset.twoCa && _twoCaProblem != null) {
      showAuthErrorDialog(_twoCaProblem!);
      return;
    }
    if (_scoresThisTerm > 0) {
      showAuthErrorDialog(
        "Scores have already been entered for $_term ($_session), so the result method can't be changed now: "
        "the scores already entered were marked out of the old maximums. "
        "Change it at the start of a new term, before any scores are entered. "
        "For help, contact Trideta IT Support.",
      );
      return;
    }

    final Map<String, dynamic>? method = _preset == _Preset.standard
        ? null
        : {
            'parts': [
              for (var i = 0; i < 3; i++)
                {
                  'key': _twoCaKeys[i],
                  'label': _labelCtrls[i].text.trim(),
                  'max': double.parse(_maxCtrls[i].text.trim()),
                },
            ],
          };

    setState(() => _isSaving = true);
    try {
      await _supabase
          .from('schools')
          .update({'result_method': method})
          .eq('id', _schoolId!)
          .timeout(const Duration(seconds: 20));
      // Score screens re-read the parts instead of using the cached ones.
      ReadThrough.invalidateAll();
      if (!mounted) return;
      showSuccessDialog(
        'Result Method Saved',
        _preset == _Preset.standard
            ? 'Scores will be entered as Attendance (5), Assignment (10), Mid-Term (25) and Exam (60).'
            : 'Scores will be entered as ${[for (var i = 0; i < 3; i++) '${_labelCtrls[i].text.trim()} (${_maxCtrls[i].text.trim()})'].join(' + ')}.',
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      if (isPremiumRequired(e)) {
        showAuthErrorDialog(
          '${friendlyDbMessage(e)} Contact Trideta to upgrade your plan.',
        );
      } else if (e is PostgrestException) {
        showAuthErrorDialog(friendlyDbMessage(e));
      } else {
        showAuthErrorDialog(
          'The result method could not be saved. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC);
    final cardColor = isDark ? const Color(0xFF1E1E1E) : Colors.white;
    final textColor = isDark ? Colors.white : const Color(0xFF1A1A2E);
    final primaryColor = Theme.of(context).primaryColor;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: const Text(
          'Result Method',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        backgroundColor: bgColor,
        foregroundColor: textColor,
        elevation: 0,
        centerTitle: true,
      ),
      body: _isLoading
          ? Center(child: TridetaLoader(color: primaryColor))
          : _loadError != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_loadError!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  TextButton(onPressed: _load, child: const Text('RETRY')),
                ],
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              color: primaryColor,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      Text(
                        'Choose how each subject score is made up. Every part is '
                        'entered by the subject teacher and the parts add up to 100.',
                        style: TextStyle(
                          color: textColor.withValues(alpha: 0.7),
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (!_hasFeature) _notice(
                        Icons.workspace_premium_rounded,
                        Colors.amber.shade700,
                        'Custom result methods are available on the Premium and '
                        'Enterprise plans. Your school uses the Standard method. '
                        'Contact Trideta to upgrade.',
                      ),
                      if (_hasFeature && _scoresThisTerm > 0) _notice(
                        Icons.lock_clock_rounded,
                        Colors.orange,
                        'Scores have already been entered for $_term ($_session). '
                        'The method can be changed at the start of a new term, '
                        'before any scores are entered.',
                      ),
                      if (!_isAdmin) _notice(
                        Icons.info_outline_rounded,
                        Colors.blueGrey,
                        'Only the school admin can change the result method.',
                      ),
                      _presetCard(
                        _Preset.standard,
                        'Standard',
                        'Attendance (5) + Assignment (10) + Mid-Term (25) + Exam (60)',
                        cardColor,
                        textColor,
                        primaryColor,
                      ),
                      const SizedBox(height: 12),
                      _presetCard(
                        _Preset.twoCa,
                        '1st CA + 2nd CA + Exam',
                        'Two continuous assessments and an exam. Edit the names and marks below.',
                        cardColor,
                        textColor,
                        primaryColor,
                      ),
                      if (_preset == _Preset.twoCa) ...[
                        const SizedBox(height: 12),
                        _twoCaEditor(cardColor, textColor),
                      ],
                      const SizedBox(height: 24),
                      SizedBox(
                        height: 50,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryColor,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: _canEdit && !_isSaving ? _save : null,
                          child: _isSaving
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text(
                                  'SAVE RESULT METHOD',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  /// Saving is offered only to the admin of a Premium school before any score
  /// of the term is entered (the database enforces the plan in any case).
  bool get _canEdit => _isAdmin && _hasFeature && _scoresThisTerm == 0;

  Widget _notice(IconData icon, Color color, String text) => Container(
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: color.withValues(alpha: 0.4)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
      ],
    ),
  );

  Widget _presetCard(
    _Preset value,
    String title,
    String subtitle,
    Color cardColor,
    Color textColor,
    Color primaryColor,
  ) {
    final selected = _preset == value;
    return Material(
      color: cardColor,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _canEdit ? () => setState(() => _preset = value) : null,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? primaryColor : Colors.grey.withValues(alpha: 0.3),
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: selected ? primaryColor : Colors.grey,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title + (_savedPreset == value ? '  (in use)' : ''),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: textColor.withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _twoCaEditor(Color cardColor, Color textColor) {
    final problem = _twoCaProblem;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          for (var i = 0; i < 3; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _labelCtrls[i],
                      enabled: _canEdit,
                      maxLength: 20,
                      decoration: const InputDecoration(
                        labelText: 'Name',
                        counterText: '',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _maxCtrls[i],
                      enabled: _canEdit,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Max mark',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              problem ?? 'Total: ${_fmt(_twoCaTotal)} of 100',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: problem == null ? Colors.green : Colors.redAccent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
