import 'package:abide/controller.dart';
import 'package:abide/main.dart';
import 'package:abide/platform/demo_platform.dart';
import 'package:abide_core/abide_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// A tiny Bible: every chapter of a few books, each verse reading "BOOK c:v".
Bible fakeBible() {
  List<List<String>> book(String code, int chapters) => [
        for (var c = 1; c <= chapters; c++) [for (var v = 1; v <= 40; v++) '$code $c:$v']
      ];
  return Bible(id: 'web', name: 'Test', books: {
    for (final b in bibleBooks) b.code: book(b.code, b.code == 'PSA' ? 150 : 30),
  });
}

/// A controllable clock for tests.
class FakeTime {
  FakeTime(this.value);
  DateTime value;
  void advance(Duration d) => value = value.add(d);
}

class Harness {
  Harness(this.controller, this.platform, this.store, this.time);
  final AppController controller;
  final DemoPlatform platform;
  final MemoryStateStore store;
  final FakeTime time;
}

/// Sunday 2026-12-06 at [hour]:[minute] unless [at] is given.
Future<Harness> pumpAbide(
  WidgetTester tester, {
  AbideState? state,
  DateTime? at,
  DemoPlatform? platform,
}) async {
  // A phone-sized screen (360×800 logical).
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final time = FakeTime(at ?? DateTime(2026, 12, 6, 14));
  platform ??= DemoPlatform();
  final store = MemoryStateStore(state ?? AbideState.initial().copyWith(onboarded: true));
  final controller = AppController(
    platform: platform,
    store: store,
    bibleLoader: (_) async => fakeBible(),
    pinHasher: const PinHasher(iterations: 5),
    now: () => time.value,
  );
  await tester.pumpWidget(AbideApp(controller: controller));
  await controller.load();
  await tester.pumpAndSettle();
  return Harness(controller, platform, store, time);
}
