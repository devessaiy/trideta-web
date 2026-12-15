import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/screens/admin/admin_promo_carousel.dart';
import 'package:trideta_v2/services/trideta_notices.dart';
import 'package:trideta_v2/widgets/trideta_notice_card.dart';

TridetaNotice notice(String id, {bool major = false, String? link, int ageDays = 1, DateTime? to}) => TridetaNotice(
      id: id,
      title: 'Notice $id',
      body: 'Body of $id',
      major: major,
      actionNeeded: 'Update the app',
      whatToExpect: 'Faster results',
      linkLabel: link == null ? null : 'Open',
      linkUrl: link,
      activeFrom: DateTime.now().subtract(Duration(days: ageDays)),
      activeTo: to,
      createdAt: DateTime.now(),
    );

Widget host(Widget child) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child)));

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('TridetaNotice model', () {
    test('reads a database row', () {
      final n = TridetaNotice.fromMap({
        'id': 'a',
        'title': 'T',
        'body': 'B',
        'severity': 'major',
        'action_needed': '  ',
        'link_url': 'https://trideta.example',
        'active_from': '2026-12-01T00:00:00Z',
        'active_to': null,
        'created_at': '2026-12-01T00:00:00Z',
      });
      expect(n.major, isTrue);
      expect(n.actionNeeded, isNull, reason: 'blank text counts as empty');
      expect(n.link?.host, 'trideta.example');
    });

    test('only https links can be opened', () {
      expect(notice('a', link: 'http://x.com').link, isNull);
      expect(notice('a', link: 'javascript:alert(1)').link, isNull);
      expect(notice('a', link: 'https://x.com/a').link, isNotNull);
    });

    test('status, sorting and headline', () {
      final now = DateTime.now();
      final ended = notice('e', ageDays: 5, to: now.subtract(const Duration(days: 1)));
      final scheduled = TridetaNotice(id: 's', title: 's', body: 's', activeFrom: now.add(const Duration(days: 1)), createdAt: now);
      expect(ended.statusAt(now), 'Ended');
      expect(scheduled.statusAt(now), 'Scheduled');
      expect(notice('l').statusAt(now), 'Live');

      final sorted = TridetaNotices.sort([notice('old', ageDays: 3), notice('new'), notice('big', major: true, ageDays: 9), ended, scheduled], now);
      expect(sorted.map((n) => n.id), ['big', 'new', 'old']);

      final feed = NoticeFeed(sorted, {'big'});
      expect(feed.undismissed.map((n) => n.id), ['new', 'old']);
      expect(feed.headline!.id, 'new');
      expect(NoticeFeed(sorted, {'big', 'new', 'old'}).headline!.id, 'big', reason: 'all read: newest still shows');
    });
  });

  group('Notice banner', () {
    testWidgets('shows undismissed notices and hides one when closed', (tester) async {
      final closed = <String>[];
      await tester.pumpWidget(host(TridetaNoticeBanner(
        feed: NoticeFeed([notice('1', major: true), notice('2'), notice('3')], {'3'}),
        onDismissForTest: (id) async => closed.add(id),
      )));
      expect(find.text('Notice 1'), findsOneWidget);
      expect(find.text('IMPORTANT UPDATE'), findsOneWidget);
      expect(find.text('Notice 2'), findsOneWidget);
      expect(find.text('Notice 3'), findsNothing, reason: 'already dismissed');

      await tester.tap(find.byTooltip('Dismiss').first);
      await tester.pumpAndSettle();
      expect(find.text('Notice 1'), findsNothing);
      expect(closed, ['1']);
    });

    testWidgets('shows nothing when there are no notices', (tester) async {
      await tester.pumpWidget(host(const TridetaNoticeBanner(feed: NoticeFeed.empty)));
      expect(find.byType(TridetaNoticeCard), findsNothing);
    });

    testWidgets('tapping opens the full notice with what to do and expect', (tester) async {
      var closed = 0;
      await tester.pumpWidget(host(TridetaNoticeCard(notice: notice('9', link: 'https://x.com'), onDismiss: () => closed++)));
      await tester.tap(find.text('Notice 9'));
      await tester.pumpAndSettle();
      expect(find.text('What you should do'), findsOneWidget);
      expect(find.text('Update the app'), findsOneWidget);
      expect(find.text('What to expect'), findsOneWidget);
      expect(find.text('Open'), findsOneWidget);
      await tester.tap(find.text('Got it, hide this'));
      await tester.pumpAndSettle();
      expect(closed, 1);
    });
  });

  group('Admin ads carousel', () {
    Future<void> settle(WidgetTester t) async {
      await t.pump(const Duration(milliseconds: 100));
    }

    testWidgets('slide 1 is the website promo, slide 2 the latest notice', (tester) async {
      var websiteTaps = 0, noticeTaps = 0;
      await tester.pumpWidget(host(AdminPromoSlides(
        websiteLive: false,
        notice: notice('n', major: true),
        noticeUnread: true,
        autoSlide: false,
        onOpenWebsite: () => websiteTaps++,
        onOpenNotice: () => noticeTaps++,
      )));
      await settle(tester);

      expect(find.text('Your school website is ready'), findsOneWidget);
      expect(find.text('Set it up'), findsOneWidget);
      await tester.tap(find.text('Set it up'));
      await tester.pump();
      expect(websiteTaps, 1);

      await tester.drag(find.byType(PageView), const Offset(-500, 0));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Notice n'), findsOneWidget);
      expect(find.text('NEW'), findsOneWidget);
      expect(find.text('FROM TRIDETA · IMPORTANT'), findsOneWidget);
      await tester.tap(find.text('Read'));
      expect(noticeTaps, 1);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('live website wording and no notice slide without a notice', (tester) async {
      await tester.pumpWidget(host(const AdminPromoSlides(websiteLive: true, websitePosts: 3, autoSlide: false)));
      await settle(tester);
      expect(find.text('Share news on your website'), findsOneWidget);
      expect(find.textContaining('3 website posts'), findsOneWidget);
      expect(find.byKey(const ValueKey('promo-notice')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('moves to the next slide by itself', (tester) async {
      await tester.pumpWidget(host(AdminPromoSlides(websiteLive: true, notice: notice('auto'))));
      await settle(tester);
      expect(find.text('Notice auto'), findsNothing);
      await tester.pump(const Duration(seconds: 6));
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Notice auto'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('fits a small phone in dark mode without overflow', (tester) async {
      tester.view.physicalSize = const Size(320 * 3, 640 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(20),
            child: AdminPromoSlides(websiteLive: false, notice: notice('long ' * 20), autoSlide: false),
          ),
        ),
      ));
      await settle(tester);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
