import 'package:flutter_test/flutter_test.dart';
import 'package:trideta_v2/screens/admin/remark_bands.dart';

void main() {
  const bands = RemarkBands.defaults;

  test('each score gets the band it reaches', () {
    expect(RemarkBands.remarkFor(100, bands), bands[0].text);
    expect(RemarkBands.remarkFor(70, bands), bands[0].text);
    expect(RemarkBands.remarkFor(69.99, bands), bands[1].text);
    expect(RemarkBands.remarkFor(50, bands), bands[2].text);
    expect(RemarkBands.remarkFor(44, bands), bands[4].text);
    expect(RemarkBands.remarkFor(0, bands), bands[5].text);
  });

  test('no score or no matching band gives no remark', () {
    expect(RemarkBands.remarkFor(null, bands), isNull);
    expect(RemarkBands.remarkFor(30, const [RemarkBand(40, 'Pass')]), isNull);
  });

  test('bands work in any order and empty remarks are skipped', () {
    const mixed = [RemarkBand(0, 'Low'), RemarkBand(80, ''), RemarkBand(50, 'Mid')];
    expect(RemarkBands.remarkFor(90, mixed), 'Mid');
    expect(RemarkBands.remarkFor(10, mixed), 'Low');
  });

  test('average is the mean of the subject totals', () {
    expect(RemarkBands.averageOf([60, 80, null]), 70);
    expect(RemarkBands.averageOf(const []), isNull);
  });
}
