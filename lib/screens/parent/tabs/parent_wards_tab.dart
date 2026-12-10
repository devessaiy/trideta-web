import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/utils/student_finance.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/screens/parent/parent_child_detail_screen.dart';
import 'package:trideta_v2/screens/parent/parent_ui_kit.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';

class ParentWardsTab extends StatefulWidget {
  final List<Map<String, dynamic>> myChildren;
  final VoidCallback onRefresh;

  const ParentWardsTab({
    super.key,
    required this.myChildren,
    required this.onRefresh,
  });

  @override
  State<ParentWardsTab> createState() => _ParentWardsTabState();
}

class _ParentWardsTabState extends State<ParentWardsTab> {
  Map<String, dynamic>? _selectedChild;
  // Average / outstanding per child id, filled in after the cards show.
  final Map<String, Map<String, dynamic>> _summaries = {};

  @override
  void initState() {
    super.initState();
    if (widget.myChildren.isNotEmpty) {
      _selectedChild = widget.myChildren[0];
    }
    _loadSummaries();
  }

  @override
  void didUpdateWidget(ParentWardsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.myChildren != oldWidget.myChildren &&
        widget.myChildren.isNotEmpty) {
      final stillExists = widget.myChildren.any(
        (c) => c['id'] == _selectedChild?['id'],
      );
      if (!stillExists) {
        _selectedChild = widget.myChildren[0];
      }
    }
    if (widget.myChildren != oldWidget.myChildren) {
      // A refresh may follow a payment, so recompute every card.
      _summaries.clear();
      _loadSummaries();
    }
  }

  Future<void> _launchContact(
    BuildContext context,
    String type,
    String value,
  ) async {
    final Uri url = Uri(scheme: type, path: value);
    if (await canLaunchUrl(url)) {
      await launchUrl(url);
    } else {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Could not open contact app.")),
        );
      }
    }
  }

  // ===========================================================================
  // CONTACT ADMIN BOTTOM SHEET
  // ===========================================================================
  void _showContactAdminSheet(
    BuildContext context,
    Map<String, dynamic> school,
    bool isDark,
    Color primaryColor,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (ctx) {
        return FutureBuilder<Map<String, dynamic>?>(
          future: Supabase.instance.client
              .from('profiles')
              .select('phone, email, full_name')
              .eq('school_id', school['id'])
              .ilike('role', 'admin')
              .limit(1)
              .maybeSingle(),
          builder: (context, snapshot) {
            Widget content;

            if (snapshot.connectionState == ConnectionState.waiting) {
              content = SizedBox(
                height: 250,
                child: Center(child: TridetaLoader(color: primaryColor)),
              );
            } else {
              final adminProfile = snapshot.data;
              final phone = adminProfile?['phone'];
              final email = adminProfile?['email'];
              final adminName =
                  adminProfile?['full_name'] ?? 'School Administration';

              content = Padding(
                padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 44,
                      height: 5,
                      decoration: BoxDecoration(
                        color: PUi.border(isDark),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    const SizedBox(height: 26),
                    PIconBadge(
                      icon: Icons.support_agent_rounded,
                      color: primaryColor,
                      size: 68,
                      iconSize: 32,
                    ),
                    const SizedBox(height: 16),
                    Text("Contact Admin", style: PUi.title(isDark, size: 24)),
                    const SizedBox(height: 4),
                    Text(
                      adminName,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        color: PUi.muted(isDark),
                      ),
                    ),
                    const SizedBox(height: 26),
                    _buildContactTile(
                      icon: Icons.phone_rounded,
                      title: "Call Phone",
                      subtitle: phone ?? 'No phone provided',
                      color: Colors.green,
                      isDark: isDark,
                      onTap: phone != null && phone.toString().isNotEmpty
                          ? () => _launchContact(context, 'tel', phone)
                          : null,
                    ),
                    const SizedBox(height: 12),
                    _buildContactTile(
                      icon: Icons.email_rounded,
                      title: "Send Email",
                      subtitle: email ?? 'No email provided',
                      color: Colors.blue,
                      isDark: isDark,
                      onTap: email != null && email.toString().isNotEmpty
                          ? () => _launchContact(context, 'mailto', email)
                          : null,
                    ),
                  ],
                ),
              );
            }

            return Container(
              decoration: BoxDecoration(
                color: PUi.surface(isDark),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(32),
                ),
                border: Border.all(color: PUi.border(isDark)),
              ),
              child: SafeArea(child: content),
            );
          },
        );
      },
    );
  }

  Widget _buildContactTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required bool isDark,
    required VoidCallback? onTap,
  }) {
    return PCard(
      radius: 22,
      shadow: false,
      color: PUi.surfaceAlt(isDark),
      borderColor: Colors.transparent,
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Row(
        children: [
          PIconBadge(icon: icon, color: color, size: 44, iconSize: 20),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: PUi.ink(isDark),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: PUi.muted(isDark)),
                ),
              ],
            ),
          ),
          if (onTap != null)
            Icon(Icons.chevron_right_rounded, color: PUi.muted(isDark)),
        ],
      ),
    );
  }

  // ===========================================================================
  // WARD CARD
  // ===========================================================================
  /// Average and outstanding for one ward card. Same sources as the child's
  /// records screen: the shared finance calculator, the server's results lock,
  /// and this term's exam scores.
  Future<void> _loadSummaries() async {
    final db = Supabase.instance.client;
    for (final child in widget.myChildren) {
      final String id = child['id'].toString();
      if (_summaries.containsKey(id)) continue;
      _summaries[id] = const {};
      final Map<String, dynamic> s = {};
      try {
        final fin = await StudentFinanceCalculator.forStudent(db, id);
        s['owed'] = fin.totalOwed < 0 ? 0.0 : fin.totalOwed;
      } catch (_) {}
      try {
        bool locked = false;
        try {
          final access = await db.rpc(
            'my_child_results_access',
            params: {'p_student_id': id},
          );
          if (access is Map) locked = access['unlocked'] != true;
        } catch (_) {}
        if (locked) {
          s['avg'] = 'Locked';
        } else {
          final school = child['schools'];
          final scores = await db
              .from('exam_scores')
              .select('total_score')
              .eq('student_id', id)
              .eq('academic_session', (school?['current_session'] ?? '').toString())
              .eq('term', (school?['current_term'] ?? '1st Term').toString());
          if (scores.isEmpty) {
            s['avg'] = '—';
          } else {
            double sum = 0;
            for (final r in scores) {
              sum += (r['total_score'] as num?)?.toDouble() ?? 0;
            }
            s['avg'] = "${(sum / scores.length).toStringAsFixed(1)}%";
          }
        }
      } catch (_) {}
      if (!mounted) return;
      setState(() => _summaries[id] = s);
    }
  }

  Widget _wardStat(bool isDark, String label, String value, {Color? color}) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: TD.chip(isDark),
          borderRadius: BorderRadius.circular(TD.rChip),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TD.u(isDark, size: 12.5)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TD.h(
                  isDark,
                  size: 19,
                  weight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWardCard(
    Map<String, dynamic> child,
    int index,
    bool isMobile,
    bool isDark,
    Color primaryColor,
  ) {
    final school = child['schools'];

    final String fName = child['first_name'] ?? '';
    final String lName = child['last_name'] ?? '';
    final String initial = fName.isNotEmpty ? fName[0].toUpperCase() : '?';
    final String passport = child['passport_url'] ?? '';

    final bool isSelected = !isMobile && _selectedChild?['id'] == child['id'];

    void openProfile() {
      if (isMobile) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ParentChildDetailScreen(childData: child),
          ),
        );
      } else {
        setState(() => _selectedChild = child);
      }
    }

    final String schoolName = (school?['name'] ?? 'Unknown School').toString();
    final summary = _summaries[child['id'].toString()];
    final String avg = (summary?['avg'] ?? '…').toString();
    final double? owed = (summary?['owed'] as num?)?.toDouble();
    final money = NumberFormat.currency(symbol: '₦', decimalDigits: 0);

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        // Red is kept for "owing", so the cards cycle through the other pastels.
        color: TD.pastel(index % 4, isDark),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TD.rCard),
          side: isSelected
              ? BorderSide(color: TD.ink(isDark), width: 2)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: openProfile,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 30,
                      backgroundColor: TD.chip(isDark),
                      backgroundImage: passport.isNotEmpty
                          ? PhotoStore.image(passport)
                          : null,
                      child: passport.isEmpty
                          ? Text(
                              initial,
                              style: TD.h(
                                isDark,
                                size: 24,
                                weight: FontWeight.w700,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "$fName $lName".trim(),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TD.h(
                              isDark,
                              size: 18,
                              weight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TPill(
                            (child['class_level'] ?? 'Unassigned')
                                .toString()
                                .toUpperCase(),
                            small: true,
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: TD.muted(isDark),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _wardStat(isDark, "Average", avg),
                    const SizedBox(width: 10),
                    _wardStat(
                      isDark,
                      "Outstanding",
                      owed == null ? '…' : money.format(owed),
                      color: owed == null
                          ? null
                          : (owed > 0
                                ? TD.danger(isDark)
                                : TD.success(isDark)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(
                      Icons.school_outlined,
                      size: 16,
                      color: TD.muted(isDark),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        schoolName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TD.u(isDark, size: 12.5),
                      ),
                    ),
                    if (school != null)
                      TRoundButton(
                        icon: Icons.support_agent_rounded,
                        tooltip: "Contact admin",
                        size: 36,
                        background: TD.chip(isDark),
                        onTap: () => _showContactAdminSheet(
                          context,
                          school,
                          isDark,
                          primaryColor,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color primaryColor = Theme.of(context).primaryColor;
    Color bgColor = PUi.bg(isDark);

    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          bool isMobile = constraints.maxWidth < 900;
          final double listWidth = constraints.maxWidth >= 1250 ? 400 : 350;

          Widget wardsList = Container(
            width: isMobile ? double.infinity : listWidth,
            decoration: BoxDecoration(
              color: bgColor,
              border: isMobile
                  ? null
                  : Border(right: BorderSide(color: PUi.border(isDark))),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("My Linked Wards", style: PUi.title(isDark, size: 30)),
                      const SizedBox(height: 8),
                      Text(
                        "Manage academic & financial records",
                        style: TextStyle(
                          color: PUi.muted(isDark),
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    color: primaryColor,
                    onRefresh: () async => widget.onRefresh(),
                    child: widget.myChildren.isEmpty
                        ? ListView(
                            children: [
                              SizedBox(
                                height:
                                    MediaQuery.of(context).size.height * 0.1,
                              ),
                              Center(
                                child: PEmptyState(
                                  title: "No children linked to your account yet.",
                                  accent: primaryColor,
                                ),
                              ),
                            ],
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                            itemCount: widget.myChildren.length,
                            itemBuilder: (context, index) {
                              return _buildWardCard(
                                widget.myChildren[index],
                                index,
                                isMobile,
                                isDark,
                                primaryColor,
                              );
                            },
                          ),
                  ),
                ),
              ],
            ),
          );

          if (isMobile) {
            return Scaffold(
              backgroundColor: bgColor,
              body: PBackdrop(accent: primaryColor, child: wardsList),
            );
          }

          return Scaffold(
            backgroundColor: bgColor,
            body: Row(
              children: [
                wardsList,
                Expanded(
                  child: _selectedChild == null
                      ? Center(
                          child: PEmptyState(
                            title: "Select a ward to view records",
                            accent: primaryColor,
                          ),
                        )
                      : ParentChildDetailScreen(
                          key: ValueKey(_selectedChild!['id']),
                          childData: _selectedChild!,
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
