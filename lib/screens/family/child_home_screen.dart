import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/widgets/trideta_notice_card.dart';
import 'package:trideta_v2/screens/family/family_gate_screen.dart';
import 'package:trideta_v2/screens/parent/quiz/child_quiz_screens.dart';
import 'package:trideta_v2/screens/social/school_feed_screen.dart';
import 'package:trideta_v2/services/family_profiles.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// A child's profile: practice quizzes and school news from every school the
/// child is at. No fees, results or parent messages here.
class ChildHomeScreen extends StatefulWidget {
  final FamilyProfile profile;

  /// The child's student records, one per school.
  final List<Map<String, dynamic>> records;
  const ChildHomeScreen({super.key, required this.profile, required this.records});

  @override
  State<ChildHomeScreen> createState() => _ChildHomeScreenState();
}

class _ChildHomeScreenState extends State<ChildHomeScreen> {
  Future<Set<String>> _social = SocialAccess.schools();

  Future<void> _refresh() async {
    setState(() => _social = SocialAccess.schools(refresh: true));
    await _social;
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final records = widget.records.where((r) => r['deleted_at'] == null).toList();
    final quizKids = quizChildren(records);
    final photo = records.map((r) => r['passport_url']?.toString()).firstWhere(
          (u) => u != null && u.isNotEmpty,
          orElse: () => null,
        );

    // Opened with pushReplacement: back leaves the app, never the parent side.
    return TPage(
        showBack: false,
        onRefresh: _refresh,
        children: [
          TMaxWidth(
            maxWidth: 680,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    TAvatar(imageUrl: photo, name: widget.profile.name, size: 56, background: TD.purple(d)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Hi ${widget.profile.name}!',
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: TD.h(d, size: 26)),
                          Text(
                            records.length > 1 ? 'You are at ${records.length} schools' : 'Welcome back',
                            style: TD.u(d, size: 13),
                          ),
                        ],
                      ),
                    ),
                    TPill(
                      'Switch',
                      small: true,
                      leading: const Icon(Icons.switch_account_rounded, size: 15),
                      onTap: () => switchFamilyProfile(context),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const TridetaNoticeBanner(),
                const TLabel('My schools'),
                TGroup(
                  children: [
                    for (final r in records)
                      TRow(
                        leading: TAvatar(
                          imageUrl: (r['schools'] as Map?)?['logo_url']?.toString(),
                          name: (r['schools'] as Map?)?['name']?.toString() ?? 'S',
                          size: 40,
                        ),
                        title: (r['schools'] as Map?)?['name']?.toString() ?? 'School',
                        subtitle: r['class_level']?.toString() ?? '',
                        chevron: false,
                      ),
                  ],
                ),
                const TLabel('Practice'),
                if (quizKids.isEmpty)
                  TCard(
                    color: TD.card(d),
                    icon: Icons.quiz_outlined,
                    title: 'Practice quizzes',
                    subtitle: records.length > 1
                        ? 'Your schools have not switched quizzes on yet.'
                        : 'Your school has not switched quizzes on yet.',
                  )
                else
                  TCard(
                    color: TD.purple(d),
                    icon: Icons.quiz_outlined,
                    title: 'Practice quizzes',
                    subtitle: "Practise this week's lessons",
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => ChildQuizHubScreen(children: quizKids)),
                    ),
                  ),
                FutureBuilder<Set<String>>(
                  future: _social,
                  builder: (context, snap) {
                    final on = snap.data ?? const <String>{};
                    final withFeed = records.where((r) => on.contains(r['school_id']?.toString())).toList();
                    if (withFeed.isEmpty) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const TLabel('School news'),
                        for (final r in withFeed)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: TCard(
                              color: TD.mint(d),
                              icon: Icons.dynamic_feed_rounded,
                              title: (r['schools'] as Map?)?['name']?.toString() ?? 'School feed',
                              subtitle: 'News and photos for students',
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => SchoolFeedScreen(
                                    schoolId: r['school_id'].toString(),
                                    schoolName: (r['schools'] as Map?)?['name']?.toString() ?? 'School',
                                    schoolLogo: (r['schools'] as Map?)?['logo_url']?.toString(),
                                    viewAs: r,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ],
    );
  }
}
