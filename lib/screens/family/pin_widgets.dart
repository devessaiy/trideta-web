import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/services/family_profiles.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// 4 dots and a number pad. [onComplete] gets the 4 digits; return an error
/// to show (the dots clear), or null when done.
class PinPad extends StatefulWidget {
  final String title;
  final String? subtitle;
  final Future<String?> Function(String pin) onComplete;
  final Widget? below;
  const PinPad({super.key, required this.title, this.subtitle, required this.onComplete, this.below});

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _pin = '';
  String? _error;
  bool _busy = false;

  Future<void> _tap(String key) async {
    if (_busy) return;
    HapticFeedback.selectionClick();
    setState(() {
      _error = null;
      if (key == '<') {
        if (_pin.isNotEmpty) _pin = _pin.substring(0, _pin.length - 1);
      } else if (_pin.length < 4) {
        _pin += key;
      }
    });
    if (_pin.length < 4) return;
    setState(() => _busy = true);
    final error = await widget.onComplete(_pin);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (error != null) {
        _error = error;
        _pin = '';
        HapticFeedback.heavyImpact();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    Widget key(String k) {
      final child = k == '<'
          ? Icon(Icons.backspace_outlined, color: TD.ink(d))
          : Text(k, style: TD.h(d, size: 26));
      return Padding(
        padding: const EdgeInsets.all(6),
        child: Material(
          color: k == '<' ? Colors.transparent : TD.card(d),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => _tap(k),
            child: SizedBox(width: 72, height: 72, child: Center(child: child)),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.title, textAlign: TextAlign.center, style: TD.h(d, size: 20)),
        if (widget.subtitle != null) ...[
          const SizedBox(height: 4),
          Text(widget.subtitle!, textAlign: TextAlign.center, style: TD.u(d, size: 13.5)),
        ],
        const SizedBox(height: 18),
        SizedBox(
          height: 24,
          child: _busy
              ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: TD.ink(d)))
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < 4; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        margin: const EdgeInsets.symmetric(horizontal: 9),
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < _pin.length ? TD.ink(d) : Colors.transparent,
                          border: Border.all(color: _error != null ? TD.danger(d) : TD.ink(d), width: 2),
                        ),
                      ),
                  ],
                ),
        ),
        SizedBox(
          height: 36,
          child: Center(
            child: Text(_error ?? '',
                textAlign: TextAlign.center, style: TextStyle(color: TD.danger(d), fontSize: 13.5, fontWeight: FontWeight.w600)),
          ),
        ),
        for (final row in const [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9'], ['', '0', '<']])
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [for (final k in row) k.isEmpty ? const SizedBox(width: 84, height: 84) : key(k)],
          ),
        if (widget.below != null) ...[const SizedBox(height: 6), widget.below!],
      ],
    );
  }
}

/// Text for a wrong PIN or answer.
String familyCheckMessage(FamilyCheck c, {bool answer = false}) {
  if ((c.lockedMinutes ?? 0) > 0) {
    return 'Too many wrong tries. Try again in ${c.lockedMinutes} minutes.';
  }
  final left = c.attemptsLeft ?? 0;
  return '${answer ? 'That answer is not right' : 'Wrong PIN'}. $left ${left == 1 ? 'try' : 'tries'} left.';
}

const familyQuestions = [
  'What is your favourite food?',
  'What is the name of your best friend?',
  'What is the name of your first school?',
  'What town were you born in?',
  "What is your mother's first name?",
];

/// Creates or changes a profile's PIN and security question.
///
/// * First time, or after the school reset it: no [ticket], no current PIN.
/// * After answering the security question: pass [ticket].
/// * Changing it: [askCurrent] asks for the current PIN first.
///
/// Returns true when saved.
Future<bool> showPinSetup(
  BuildContext context, {
  required FamilyProfile profile,
  String? ticket,
  bool askCurrent = false,
  String? currentQuestion,
}) async {
  final saved = await showTSheet<bool>(
    context,
    builder: (_) => _PinSetupSheet(profile: profile, ticket: ticket, askCurrent: askCurrent, currentQuestion: currentQuestion),
  );
  return saved == true;
}

class _PinSetupSheet extends StatefulWidget {
  final FamilyProfile profile;
  final String? ticket;
  final bool askCurrent;
  final String? currentQuestion;
  const _PinSetupSheet({required this.profile, this.ticket, this.askCurrent = false, this.currentQuestion});

  @override
  State<_PinSetupSheet> createState() => _PinSetupSheetState();
}

class _PinSetupSheetState extends State<_PinSetupSheet> {
  // 0 = current PIN, 1 = new PIN, 2 = repeat, 3 = question
  late int _step = widget.askCurrent ? 0 : 1;
  String? _current;
  String _pin = '';
  late String? _question = widget.currentQuestion != null && familyQuestions.contains(widget.currentQuestion)
      ? widget.currentQuestion
      : (widget.currentQuestion != null ? 'own' : null);
  late final _own = TextEditingController(
      text: widget.currentQuestion != null && !familyQuestions.contains(widget.currentQuestion) ? widget.currentQuestion : '');
  final _answer = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _own.dispose();
    _answer.dispose();
    super.dispose();
  }

  String get _who => widget.profile.isParent ? 'your' : "${widget.profile.name}'s";

  Future<void> _save() async {
    final q = _question == 'own' ? _own.text.trim() : (_question ?? '');
    if (q.length < 5) {
      setState(() => _error = 'Pick a question, or write your own.');
      return;
    }
    if (_answer.text.trim().length < 2) {
      setState(() => _error = 'Write the answer to your question.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final res = await FamilyProfiles.setPin(
        widget.profile.id,
        pin: _pin,
        question: q,
        answer: _answer.text,
        currentPin: _current,
        ticket: widget.ticket,
      );
      if (!mounted) return;
      if (res.ok) {
        Navigator.pop(context, true);
      } else {
        // The current PIN was wrong after all: start again.
        setState(() {
          _saving = false;
          _step = 0;
          _error = familyCheckMessage(res);
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = FamilyProfiles.error(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    switch (_step) {
      case 0:
        return PinPad(
          key: const ValueKey('current'),
          title: 'Enter the current PIN',
          subtitle: _error ?? 'For ${widget.profile.name}',
          onComplete: (pin) async {
            try {
              final res = await FamilyProfiles.unlock(widget.profile.id, pin);
              if (!res.ok) return familyCheckMessage(res);
            } catch (e) {
              return FamilyProfiles.error(e);
            }
            setState(() {
              _current = pin;
              _error = null;
              _step = 1;
            });
            return null;
          },
        );
      case 1:
        return PinPad(
          key: const ValueKey('new'),
          title: 'Create $_who PIN',
          subtitle: _error ?? 'Choose 4 numbers that are easy for you to remember.',
          onComplete: (pin) async {
            setState(() {
              _pin = pin;
              _error = null;
              _step = 2;
            });
            return null;
          },
        );
      case 2:
        return PinPad(
          key: const ValueKey('repeat'),
          title: 'Type the PIN again',
          onComplete: (pin) async {
            if (pin != _pin) {
              setState(() {
                _step = 1;
                _error = 'The two PINs were different. Try again.';
              });
              return null;
            }
            setState(() => _step = 3);
            return null;
          },
        );
      default:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Security question', style: TD.h(d, size: 20)),
            const SizedBox(height: 4),
            Text(
              'If you forget the PIN, answering this lets you make a new one.',
              style: TD.u(d, size: 13.5),
            ),
            const SizedBox(height: 14),
            TGroup(
              color: TD.bg(d),
              children: [
                for (final q in [...familyQuestions, 'own'])
                  TRow(
                    title: q == 'own' ? 'Write my own question' : q,
                    chevron: false,
                    trailing: _question == q
                        ? Icon(Icons.check_circle_rounded, color: TD.success(d))
                        : Icon(Icons.circle_outlined, color: TD.faint(d)),
                    onTap: () => setState(() {
                      _question = q;
                      _error = null;
                    }),
                  ),
              ],
            ),
            if (_question == 'own') ...[
              const SizedBox(height: 10),
              TextField(
                controller: _own,
                maxLength: 150,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Your question'),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _answer,
              maxLength: 80,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Answer',
                helperText: 'Capital letters and extra spaces do not matter.',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: TD.danger(d), fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 14),
            TButton('Save PIN', icon: Icons.lock_rounded, loading: _saving, onPressed: _saving ? null : _save),
          ],
        );
    }
  }
}

/// "Forgot PIN": answer the security question, then make a new PIN. If the
/// answer is forgotten too, the parent can ask the school to reset it.
/// Returns true when a new PIN was saved.
Future<bool> showPinRecovery(BuildContext context, {required FamilyProfile profile, required String schoolWord}) async {
  final ticket = await showTSheet<String>(
    context,
    builder: (_) => _RecoverySheet(profile: profile, schoolWord: schoolWord),
  );
  if (ticket == null || !context.mounted) return false;
  return showPinSetup(context, profile: profile, ticket: ticket);
}

class _RecoverySheet extends StatefulWidget {
  final FamilyProfile profile;
  final String schoolWord;
  const _RecoverySheet({required this.profile, required this.schoolWord});

  @override
  State<_RecoverySheet> createState() => _RecoverySheetState();
}

class _RecoverySheetState extends State<_RecoverySheet> {
  final _answer = TextEditingController();
  String? _question;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  late bool _asked = widget.profile.resetPending;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final q = await FamilyProfiles.question(widget.profile.id);
      if (mounted) setState(() => _question = q);
    } catch (e) {
      if (mounted) setState(() => _error = FamilyProfiles.error(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _check() async {
    if (_answer.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await FamilyProfiles.answer(widget.profile.id, _answer.text);
      if (!mounted) return;
      if (res.ok && res.ticket != null) {
        Navigator.pop(context, res.ticket);
        return;
      }
      setState(() => _error = familyCheckMessage(res, answer: true));
    } catch (e) {
      if (mounted) setState(() => _error = FamilyProfiles.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _askSchool() async {
    final go = await showTConfirm(
      context,
      icon: Icons.support_agent_rounded,
      title: 'Ask ${widget.schoolWord} to reset it?',
      message: "The school admin will see your request. Once they approve it, open this profile and "
          "you'll be asked to create a new PIN and security question.",
      confirmLabel: 'Send request',
    );
    if (!go || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await FamilyProfiles.askSchool(widget.profile.id);
      if (mounted) setState(() => _asked = true);
    } catch (e) {
      if (mounted) setState(() => _error = FamilyProfiles.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    if (_loading) {
      return Padding(padding: const EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: TD.ink(d))));
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Forgot the PIN?', style: TD.h(d, size: 20)),
        const SizedBox(height: 4),
        Text('Answer the security question for ${widget.profile.name}.', style: TD.u(d, size: 13.5)),
        const SizedBox(height: 14),
        if (_question != null) ...[
          TCard(color: TD.blue(d), icon: Icons.help_outline_rounded, title: _question!),
          const SizedBox(height: 8),
          TextField(
            controller: _answer,
            maxLength: 80,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _check(),
            decoration: const InputDecoration(labelText: 'Your answer'),
          ),
        ],
        if (_error != null) ...[
          Text(_error!, style: TextStyle(color: TD.danger(d), fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
        ],
        TButton('Check answer', loading: _busy, onPressed: _busy || _question == null ? null : _check),
        const SizedBox(height: 18),
        if (_asked)
          TNotice(
            'Your request is with ${widget.schoolWord}. When the admin approves it, open this profile to create a new PIN.',
            title: 'Waiting for the school',
            tone: TTone.info,
            icon: Icons.hourglass_top_rounded,
          )
        else
          TextButton(
            onPressed: _busy ? null : _askSchool,
            child: const Text("I don't remember the answer either"),
          ),
      ],
    );
  }
}
