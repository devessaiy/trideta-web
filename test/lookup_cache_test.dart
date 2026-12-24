import 'package:flutter_test/flutter_test.dart';
import 'package:trideta_v2/services/lookup_cache.dart';

void main() {
  setUp(LookupCache.clear);

  test('cached fee rows come back as typed rows, first and second time', () async {
    var calls = 0;
    Future<List<Map<String, dynamic>>> fetch() async {
      calls++;
      return [
        {'id': 'a', 'amount': 1000, 'applicable_classes': ['JSS1']},
        {'id': 'b', 'amount': 2500},
      ];
    }

    final first = await LookupCache.rows('fees:x', fetch);
    final second = await LookupCache.rows('fees:x', fetch);
    expect(first, isA<List<Map<String, dynamic>>>());
    expect(second, isA<List<Map<String, dynamic>>>());
    expect(second.length, 2);
    expect(second.first['amount'], 1000);
    expect(calls, 1);

    // Changing one screen's copy never changes what the next one reads.
    first.first['amount'] = 0;
    final third = await LookupCache.rows('fees:x', fetch);
    expect(third.first['amount'], 1000);
  });

  test('cached term row and text come back typed', () async {
    final term = await LookupCache.row(
      'term:x',
      () async => {'current_session': '2026/2027', 'current_term': '1st Term'},
    );
    expect(term, isA<Map<String, dynamic>>());
    expect(term['current_term'], '1st Term');
    final again = await LookupCache.row('term:x', () async => {});
    expect(again['current_session'], '2026/2027');

    expect(await LookupCache.text('me:x', () async => 'school-1'), 'school-1');
    expect(await LookupCache.text('me:y', () async => null), isNull);
  });

  test('a failed lookup is not kept', () async {
    var calls = 0;
    Future<List<Map<String, dynamic>>> failing() async {
      calls++;
      throw StateError('offline');
    }

    await expectLater(LookupCache.rows('fees:z', failing), throwsStateError);
    await Future<void>.delayed(Duration.zero);
    final ok = await LookupCache.rows('fees:z', () async => [{'id': 'c'}]);
    expect(ok.single['id'], 'c');
    expect(calls, 1);
  });

  test('fee rules read the copies the way the screens do', () async {
    final fees = await LookupCache.rows('fees:rules', () async => [
          {
            'id': 'f1',
            'amount': 15000,
            'applicable_classes': ['JSS1', 'JSS2'],
            'applicable_class_ids': null,
            'applicable_categories': '["Regular"]',
          },
        ]);
    final again = await LookupCache.rows('fees:rules', () async => []);
    for (final rows in [fees, again]) {
      final fee = rows.single;
      // The same reads the finance screens and the fee calculator make.
      final List<dynamic> classes = fee['applicable_classes'] ?? [];
      final List<dynamic>? ids = fee['applicable_class_ids'];
      expect(classes, ['JSS1', 'JSS2']);
      expect(ids, isNull);
      expect(fee['applicable_categories'], '["Regular"]');
      expect((fee['amount'] ?? 0).toDouble(), 15000.0);
      expect(fee['id'].toString(), 'f1');
    }
  });

  test('a payment or fee change drops every saved lookup', () async {
    var calls = 0;
    Future<Map<String, dynamic>> fetch() async {
      calls++;
      return {'current_term': '1st Term'};
    }

    await LookupCache.row('term:s', fetch);
    await LookupCache.row('term:s', fetch);
    expect(calls, 1);
    final before = FinanceSignal.changes.value;
    FinanceSignal.changed();
    expect(FinanceSignal.changes.value, before + 1);
    await LookupCache.row('term:s', fetch);
    expect(calls, 2);
  });
}
