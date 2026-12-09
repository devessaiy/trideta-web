import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'login_screen.dart'; // Make sure this path is correct for your project

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController(initialPage: 0);
  int _currentPage = 0;

  // 🚨 The Content for your 3 swipeable cards
  final List<Map<String, dynamic>> onboardingData = [
    {
      "title": "Welcome to TriDeta",
      "description":
          "The all-in-one smart school management system designed to make administration seamless.",
      "icon": Icons.school,
    },
    {
      "title": "Connect Everyone",
      "description":
          "Bridge the gap between Admins, Teachers, Parents, and Students in one unified platform.",
      "icon": Icons.people_alt_outlined,
    },
    {
      "title": "Real-Time Insights",
      "description":
          "Track attendance, manage finances, and monitor academic performance with powerful analytics.",
      "icon": Icons.insights,
    },
  ];

  // 🚨 Saves that the user has seen this, then teleports them to the Login Screen
  Future<void> _completeOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('has_seen_onboarding', true);

    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => const LoginScreen()),
    );
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = TD.dark(context);
    final bool last = _currentPage == onboardingData.length - 1;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            children: [
              // --- SKIP BUTTON ---
              Align(
                alignment: Alignment.topRight,
                child: TextButton(onPressed: _completeOnboarding, child: const Text("Skip")),
              ),

              // --- SWIPEABLE CARDS ---
              Expanded(
                child: PageView.builder(
                  controller: _pageController,
                  onPageChanged: (int page) => setState(() => _currentPage = page),
                  itemCount: onboardingData.length,
                  itemBuilder: (context, index) {
                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: double.infinity,
                          height: 220,
                          decoration: BoxDecoration(
                            color: TD.pastel(index, isDark),
                            borderRadius: BorderRadius.circular(32),
                          ),
                          alignment: Alignment.center,
                          child: TChip(icon: onboardingData[index]["icon"], size: 96, round: true),
                        ),
                        const SizedBox(height: 32),
                        Text(onboardingData[index]["title"], style: TD.h(isDark, size: 32)),
                        const SizedBox(height: 10),
                        Text(
                          onboardingData[index]["description"],
                          style: TD.u(isDark, size: 16).copyWith(height: 1.5),
                        ),
                      ],
                    );
                  },
                ),
              ),

              // --- DOTS + BUTTON ---
              Padding(
                padding: const EdgeInsets.only(bottom: 20, top: 12),
                child: Row(
                  children: [
                    Row(
                      children: List.generate(
                        onboardingData.length,
                        (index) => AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          margin: const EdgeInsets.only(right: 6),
                          height: 6,
                          width: _currentPage == index ? 22 : 6,
                          decoration: BoxDecoration(
                            color: _currentPage == index
                                ? TD.ink(isDark)
                                : (isDark ? const Color(0xFF3A3B40) : const Color(0xFFD7D9DE)),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    TButton(
                      last ? "Get started" : "Next",
                      expand: false,
                      onPressed: () {
                        if (last) {
                          _completeOnboarding();
                        } else {
                          _pageController.nextPage(
                            duration: const Duration(milliseconds: 400),
                            curve: Curves.easeInOut,
                          );
                        }
                      },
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
}
