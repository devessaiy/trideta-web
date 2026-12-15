import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/screens/super_admin/owner_views/school_master_details_screen.dart';
import 'package:trideta_v2/screens/super_admin/owner_views/school_verification_review_screen.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/utils/fetch_all.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

/// Trideta's client schools, laid out like the school's Students module:
/// search, an overview, groups (by subscription state), then a list.
class OwnerSchoolsManagementView extends StatefulWidget {
  const OwnerSchoolsManagementView({super.key});

  @override
  State<OwnerSchoolsManagementView> createState() => _OwnerSchoolsManagementViewState();
}

class _Group {
  final String name;
  final IconData icon;
  final bool Function(Map<String, dynamic>) test;
  const _Group(this.name, this.icon, this.test);
}

String _status(Map<String, dynamic> s) => (s['subscription_status'] ?? 'active').toString();

/// Days until a paid plan runs out, or null when it does not apply.
int? _daysLeft(Map<String, dynamic> s) {
  if (_status(s) != 'active' || s['is_free_granted'] == true) return null;
  if ((s['subscription_tier'] ?? 'tier_1') == 'tier_1') return null;
  final e = DateTime.tryParse(s['subscription_expiry_date']?.toString() ?? '');
  return e?.difference(DateTime.now()).inDays;
}

final _groups = <_Group>[
  _Group('Active', Icons.verified_rounded, (s) => _status(s) == 'active'),
  _Group('Expiring soon', Icons.hourglass_bottom_rounded, (s) => (_daysLeft(s) ?? 999) <= 14),
  _Group('Paused', Icons.pause_circle_rounded, (s) => _status(s) == 'paused_payment'),
  _Group('Ended', Icons.block_rounded, (s) => _status(s) == 'terminated'),
  _Group('Free', Icons.card_giftcard_rounded, (s) => s['is_free_granted'] == true),
  _Group('Not verified', Icons.gpp_maybe_rounded,
      (s) => s['verification_status'] != null && s['verification_status'] != 'approved'),
];

const _sorts = ['Newest', 'Name A-Z', 'Expiring first'];

class _OwnerSchoolsManagementViewState extends State<OwnerSchoolsManagementView> {
  final _db = Supabase.instance.client;
  final _search = TextEditingController();
  String _query = '';
  String? _group;
  String _sort = _sorts.first;

  List<Map<String, dynamic>> _schools = [];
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
      final rows = await fetchAllRows(() => _db.from('schools').select());
      if (!mounted) return;
      setState(() {
        _schools = rows;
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

  int get _waiting => _schools
      .where((s) => s['verification_status'] == 'pending_review')
      .length;

  List<Map<String, dynamic>> get _shown {
    var list = List<Map<String, dynamic>>.from(_schools);
    if (_group != null) list = list.where(_groups.firstWhere((g) => g.name == _group).test).toList();
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list.where((s) {
        bool has(String k) => (s[k] ?? '').toString().toLowerCase().contains(q);
        return has('name') || has('acronym') || has('contact_email') || has('contact_phone') || has('address');
      }).toList();
    }
    switch (_sort) {
      case 'Name A-Z':
        list.sort((a, b) => (a['name'] ?? '').toString().toLowerCase().compareTo((b['name'] ?? '').toString().toLowerCase()));
      case 'Expiring first':
        list.sort((a, b) => (_daysLeft(a) ?? 1 << 30).compareTo(_daysLeft(b) ?? 1 << 30));
      default:
        list.sort((a, b) => (b['created_at'] ?? '').toString().compareTo((a['created_at'] ?? '').toString()));
    }
    return list;
  }

  Future<void> _open(Map<String, dynamic> s) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => SchoolMasterDetailsScreen(school: s)));
    _load();
  }

  Widget _sortButton(bool d) => PopupMenuButton<String>(
        tooltip: 'Sort',
        initialValue: _sort,
        onSelected: (v) => setState(() => _sort = v),
        itemBuilder: (_) => [for (final s in _sorts) PopupMenuItem(value: s, child: Text(s))],
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: TD.card(d), shape: BoxShape.circle),
          child: Icon(Icons.sort_rounded, color: TD.ink(d), size: 22),
        ),
      );

  Widget _schoolRow(Map<String, dynamic> s, bool d) {
    final status = _status(s);
    final days = _daysLeft(s);
    final tier = (s['subscription_tier'] ?? 'tier_1').toString().replaceAll('tier_', 'Tier ');
    return TRow(
      leading: TAvatar(imageUrl: s['logo_url']?.toString(), name: (s['name'] ?? 'S').toString(), size: 44),
      title: (s['name'] ?? 'Unnamed school').toString(),
      subtitle: [
        if ((s['acronym'] ?? '').toString().isNotEmpty) s['acronym'],
        tier,
        if (s['is_free_granted'] == true) 'Free',
      ].join(' · '),
      trailing: status == 'terminated'
          ? const TTag('Ended', tone: TTone.danger)
          : status == 'paused_payment'
              ? const TTag('Paused', tone: TTone.warning)
              : days != null && days <= 14
                  ? TTag(days < 0 ? 'Expired' : (days == 0 ? 'Today' : '${days}d left'), tone: TTone.warning)
                  : null,
      onTap: () => _open(s),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final bool isDesktop = MediaQuery.of(context).size.width > 800;
    final bool overview = _group == null && _query.trim().isEmpty;
    final children = <Widget>[];

    if (_group != null) {
      final count = _schools.where(_groups.firstWhere((g) => g.name == _group).test).length;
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
                  Text('$count ${count == 1 ? 'school' : 'schools'}', style: TD.u(d, size: 13)),
                ],
              ),
            ),
            _sortButton(d),
          ],
        ),
        const SizedBox(height: 14),
        TChoiceRow(options: [for (final g in _groups) g.name], selected: _group, onSelected: (g) => setState(() => _group = g)),
        const SizedBox(height: 12),
      ]);
    } else {
      children.add(TPageTitle('Schools', subtitle: 'Client schools and subscriptions', trailing: _sortButton(d)));
    }

    children.add(
      TSearchField(
        controller: _search,
        hint: _group == null ? 'Search schools, acronyms, contacts' : 'Search ${_group!.toLowerCase()}',
        onChanged: (v) => setState(() => _query = v),
        onClear: _query.isEmpty
            ? null
            : () {
                _search.clear();
                setState(() => _query = '');
              },
      ),
    );

    if (_loading && _schools.isEmpty) {
      children.add(Padding(padding: const EdgeInsets.only(top: 60), child: Center(child: CircularProgressIndicator(strokeWidth: 2.6, color: TD.ink(d)))));
    } else if (_failed && _schools.isEmpty) {
      children.add(TEmpty(
        icon: Icons.cloud_off_rounded,
        title: 'Could not load schools',
        message: 'Check your connection.',
        action: TButton('Try again', secondary: true, expand: false, onPressed: _load),
      ));
    } else if (overview) {
      int count(String g) => _schools.where(_groups.firstWhere((x) => x.name == g).test).length;
      children.addAll([
        const SizedBox(height: 16),
        THero(
          label: 'Client schools',
          value: '${_schools.length}',
          caption: '${count('Active')} active · ${count('Paused')} paused · ${count('Ended')} ended',
          trailing: TPill('${count('Free')} free', leading: Icon(Icons.card_giftcard_rounded, size: 15, color: TD.ink(d))),
        ),
        if (_waiting > 0) ...[
          const SizedBox(height: 4),
          TCard(
            color: TD.yellow(d),
            icon: Icons.verified_user_outlined,
            title: '$_waiting school${_waiting == 1 ? '' : 's'} waiting for verification',
            subtitle: 'Review the live photo, then approve or reject',
            onTap: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const SchoolVerificationReviewScreen()));
              _load();
            },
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
        const TLabel('All schools'),
        ...TGroup.lazy(context, [for (final s in _shown) _schoolRow(s, d)]),
      ]);
    } else {
      final list = _shown;
      if (_group == null) children.add(TLabel('Results (${list.length})'));
      if (_group != null) children.add(const SizedBox(height: 4));
      if (list.isEmpty) {
        children.add(const TEmpty(icon: Icons.search_off_rounded, title: 'No schools found', message: 'Try another name or acronym.'));
      } else {
        children.addAll(TGroup.lazy(context, [for (final s in list) _schoolRow(s, d)]));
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
            // One child per row: only rows on screen load their logos.
            children: [for (final c in children) TMaxWidth(maxWidth: 820, child: c)],
          ),
        ),
      ),
    );
  }
}
