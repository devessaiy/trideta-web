import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/screens/super_admin/owner_views/owner_user_detail_screen.dart';
import 'package:trideta_v2/screens/super_admin/owner_views/school_master_details_screen.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/utils/fetch_all.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// Trideta's "Social" tab: everyone who uses the app (staff and parents),
/// blocks and appeals, and which schools have Social Space on. Laid out like
/// the school's Students module: search, an overview, groups, then a list.
class OwnerSocialView extends StatefulWidget {
  const OwnerSocialView({super.key});

  @override
  State<OwnerSocialView> createState() => _OwnerSocialViewState();
}

class _Group {
  final String name;
  final IconData icon;
  final bool Function(Map<String, dynamic>) test;
  const _Group(this.name, this.icon, this.test);
}

String _role(Map<String, dynamic> p) => (p['role'] ?? '').toString().toLowerCase();

final _groups = <_Group>[
  _Group('Admins', Icons.admin_panel_settings_rounded, (p) => _role(p) == 'admin'),
  _Group('Teachers', Icons.co_present_rounded, (p) => _role(p) == 'teacher'),
  _Group('Bursars', Icons.account_balance_wallet_rounded, (p) => _role(p) == 'bursar' || _role(p) == 'finance'),
  _Group('Parents', Icons.family_restroom_rounded, (p) => _role(p) == 'parent'),
  _Group('Blocked', Icons.block_rounded, (p) => p['is_suspended'] == true),
];

class _OwnerSocialViewState extends State<OwnerSocialView> {
  final _db = Supabase.instance.client;
  final _search = TextEditingController();
  String _query = '';
  String? _group; // null = overview

  List<Map<String, dynamic>> _people = [];
  Map<String, Map<String, dynamic>> _schools = {};
  List<Map<String, dynamic>> _appeals = [];
  int _alumniWaiting = 0;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final people = await fetchAllRows(() => _db.from('profiles').select());
      final schools = await fetchAllRows(
        () => _db.from('schools').select('id, name, acronym, logo_url, social_enabled, subscription_status'),
      );
      var appeals = <Map<String, dynamic>>[];
      var alumni = 0;
      try {
        appeals = List<Map<String, dynamic>>.from(
          await _db.from('account_appeals').select().eq('status', 'pending').order('created_at'),
        );
      } catch (_) {
        // Appeals are not set up on this database yet.
      }
      try {
        alumni = (await _db.from('alumni_accounts').select('id').eq('status', 'pending') as List).length;
      } catch (_) {}
      people.sort((a, b) => (a['full_name'] ?? '').toString().toLowerCase().compareTo((b['full_name'] ?? '').toString().toLowerCase()));
      if (!mounted) return;
      setState(() {
        _people = people;
        _schools = {for (final s in schools) s['id'].toString(): s};
        _appeals = appeals;
        _alumniWaiting = alumni;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  String? _schoolName(Map<String, dynamic> p) => _schools[p['school_id']?.toString()]?['name']?.toString();

  List<Map<String, dynamic>> get _shown {
    var list = _people;
    if (_group != null) {
      final g = _groups.firstWhere((g) => g.name == _group);
      list = list.where(g.test).toList();
    }
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list.where((p) {
        bool has(String k) => (p[k] ?? '').toString().toLowerCase().contains(q);
        return has('full_name') || has('email') || has('phone') || has('phone_number') ||
            (_schoolName(p) ?? '').toLowerCase().contains(q);
      }).toList();
    }
    return list;
  }

  Future<void> _openPerson(Map<String, dynamic> p) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => OwnerUserDetailScreen(profile: p, schoolName: _schoolName(p))),
    );
    if (changed == true) _load();
  }

  Future<void> _openAppeals() async {
    final byId = {for (final p in _people) p['id'].toString(): p};
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TPage(
          title: 'Appeals',
          children: [
            TMaxWidth(
              maxWidth: 680,
              child: TGroup(
                children: [
                  for (final a in _appeals)
                    if (byId[a['user_id'].toString()] != null)
                      Builder(builder: (ctx) {
                        final p = byId[a['user_id'].toString()]!;
                        return TRow(
                          leading: TAvatar(imageUrl: p['passport_url']?.toString(), name: (p['full_name'] ?? '?').toString(), size: 40),
                          title: (p['full_name'] ?? 'No name').toString(),
                          subtitle: '${ownerDate(a['created_at'])} · ${a['message']}',
                          onTap: () async {
                            Navigator.pop(ctx);
                            await _openPerson(p);
                          },
                        );
                      }),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openSocialSchools() async {
    final schools = _schools.values.toList()
      ..sort((a, b) {
        final on = (b['social_enabled'] == true ? 1 : 0) - (a['social_enabled'] == true ? 1 : 0);
        return on != 0 ? on : (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString());
      });
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (ctx) => TPage(
          title: 'Social Space',
          children: [
            TMaxWidth(
              maxWidth: 680,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const TNotice(
                    'Switch Social Space on or off from a school\'s page. It also needs the school to be paid and verified.',
                    tone: TTone.info,
                  ),
                  const SizedBox(height: 12),
                  TGroup(
                    children: [
                      for (final s in schools)
                        TRow(
                          leading: TAvatar(imageUrl: s['logo_url']?.toString(), name: (s['name'] ?? 'S').toString(), size: 40),
                          title: (s['name'] ?? 'School').toString(),
                          subtitle: s['acronym']?.toString() ?? '',
                          trailing: s['social_enabled'] == true
                              ? const TTag('On', tone: TTone.success)
                              : const TTag('Off'),
                          onTap: () async {
                            try {
                              final full = await _db.from('schools').select().eq('id', s['id']).single();
                              if (!ctx.mounted) return;
                              await Navigator.push(ctx, MaterialPageRoute(builder: (_) => SchoolMasterDetailsScreen(school: full)));
                            } catch (e) {
                              if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(ownerErr(e))));
                            }
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final bool isDesktop = MediaQuery.of(context).size.width > 800;
    final bool overview = _group == null && _query.trim().isEmpty;
    final children = <Widget>[];

    if (_group != null) {
      final count = _people.where(_groups.firstWhere((g) => g.name == _group).test).length;
      children.addAll([
        Row(
          children: [
            TRoundButton(icon: Icons.arrow_back_rounded, tooltip: 'All groups', onTap: () => setState(() => _group = null)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_group!, style: TD.h(d, size: 22)),
                  Text('$count ${count == 1 ? 'person' : 'people'}', style: TD.u(d, size: 13)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        TChoiceRow(options: [for (final g in _groups) g.name], selected: _group, onSelected: (g) => setState(() => _group = g)),
        const SizedBox(height: 12),
      ]);
    } else {
      children.add(const TPageTitle('Social', subtitle: 'People, blocks, appeals and Social Space'));
    }

    children.add(
      TSearchField(
        controller: _search,
        hint: _group == null ? 'Search people, emails, phones, schools' : 'Search ${_group!.toLowerCase()}',
        onChanged: (v) => setState(() => _query = v),
        onClear: _query.isEmpty
            ? null
            : () {
                _search.clear();
                setState(() => _query = '');
              },
      ),
    );

    if (_loading && _people.isEmpty) {
      children.add(Padding(padding: const EdgeInsets.only(top: 60), child: Center(child: CircularProgressIndicator(strokeWidth: 2.6, color: TD.ink(d)))));
    } else if (_failed && _people.isEmpty) {
      children.add(TEmpty(
        icon: Icons.cloud_off_rounded,
        title: 'Could not load people',
        message: 'Check your connection.',
        action: TButton('Try again', secondary: true, expand: false, onPressed: _load),
      ));
    } else if (overview) {
      final blocked = _people.where((p) => p['is_suspended'] == true).length;
      final socialOn = _schools.values.where((s) => s['social_enabled'] == true).length;
      int count(String g) => _people.where(_groups.firstWhere((x) => x.name == g).test).length;
      children.addAll([
        const SizedBox(height: 16),
        THero(
          label: 'People on Trideta',
          value: '${_people.length}',
          caption: '${count('Parents')} parents · ${count('Teachers')} teachers · ${count('Admins')} admins',
          trailing: TPill('$blocked blocked', leading: Icon(Icons.block_rounded, size: 15, color: TD.ink(d))),
        ),
        if (_appeals.isNotEmpty) ...[
          const SizedBox(height: 4),
          TCard(
            color: TD.yellow(d),
            icon: Icons.gavel_rounded,
            title: '${_appeals.length} appeal${_appeals.length == 1 ? '' : 's'} waiting',
            subtitle: 'Blocked users asking to be unblocked',
            onTap: _openAppeals,
          ),
        ],
        const TLabel('Groups'),
        for (var i = 0; i < _groups.length; i++)
          TCard(
            color: TD.pastel(i, d),
            icon: _groups[i].icon,
            title: _groups[i].name,
            trailing: TPill('${count(_groups[i].name)}'),
            onTap: () => setState(() => _group = _groups[i].name),
          ),
        const TLabel('Social Space'),
        TCard(
          color: TD.mint(d),
          icon: Icons.dynamic_feed_rounded,
          title: '$socialOn of ${_schools.length} schools switched on',
          subtitle: _alumniWaiting == 0
              ? 'Tap to see which schools have it'
              : '$_alumniWaiting alumni waiting for their school to approve',
          onTap: _openSocialSchools,
        ),
      ]);
    } else {
      final list = _shown;
      if (_group == null) children.add(TLabel('Results (${list.length})'));
      if (_group != null) children.add(const SizedBox(height: 4));
      if (list.isEmpty) {
        children.add(const TEmpty(icon: Icons.search_off_rounded, title: 'Nobody found', message: 'Try another name, email or school.'));
      } else {
        children.add(TGroup(
          children: [
            for (final p in list)
              TRow(
                leading: TAvatar(imageUrl: p['passport_url']?.toString(), name: (p['full_name'] ?? '?').toString(), size: 44),
                title: (p['full_name']?.toString().trim().isNotEmpty ?? false) ? p['full_name'].toString() : 'No name',
                subtitle: [ownerRoleLabel(p['role']?.toString()), _schoolName(p) ?? 'No school'].join(' · '),
                trailing: p['is_suspended'] == true ? const TTag('Blocked', tone: TTone.danger) : null,
                onTap: () => _openPerson(p),
              ),
          ],
        ));
      }
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            padding: EdgeInsets.fromLTRB(isDesktop ? 32 : 20, 8, isDesktop ? 32 : 20, 120),
            children: [TMaxWidth(maxWidth: 820, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children))],
          ),
        ),
      ),
    );
  }
}
