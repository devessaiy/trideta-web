import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/screens/admin/admin_dashboard_carousel.dart';
import 'package:trideta_v2/screens/admin/admin_promo_carousel.dart';

void main() {
  Widget host(Widget child, double textScale) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: const Size(320, 640), textScaler: TextScaler.linear(textScale)),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [child]),
            ),
          ),
        ),
      );

  for (final scale in [1.0, 1.6, 2.0]) {
    testWidgets('announcement and setup cards fit at text size $scale', (tester) async {
      tester.view.physicalSize = const Size(320 * 3, 640 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(host(
        AdminDashboardCarousel(
          latestAlert: {'title': 'Very long announcement title ' * 4, 'message': 'A long message. ' * 30},
          primaryColor: Colors.blue,
          isDark: false,
        ),
        scale,
      ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      // The announcement shows once (the measuring copies are not on screen).
      expect(find.text('LATEST ANNOUNCEMENT'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('website card fits at text size $scale', (tester) async {
      tester.view.physicalSize = const Size(320 * 3, 640 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(host(const AdminPromoSlides(websiteLive: false, autoSlide: false), scale));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(find.text('Set it up'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('normal cards keep the strip at its usual height', (tester) async {
    tester.view.physicalSize = const Size(400 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(
      const AdminDashboardCarousel(primaryColor: Colors.blue, isDark: false),
      1.0,
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getSize(find.byType(PageView)).height, 112);
    await tester.pumpWidget(const SizedBox());
  });
}
