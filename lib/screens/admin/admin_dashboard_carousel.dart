import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

class AdminDashboardCarousel extends StatefulWidget {
  final Map<String, dynamic>? latestAlert;
  final Color primaryColor;
  final bool isDark;

  const AdminDashboardCarousel({
    super.key,
    this.latestAlert,
    required this.primaryColor,
    required this.isDark,
  });

  @override
  State<AdminDashboardCarousel> createState() => _AdminDashboardCarouselState();
}

class _AdminDashboardCarouselState extends State<AdminDashboardCarousel> {
  late PageController _pageController;
  int _currentPage = 0;
  Timer? _timer;
  late List<Widget> _carouselItems;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: 0);
    _buildItems();
    _startAutoSlide();
  }

  @override
  void didUpdateWidget(covariant AdminDashboardCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.latestAlert != widget.latestAlert ||
        oldWidget.isDark != widget.isDark) {
      _buildItems();
    }
  }

  void _buildItems() {
    _carouselItems = [];

    // 1. Add the latest alert if it exists
    if (widget.latestAlert != null) {
      _carouselItems.add(_buildAlertCard(widget.latestAlert!));
    }

    // 2. Add the Step-by-Step Instruction Cards for Admins
    _carouselItems.addAll([
      _buildInstructionCard(
        title: "Step 1: Configuration",
        description:
            "Start by defining your active classes, subjects, and academic terms in the 'System Config' module.",
        icon: Icons.settings_suggest_rounded,
        color: widget.primaryColor,
      ),
      _buildInstructionCard(
        title: "Step 2: Financial Control",
        description:
            "Use the Finance Centre to establish fee structures before recording payments or sending debtor alerts.",
        icon: Icons.account_balance_wallet_rounded,
        color: Colors.green,
      ),
      _buildInstructionCard(
        title: "Step 3: Academic Engine",
        description:
            "Teachers enter scores, but you control the final 'Compute & Publish' action in the Master Broadsheet.",
        icon: Icons.school_rounded,
        color: Colors.purple,
      ),
    ]);
  }

  void _startAutoSlide() {
    _timer = Timer.periodic(const Duration(seconds: 6), (timer) {
      if (_pageController.hasClients) {
        int nextPage = _currentPage + 1;
        if (nextPage >= _carouselItems.length) nextPage = 0;
        _pageController.animateToPage(
          nextPage,
          duration: const Duration(milliseconds: 600),
          curve: Curves.fastOutSlowIn,
        );
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  Widget _buildAlertCard(Map<String, dynamic> alert) {
    String title = alert['title'] ?? 'New Announcement';
    String message = alert['message'] ?? '';

    String type = (alert['type'] ?? '').toString().toLowerCase();
    Color alertColor = type.contains('urgent') ? Colors.redAccent : Colors.teal;

    return _buildBaseCard(
      color: alertColor,
      icon: Icons.campaign_rounded,
      title: "LATEST: $title",
      description: message,
      isAlert: true,
    );
  }

  Widget _buildInstructionCard({
    required String title,
    required String description,
    required IconData icon,
    required Color color,
  }) {
    return _buildBaseCard(
      color: color,
      icon: icon,
      title: title,
      description: description,
      isAlert: false,
    );
  }

  Widget _buildBaseCard({
    required Color color,
    required IconData icon,
    required String title,
    required String description,
    required bool isAlert,
  }) {
    final bool d = widget.isDark;
    final Color bg = isAlert
        ? TD.yellow(d)
        : TD.pastel(2 + _carouselItems.length, d);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(TD.rCard)),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          TChip(icon: icon, color: isAlert && color == Colors.redAccent ? TD.danger(d) : null),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (isAlert)
                  Text('LATEST ANNOUNCEMENT', style: TD.label(d).copyWith(color: TD.ink(d), fontSize: 11.5)),
                Text(
                  isAlert ? title.replaceFirst('LATEST: ', '') : title,
                  style: TD.t(d),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  description,
                  style: TD.u(d),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_carouselItems.isEmpty) return const SizedBox.shrink();
    final d = widget.isDark;
    return Column(
      children: [
        SizedBox(
          height: 112,
          child: PageView.builder(
            controller: _pageController,
            onPageChanged: (index) => setState(() => _currentPage = index),
            itemCount: _carouselItems.length,
            itemBuilder: (context, index) => _carouselItems[index],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(_carouselItems.length, (index) {
            final on = _currentPage == index;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              height: 6,
              width: on ? 22 : 6,
              decoration: BoxDecoration(
                color: on ? TD.ink(d) : (d ? const Color(0xFF3A3B40) : const Color(0xFFD7D9DE)),
                borderRadius: BorderRadius.circular(3),
              ),
            );
          }),
        ),
      ],
    );
  }
}
