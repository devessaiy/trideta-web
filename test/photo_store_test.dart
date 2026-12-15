import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:trideta_v2/services/photo_store.dart';

const _key = 'r2:photos/student_passports/00000000-0000-0000-0000-000000000001/'
    '00000000-0000-0000-0000-000000000002.png';

Uint8List _photo(int w, int h) =>
    Uint8List.fromList(img.encodePng(img.Image(width: w, height: h)));

Future<ui.Image> _resolve(WidgetTester tester, ImageProvider p, ImageConfiguration c) async {
  return (await tester.runAsync(() {
    final done = Completer<ui.Image>();
    p.resolve(c).addListener(ImageStreamListener(
      (info, _) => done.complete(info.image),
      onError: (e, s) => done.completeError(e, s),
    ));
    return done.future;
  }))!;
}

void main() {
  group('R2Image decode size', () {
    test('picks the smallest step that covers the space shown', () async {
      Future<int?> side(Size? s, double dpr) async =>
          (await const R2Image(_key).obtainKey(ImageConfiguration(size: s, devicePixelRatio: dpr))).decodeSide;
      expect(await side(const Size(48, 48), 2.75), 192); // 132 px
      expect(await side(const Size(60, 60), 1.0), 96);
      expect(await side(const Size(120, 200), 3.0), 384); // 360 px
      expect(await side(const Size(400, 400), 3.0), isNull); // bigger than any step: full photo
      expect(await side(null, 3.0), isNull); // size unknown: full photo
    });

    test('the same photo in the same space is the same cache entry', () async {
      const c = ImageConfiguration(size: Size(48, 48), devicePixelRatio: 2);
      expect(await const R2Image(_key).obtainKey(c), await const R2Image(_key).obtainKey(c));
      expect(const R2Image(_key), const R2Image(_key));
    });

    testWidgets('a large photo in a small avatar decodes small, keeping its shape', (tester) async {
      PhotoStore.debugRemember(_key, _photo(1200, 1600));
      final small = await _resolve(
        tester,
        const R2Image(_key),
        const ImageConfiguration(size: Size(48, 48), devicePixelRatio: 2),
      );
      expect([small.width, small.height], [96, 128]);

      final full = await _resolve(tester, const R2Image(_key), ImageConfiguration.empty);
      expect([full.width, full.height], [1200, 1600]);
    });

    testWidgets('a photo smaller than the space is never enlarged', (tester) async {
      const key = 'r2:photos/staff_passports/00000000-0000-0000-0000-000000000001/'
          '00000000-0000-0000-0000-000000000003.png';
      PhotoStore.debugRemember(key, _photo(80, 100));
      final i = await _resolve(
        tester,
        const R2Image(key),
        const ImageConfiguration(size: Size(96, 96), devicePixelRatio: 3),
      );
      expect([i.width, i.height], [80, 100]);
    });
  });

  group('download queue', () {
    test('runs at most six at once, newest waiting first', () async {
      var running = 0, most = 0;
      final order = <int>[];
      final gates = List.generate(10, (_) => Completer<void>());
      final jobs = [
        for (var i = 0; i < 10; i++)
          PhotoStore.debugInTurn(() async {
            running++;
            most = running > most ? running : most;
            order.add(i);
            await gates[i].future;
            running--;
          }),
      ];
      await pumpEventQueue();
      expect(order, [0, 1, 2, 3, 4, 5]);
      gates[0].complete();
      await pumpEventQueue();
      expect(order.last, 9); // the newest waiting job goes next
      for (final g in gates) {
        if (!g.isCompleted) g.complete();
      }
      await Future.wait(jobs);
      expect(most, 6);
      expect(order.toSet().length, 10);
    });

    test('a failed download frees its slot', () async {
      await expectLater(PhotoStore.debugInTurn<void>(() async => throw StateError('x')), throwsStateError);
      final ok = await Future.wait([for (var i = 0; i < 8; i++) PhotoStore.debugInTurn(() async => i)]);
      expect(ok, [0, 1, 2, 3, 4, 5, 6, 7]);
    });
  });
}
