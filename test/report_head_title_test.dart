import 'package:flutter_test/flutter_test.dart';
import 'package:trideta_v2/screens/admin/report_designs/report_card_data.dart';

void main() {
  String t(String c) => ReportCardData.headTitleFor(c);

  test('secondary classes get Principal', () {
    for (final c in [
      'JSS 1', 'JSS1', 'JSS THREE', 'JAISS 2', 'SS 1A', 'SS 2B', 'SS3',
      'SSS ONE', 'Senior Secondary 2', 'Junior Secondary 1', 'BASIC 7', 'Basic 9',
      'Basic Seven',
    ]) {
      expect(t(c), 'Principal', reason: c);
    }
  });

  test('creche, nursery and primary classes get Headmaster', () {
    for (final c in [
      'PRIMARY 1', 'PRIMARY 6', 'NURSERY 1A', 'NURSERY2D', 'NUSURY 2E',
      'NURSERY ONE', 'CRECHE', 'KG', 'KG 2', 'KINDERGARTEN', 'Pre-Nursery',
      'Playgroup', 'Reception', 'BASIC 1', 'BASIC FIVE', 'BASIC ONE', 'CLASS3',
      'Class 4',
    ]) {
      expect(t(c), 'Headmaster', reason: c);
    }
  });

  test('names that do not say keep Principal, as before', () {
    for (final c in ['TAHFIZ 4', 'RAUDAH 2', 'ABU HURAIRAH', '100', '']) {
      expect(t(c), 'Principal', reason: c);
    }
  });
}
