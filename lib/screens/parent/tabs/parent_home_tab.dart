import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/widgets/trideta_notice_card.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:intl/intl.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/screens/parent/quiz/child_quiz_screens.dart';
import 'package:trideta_v2/screens/parent/topper_consent.dart';
import 'package:trideta_v2/screens/social/school_feed_screen.dart';
import 'package:trideta_v2/screens/family/family_gate_screen.dart';
import 'package:trideta_v2/services/family_profiles.dart';

class ParentHomeTab extends StatelessWidget {
  final String parentName;
  final String parentEmail;
  final String primarySession;
  final List<Map<String, dynamic>> myChildren;
  final List<Map<String, dynamic>> alerts;
  final bool showAlertBrief;
  final Future<void> Function() onRefresh;
  final Function(int) onNavigate;
  final Function() onDismissAlert;

  const ParentHomeTab({
    super.key,
    required this.parentName,
    required this.parentEmail,
    required this.primarySession,
    required this.myChildren,
    required this.alerts,
    required this.showAlertBrief,
    required this.onRefresh,
    required this.onNavigate,
    required this.onDismissAlert,
  });

  @override
  Widget build(BuildContext context) {
    final bool d = TD.dark(context);
    final int unreadCount = alerts.where((a) => !(a['is_read'] ?? false)).length;
    String firstName = parentName.split(' ').first;
    if (firstName.isEmpty) firstName = "Parent";
    final Map<String, dynamic>? latestAlert = alerts.isNotEmpty ? alerts.first : null;
    final List<Map<String, dynamic>> recentAlerts = alerts.length > 1 ? alerts.sublist(1) : [];

    return SafeArea(
      child: RefreshIndicator(
        color: TD.ink(d),
        onRefresh: onRefresh,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final bool wide = constraints.maxWidth >= 820;
            final header = _buildHeader(context, firstName, unreadCount, d);
            final hero = _buildHeroCard(unreadCount, d);
            final hasQuiz = quizChildren(myChildren).isNotEmpty;
            final quizCard = ChildQuizCard(children: myChildren);
            final feedCards = SchoolFeedCard.forParent(myChildren);
            final latest = latestAlert == null ? null : _buildLatestAlert(latestAlert, d);
            final announcements = _buildAnnouncementsSection(recentAlerts, d);

            final Widget body = wide
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      const SizedBox(height: 24),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [const TridetaNoticeBanner(), hero, if (hasQuiz) ...[const SizedBox(height: 12), quizCard], const TopperConsentCard(), ...feedCards, ?latest],
                            ),
                          ),
                          const SizedBox(width: 24),
                          Expanded(flex: 6, child: announcements),
                        ],
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      const SizedBox(height: 18),
                      const TridetaNoticeBanner(),
                      hero,
                      if (hasQuiz) ...[const SizedBox(height: 12), quizCard],
                      const TopperConsentCard(),
                      ...feedCards,
                      if (latest != null) ...[const SizedBox(height: 4), latest],
                      announcements,
                    ],
                  );

            return SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(wide ? 40 : 20, wide ? 28 : 12, wide ? 40 : 20, 120),
              child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1100), child: body)),
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, String firstName, int unreadCount, bool d) {
    return Row(
      children: [
        TAvatar(name: firstName, size: 48, background: TD.mint(d)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("Welcome back", style: TD.u(d, size: 13)),
              Text("Hello, $firstName", maxLines: 1, overflow: TextOverflow.ellipsis, style: TD.h(d, size: 26)),
            ],
          ),
        ),
        if (FamilyProfiles.active) ...[
          TRoundButton(icon: Icons.switch_account_rounded, tooltip: "Switch profile", onTap: () => switchFamilyProfile(context)),
          const SizedBox(width: 8),
        ],
        Badge(
          isLabelVisible: unreadCount > 0,
          label: Text(unreadCount > 9 ? '9+' : '$unreadCount'),
          backgroundColor: TD.danger(d),
          child: TRoundButton(icon: Icons.notifications_none_rounded, tooltip: "Alerts", onTap: () => onNavigate(2)),
        ),
      ],
    );
  }

  Widget _buildHeroCard(int unreadCount, bool d) {
    return THero(
      color: TD.mint(d),
      label: "Current session",
      value: primarySession,
      trailing: const TChip(icon: Icons.calendar_month_rounded, size: 48),
      children: [
        Row(
          children: [
            Expanded(child: _buildHeroStat("Children", myChildren.length.toString(), d)),
            const SizedBox(width: 8),
            Expanded(child: _buildHeroStat("Alerts", alerts.length.toString(), d)),
            const SizedBox(width: 8),
            Expanded(child: _buildHeroStat("Unread", unreadCount.toString(), d)),
          ],
        ),
      ],
    );
  }

  Widget _buildHeroStat(String label, String value, bool d) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: TD.card(d), borderRadius: BorderRadius.circular(18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TD.u(d, size: 12)),
          const SizedBox(height: 2),
          Text(value, style: TD.h(d, size: 20)),
        ],
      ),
    );
  }

  Widget _buildLatestAlert(Map<String, dynamic> alert, bool d) {
    final bool isUnread = !(alert['is_read'] ?? false);
    return TCard(
      color: TD.yellow(d),
      onTap: () => onNavigate(2),
      child: Row(
        children: [
          const TChip(icon: Icons.campaign_rounded, size: 46),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text("Latest announcement", style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: TD.ink(d))),
                    if (isUnread) ...[const SizedBox(width: 6), TDot(TD.danger(d))],
                  ],
                ),
                const SizedBox(height: 3),
                Text(alert['title'] ?? 'Notice', maxLines: 1, overflow: TextOverflow.ellipsis, style: TD.t(d).copyWith(fontSize: 15.5)),
                const SizedBox(height: 2),
                Text(alert['message'] ?? 'Tap to read more.', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: TD.ink(d), height: 1.35)),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: TD.ink(d)),
        ],
      ),
    );
  }

  Widget _buildAnnouncementsSection(List<Map<String, dynamic>> recentAlerts, bool d) {
    final int displayCount = recentAlerts.length > 3 ? 3 : recentAlerts.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: TLabel("Earlier announcements")),
            TPill("See all", small: true, onTap: () => onNavigate(2)),
          ],
        ),
        if (recentAlerts.isEmpty)
          TCard(child: Text("No earlier announcements.", style: TD.u(d, size: 13.5)))
        else
          TGroup(children: [for (int i = 0; i < displayCount; i++) _buildAlertRow(recentAlerts[i], d)]),
      ],
    );
  }

  Widget _buildAlertRow(Map<String, dynamic> alert, bool d) {
    final bool isUnread = !(alert['is_read'] ?? false);
    final String type = (alert['type'] ?? '').toString().toLowerCase();
    final (IconData icon, Color bg) = type.contains('urgent') || type.contains('fee')
        ? (Icons.warning_rounded, TD.red(d))
        : type.contains('academic')
        ? (Icons.school_rounded, TD.mint(d))
        : (Icons.notifications_rounded, TD.blue(d));
    final created = DateTime.tryParse(alert['created_at']?.toString() ?? '');

    return TRow(
      leading: TChip(icon: icon, background: bg),
      title: alert['title'] ?? 'Announcement',
      subtitle: created == null ? null : DateFormat('d MMMM yyyy').format(created),
      trailing: isUnread ? const TTag("New", tone: TTone.info) : Icon(Icons.check_circle_rounded, color: TD.success(d), size: 20),
      chevron: false,
      onTap: () => onNavigate(2),
    );
  }
}
