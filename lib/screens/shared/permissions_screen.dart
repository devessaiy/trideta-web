import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/services/app_permissions.dart';
import 'package:trideta_v2/services/notification_service.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// Shown on the first open, and on later opens while a permission Trideta
/// uses is still not allowed. Explains each one, asks for those Android can
/// still ask for, and sends the user to the settings page for the rest
/// (refused twice, "Don't ask again", and "Install unknown apps", which has
/// no pop-up). "Continue" is always available: nothing here is required to
/// use the app, and the screen that comes next opens exactly as before.
class PermissionsScreen extends StatefulWidget {
  /// The screen the app was about to open (login, onboarding or dashboard).
  final Widget next;

  /// True when the splash screen held back push notifications so their
  /// pop-up would not appear before this explanation. They are started on
  /// "Continue" when allowed.
  final bool startNotifications;

  const PermissionsScreen({
    super.key,
    required this.next,
    this.startNotifications = false,
  });

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen>
    with WidgetsBindingObserver {
  Map<PermKind, PermState> _states = {};
  bool _asking = false;
  bool _leaving = false;

  static const _info = <PermKind, ({IconData icon, String title, String why})>{
    PermKind.notifications: (
      icon: Icons.notifications_active_rounded,
      title: "Notifications",
      why: "School alerts, results and payment messages.",
    ),
    PermKind.camera: (
      icon: Icons.photo_camera_rounded,
      title: "Camera",
      why: "Scan the staff check-in code and take passport photos.",
    ),
    PermKind.gallery: (
      icon: Icons.photo_library_rounded,
      title: "Photos",
      why: "Save ID cards, QR codes and pictures to your gallery.",
    ),
    PermKind.bluetooth: (
      icon: Icons.print_rounded,
      title: "Nearby devices (Bluetooth)",
      why: "Print receipts on a Bluetooth printer (school staff).",
    ),
    PermKind.installs: (
      icon: Icons.system_update_rounded,
      title: "Install Trideta updates",
      why:
          "Lets Trideta install its own updates. Android shows this as \"Install unknown apps\": turn on \"Allow from this source\" for Trideta.",
    ),
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from a settings page: show what changed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final s = await AppPermissions.check();
    await AppPermissions.clearBlockedIfGranted(s);
    if (mounted) setState(() => _states = s);
  }

  /// Asks, one after another, for every permission Android can still ask for.
  Future<void> _allowAll() async {
    setState(() => _asking = true);
    for (final k in AppPermissions.all) {
      if (_states[k] != PermState.askable) continue;
      final s = await AppPermissions.request(k);
      if (!mounted) return;
      setState(() => _states[k] = s);
    }
    if (mounted) setState(() => _asking = false);
  }

  Future<void> _fix(PermKind k) async {
    if (_states[k] == PermState.askable) {
      final s = await AppPermissions.request(k);
      if (mounted) setState(() => _states[k] = s);
    } else {
      await AppPermissions.openSettings(k); // re-checked when the user returns
    }
  }

  Future<void> _continue() async {
    if (_leaving) return;
    _leaving = true;
    await AppPermissions.markIntroDone();
    // Push notifications were held back for this screen. Start them now if
    // they are allowed (when refused, there is nothing to start).
    if (widget.startNotifications &&
        _states[PermKind.notifications] == PermState.granted) {
      NotificationService().initialize().catchError((Object e) {
        debugPrint("Notifications setup failed: $e");
      });
    }
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => widget.next),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final anyAskable = _states.values.any((s) => s == PermState.askable);
    final allDone = _states.isNotEmpty &&
        _states.values.every((s) => s == PermState.granted);

    return PopScope(
      canPop: false,
      // System back = Continue, so nobody is ever stuck on this screen.
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _continue();
      },
      child: TPage(
        title: "Allow Trideta",
        showBack: false,
        children: [
          TMaxWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  "Trideta works best with these allowed. You can change any "
                  "of them later in your phone's settings.",
                  style: TD.u(d, size: 14.5),
                ),
                const SizedBox(height: 16),
                TGroup(
                  children: [
                    for (final k in AppPermissions.all)
                      if (_states.containsKey(k)) _row(k, d),
                  ],
                ),
                if (_states.values.any((s) => s == PermState.settings))
                  const TNotice(
                    "Android will not ask again for the items marked "
                    "\"Settings\". Tap one to open its settings page, allow it "
                    "there, then come back to Trideta.",
                    title: "Allow in settings",
                    tone: TTone.info,
                  ),
                const SizedBox(height: 12),
                if (anyAskable)
                  TButton(
                    "Allow",
                    icon: Icons.check_rounded,
                    loading: _asking,
                    onPressed: _asking ? null : _allowAll,
                  ),
                const SizedBox(height: 10),
                TButton(
                  allDone ? "Continue" : "Continue for now",
                  secondary: !allDone,
                  onPressed: _asking ? null : _continue,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(PermKind k, bool d) {
    final info = _info[k]!;
    final s = _states[k]!;
    return TRow(
      icon: info.icon,
      title: info.title,
      subtitle: info.why,
      subtitleLines: 4,
      trailing: switch (s) {
        PermState.granted => TPill("Allowed", small: true, color: TD.success(d)),
        PermState.askable => const TPill("Allow", small: true),
        PermState.settings => const TPill("Settings", small: true),
      },
      onTap: s == PermState.granted || _asking ? null : () => _fix(k),
    );
  }
}
