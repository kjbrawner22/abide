import 'package:abide/controller.dart';
import 'package:abide/platform/abide_platform.dart';
import 'package:abide/platform/demo_platform.dart';
import 'package:abide_core/abide_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

DemoPlatform android() => DemoPlatform(kind: PlatformKind.android);

Future<void> openHomeRow(WidgetTester tester, String label) async {
  await tester.scrollUntilVisible(find.text(label), 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(find.text(label));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Scripture holds notifications while open, and lets go on leaving', (tester) async {
    final p = android();
    final h = await pumpAbide(tester, platform: p, at: DateTime(2026, 12, 7, 12));
    expect(p.focusCalls, isEmpty);

    await openHomeRow(tester, 'Scripture');
    expect(p.focusCalls.single, h.time.value.add(AppController.focusLease));

    // Into a chapter and back: still one focus, no flapping.
    await tester.tap(find.text('Ruth'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1'));
    await tester.pumpAndSettle();
    expect(p.focusCalls, hasLength(1));

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(p.focusCalls.last, isNull, reason: 'ended on leaving Scripture');
  });

  testWidgets('the focus is renewed every minute while you stay', (tester) async {
    final p = android();
    await pumpAbide(tester, platform: p, at: DateTime(2026, 12, 7, 12));
    await openHomeRow(tester, 'Prayer list & journal');
    await tester.pump(const Duration(minutes: 1, seconds: 1));
    await tester.pump(const Duration(minutes: 1, seconds: 1));
    expect(p.focusCalls.whereType<DateTime>().length, 3);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(p.focusCalls.last, isNull);
  });

  testWidgets('leaving Abide ends the focus; coming back resumes it', (tester) async {
    final p = android();
    final h = await pumpAbide(tester, platform: p, at: DateTime(2026, 12, 7, 12));
    await openHomeRow(tester, 'Midday prayer');
    expect(p.focusCalls.last, isNotNull);
    h.controller.setForeground(false);
    expect(p.focusCalls.last, isNull);
    h.controller.setForeground(true);
    expect(p.focusCalls.last, isNotNull);
  });

  testWidgets('the setting turns it off', (tester) async {
    final p = android();
    await pumpAbide(tester,
        platform: p,
        at: DateTime(2026, 12, 7, 12),
        state: AbideState.initial().copyWith(onboarded: true, quietWhileReading: false));
    await openHomeRow(tester, 'Scripture');
    expect(p.focusCalls, isEmpty);
  });

  testWidgets('not on iPhone or previews', (tester) async {
    final p = DemoPlatform();
    await pumpAbide(tester, platform: p, at: DateTime(2026, 12, 7, 12));
    await openHomeRow(tester, 'Scripture');
    expect(p.focusCalls, isEmpty);
  });
}
