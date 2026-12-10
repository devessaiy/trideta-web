import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/screens/auth/login_screen.dart';
import 'package:trideta_v2/screens/family/child_home_screen.dart';
import 'package:trideta_v2/screens/family/pin_widgets.dart';
import 'package:trideta_v2/screens/parent/parent_dashboard_screen.dart';
import 'package:trideta_v2/services/family_profiles.dart';
import 'package:trideta_v2/services/notification_service.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// Back to "Who's using Trideta?" from anywhere in the parent app.
void switchFamilyProfile(BuildContext context) {
  Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const FamilyGateScreen()),
    (_) => false,
  );
}

/// Where a parent lands after logging in. With profiles switched on it shows
/// the profiles (parent + each child) and asks for the PIN; otherwise it goes
/// straight to the parent dashboard as before.
class FamilyGateScreen extends StatefulWidget {
  const FamilyGateScreen({super.key});

  @override
  State<FamilyGateScreen> createState() => _FamilyGateScreenState();
}

class _FamilyGateScreenState extends State<FamilyGateScreen> {
  final _db = Supabase.instance.client;
  List<FamilyProfile> _profiles = [];
  Map<String, Map<String, dynamic>> _students = {};
  bool _loading = true;
  String? _error;
  bool _changeMode = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _toParentDashboard() {
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const ParentDashboardScreen()));
  }

  Future<void> _start() async {
    if (!await FamilyProfiles.enabled()) {
      if (mounted) _toParentDashboard();
      return;
    }
    await _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final profiles = await FamilyProfiles.load();
      if (profiles.isEmpty) {
        // No children linked to this email: nothing to protect yet.
        if (mounted) _toParentDashboard();
        return;
      }
      final ids = [for (final p in profiles) ...p.studentIds];
      final rows = ids.isEmpty
          ? const []
          : await _db
              .from('students')
              .select('id, first_name, last_name, class_level, passport_url, school_id, deleted_at, '
                  'schools(id, name, logo_url, ai_quiz_enabled)')
              .inFilter('id', ids);
      if (!mounted) return;
      FamilyProfiles.active = true;
      setState(() {
        _profiles = profiles;
        _students = {for (final r in rows) r['id'].toString(): Map<String, dynamic>.from(r)};
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = FamilyProfiles.error(e);
      });
    }
  }

  List<Map<String, dynamic>> _recordsOf(FamilyProfile p) =>
      [for (final id in p.studentIds) if (_students[id] != null) _students[id]!];

  /// "your school" or "Kings School" for messages about resets.
  String _schoolWord(FamilyProfile p) {
    final records = p.isParent ? _students.values.toList() : _recordsOf(p);
    final names = {for (final r in records) (r['schools'] as Map?)?['name']?.toString()}..remove(null);
    return names.length == 1 ? names.first! : 'your school';
  }

  void _open(FamilyProfile p) {
    if (p.isParent) {
      _toParentDashboard();
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => ChildHomeScreen(profile: p, records: _recordsOf(p))),
      );
    }
  }

  Future<void> _tapProfile(FamilyProfile p) async {
    if (_changeMode) return _changePin(p);
    if (!p.hasPin) {
      final saved = await showPinSetup(context, profile: p);
      if (saved && mounted) _open(p);
      return;
    }
    final result = await showTSheet<String>(
      context,
      builder: (ctx) => PinPad(
        title: p.isParent ? 'Enter your PIN' : "Enter ${p.name}'s PIN",
        subtitle: p.resetPending ? 'You asked the school to reset this PIN. Waiting for the admin.' : null,
        onComplete: (pin) async {
          try {
            final res = await FamilyProfiles.unlock(p.id, pin);
            if (res.ok) {
              if (ctx.mounted) Navigator.pop(ctx, 'open');
              return null;
            }
            if (res.needsSetup) {
              if (ctx.mounted) Navigator.pop(ctx, 'setup');
              return null;
            }
            return familyCheckMessage(res);
          } catch (e) {
            return FamilyProfiles.error(e);
          }
        },
        below: TextButton(onPressed: () => Navigator.pop(ctx, 'forgot'), child: const Text('Forgot PIN?')),
      ),
    );
    if (!mounted) return;
    switch (result) {
      case 'open':
        _open(p);
      case 'setup':
        // The school reset it a moment ago.
        if (await showPinSetup(context, profile: p) && mounted) _open(p);
      case 'forgot':
        final saved = await showPinRecovery(context, profile: p, schoolWord: _schoolWord(p));
        if (!mounted) return;
        if (saved) {
          _open(p);
        } else {
          _load(); // shows "reset asked" if they sent a request
        }
    }
  }

  Future<void> _changePin(FamilyProfile p) async {
    setState(() => _changeMode = false);
    final saved = p.hasPin
        ? await showPinSetup(context, profile: p, askCurrent: true)
        : await showPinSetup(context, profile: p);
    if (!mounted) return;
    if (saved) {
      await showTNotice(context, title: 'PIN saved', message: '${p.isParent ? 'Your' : "${p.name}'s"} new PIN is ready.', icon: Icons.lock_rounded);
      _load();
    }
  }

  Future<void> _logout() async {
    final go = await showTConfirm(
      context,
      icon: Icons.logout_rounded,
      title: 'Log out?',
      message: 'You will need your password to sign in again.',
      confirmLabel: 'Log out',
      danger: true,
    );
    if (!go) return;
    await NotificationService.removeThisDeviceToken();
    await _db.auth.signOut();
    FamilyProfiles.active = false;
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    Widget body;
    if (_loading) {
      body = Center(child: CircularProgressIndicator(color: TD.ink(d)));
    } else if (_error != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: TEmpty(
            icon: Icons.cloud_off_rounded,
            title: 'Could not open the profiles',
            message: '${_error!}\nPINs are checked online, so the app needs a connection to open a profile.',
            action: TButton('Try again', secondary: true, expand: false, onPressed: _load),
          ),
        ),
      );
    } else {
      body = ListView(
        padding: const EdgeInsets.fromLTRB(24, 40, 24, 40),
        children: [
          Text(
            _changeMode ? 'Which PIN do you want to change?' : "Who's using Trideta?",
            textAlign: TextAlign.center,
            style: TD.h(d, size: 26),
          ),
          const SizedBox(height: 30),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 18,
            runSpacing: 22,
            children: [
              for (var i = 0; i < _profiles.length; i++)
                _ProfileTile(
                  profile: _profiles[i],
                  photo: _profiles[i].isParent
                      ? null
                      : _recordsOf(_profiles[i]).map((r) => r['passport_url']?.toString()).firstWhere(
                            (u) => u != null && u.isNotEmpty,
                            orElse: () => null,
                          ),
                  color: TD.pastel(i, d),
                  editing: _changeMode,
                  onTap: () => _tapProfile(_profiles[i]),
                ),
            ],
          ),
          const SizedBox(height: 36),
          Center(
            child: TPill(
              _changeMode ? 'Done' : 'Change a PIN',
              leading: Icon(_changeMode ? Icons.check_rounded : Icons.edit_rounded, size: 16),
              onTap: () => setState(() => _changeMode = !_changeMode),
            ),
          ),
          const SizedBox(height: 8),
          Center(child: TextButton(onPressed: _logout, child: const Text('Log out'))),
        ],
      );
    }
    return Scaffold(body: SafeArea(child: TMaxWidth(maxWidth: 620, child: body)));
  }
}

class _ProfileTile extends StatelessWidget {
  final FamilyProfile profile;
  final String? photo;
  final Color color;
  final bool editing;
  final VoidCallback onTap;
  const _ProfileTile({required this.profile, required this.photo, required this.color, required this.editing, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final locked = profile.lockedUntil != null && profile.lockedUntil!.isAfter(DateTime.now());
    final String? note = locked
        ? 'Locked for now'
        : profile.resetPending
            ? 'Reset asked'
            : !profile.hasPin
                ? 'Set a PIN'
                : null;
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: onTap,
      child: SizedBox(
        width: 120,
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 104,
                  height: 104,
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(28)),
                  child: Center(
                    child: profile.isParent
                        ? Icon(Icons.family_restroom_rounded, size: 46, color: TD.ink(d))
                        : TAvatar(imageUrl: photo, name: profile.name, size: 76, background: TD.card(d)),
                  ),
                ),
                Positioned(
                  right: -4,
                  bottom: -4,
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(color: TD.bg(d), shape: BoxShape.circle),
                    child: Icon(
                      editing ? Icons.edit_rounded : (profile.hasPin ? Icons.lock_rounded : Icons.lock_open_rounded),
                      size: 16,
                      color: TD.ink(d),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              profile.isParent ? 'Parent' : profile.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TD.h(d, size: 16),
            ),
            if (note != null)
              Text(note, textAlign: TextAlign.center, style: TD.u(d, size: 12)),
          ],
        ),
      ),
    );
  }
}
