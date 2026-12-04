import 'package:abide/platform/abide_platform.dart';
import 'package:abide/platform/demo_platform.dart';
import 'package:abide/screens/pause_screen.dart';
import 'package:abide/screens/peek_screen.dart';
import 'package:abide_core/abide_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

// Monday 22:00 — Night Watch (holds notifications, 3 peeks) is in force.
final mondayNight = DateTime(2026, 12, 7, 22);

DemoPlatform android() => DemoPlatform(kind: PlatformKind.android)
  ..statusValue = const BlockingStatus(
      supported: true, authorized: true, notificationAccess: true, quietModeAccess: true);

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('home says notifications are held, without a count', (tester) async {
    await pumpAbide(tester, at: mondayNight, platform: android());
    expect(find.text('Notifications held until 7:00 AM · 3 peeks left'), findsOneWidget);
    expect(find.textContaining('2 notifications'), findsNothing);
  });

  testWidgets('no held line without notification access (or outside windows)', (tester) async {
    await pumpAbide(tester, at: mondayNight);
    expect(find.textContaining('Notifications held'), findsNothing);
  });

  testWidgets('a peek shows everything held, spends one, and opens through the Pause', (tester) async {
    final p = android();
    final h = await pumpAbide(tester, at: mondayNight, platform: p);
    await tester.tap(find.text('Notifications held until 7:00 AM · 3 peeks left'));
    await tester.pumpAndSettle();
    expect(find.text('Use 1 of 3 peeks?'), findsOneWidget);
    await tester.tap(find.text('Peek'));
    await tester.pumpAndSettle();

    expect(find.byType(PeekScreen), findsOneWidget);
    expect(find.text('INSTAGRAM'), findsOneWidget);
    expect(find.text('REDDIT'), findsOneWidget);
    expect(find.text('jordan.m'), findsOneWidget);

    // Instagram is paused at night: opening the notification goes through the Pause.
    await tester.tap(find.text('jordan.m'));
    await settle(tester);
    expect(find.byType(PauseScreen), findsOneWidget);
    h.time.advance(const Duration(seconds: 10));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Continue to Instagram'));
    await tester.pumpAndSettle();
    expect(p.opened, ['k1'], reason: 'opens the notification, not just the app');
    expect(p.launched, isEmpty);

    // Back home: one peek spent.
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Notifications held until 7:00 AM · 2 peeks left'), findsOneWidget);
  });

  testWidgets('declining the confirm spends nothing', (tester) async {
    await pumpAbide(tester, at: mondayNight, platform: android());
    await tester.tap(find.text('Notifications held until 7:00 AM · 3 peeks left'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Notifications held until 7:00 AM · 3 peeks left'), findsOneWidget);
  });

  testWidgets('out of peeks: the line says so and does nothing', (tester) async {
    var state = AbideState.initial().copyWith(onboarded: true);
    state = state.upsertWindow(state.windows.firstWhere((w) => w.id == 'night-watch').copyWith(peeks: 1));
    final h = await pumpAbide(tester, at: mondayNight, platform: android(), state: state);
    await h.controller.usePeek(h.controller.holdingWindow()!);
    await tester.pumpAndSettle();
    expect(find.text('Notifications held until 7:00 AM · no peeks left'), findsOneWidget);
    await tester.tap(find.text('Notifications held until 7:00 AM · no peeks left'));
    await tester.pumpAndSettle();
    expect(find.byType(PeekScreen), findsNothing);
  });

  testWidgets('a window with zero peeks just says held', (tester) async {
    var state = AbideState.initial().copyWith(onboarded: true);
    state = state.upsertWindow(state.windows.firstWhere((w) => w.id == 'night-watch').copyWith(peeks: 0));
    await pumpAbide(tester, at: mondayNight, platform: android(), state: state);
    expect(find.text('Notifications held until 7:00 AM'), findsOneWidget);
  });

  testWidgets('peeks are counted per night: tomorrow night has 3 again', (tester) async {
    final h = await pumpAbide(tester, at: mondayNight, platform: android());
    await h.controller.usePeek(h.controller.holdingWindow()!);
    expect(h.controller.peeksLeft(h.controller.holdingWindow()!), 2);
    h.time.value = DateTime(2026, 12, 8, 3); // same night, after midnight
    expect(h.controller.peeksLeft(h.controller.holdingWindow()!), 2);
    h.time.value = DateTime(2026, 12, 8, 22); // next night
    expect(h.controller.peeksLeft(h.controller.holdingWindow()!), 3);
  });

  testWidgets('with-a-friend window: peeking asks for the partner PIN', (tester) async {
    const hasher = PinHasher(iterations: 5);
    final partner = const Partner(person: Person(id: 'p', name: 'Sam', phone: '555'))
        .withPin(hasher.hash('2468', 's'), 's');
    var state = AbideState.initial().copyWith(onboarded: true, partner: partner);
    state = state.upsertWindow(
        state.windows.firstWhere((w) => w.id == 'night-watch').copyWith(tier: PauseTier.withFriend));
    await pumpAbide(tester, at: mondayNight, platform: android(), state: state);
    await tester.tap(find.text('Notifications held until 7:00 AM · 3 peeks left'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Peek'));
    await tester.pumpAndSettle();
    expect(find.text('Ask Sam for the PIN'), findsOneWidget);
  });

  testWidgets('window editor: turn holding off, and change peeks', (tester) async {
    final h = await pumpAbide(tester, at: DateTime(2026, 12, 7, 12), platform: android());
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quiet windows'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Night Watch'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Peeks'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byTooltip('Fewer peeks'));
    await tester.pump();
    await tester.tap(find.byTooltip('Fewer peeks'));
    await tester.pump();
    expect(find.text('1'), findsOneWidget);
    await tester.tap(find.text('Save').first);
    await tester.pumpAndSettle();
    final w = h.controller.state.windows.firstWhere((w) => w.id == 'night-watch');
    expect(w.peeks, 1);
    expect(w.holdNotifications, isTrue);
  });

  Future<void> openPeek(WidgetTester tester) async {
    await tester.tap(find.text('Notifications held until 7:00 AM · 3 peeks left'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Peek'));
    await tester.pumpAndSettle();
  }

  testWidgets('swiping a held notification clears it for good', (tester) async {
    final p = android();
    await pumpAbide(tester, at: mondayNight, platform: p);
    await openPeek(tester);
    await tester.drag(find.text('jordan.m'), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(find.text('jordan.m'), findsNothing);
    expect(p.cleared, ['k1']);
    expect(find.text('REDDIT'), findsOneWidget, reason: 'the rest stay held');
  });

  testWidgets('Clear all asks first, then clears everything held', (tester) async {
    final p = android();
    await pumpAbide(tester, at: mondayNight, platform: p);
    await openPeek(tester);
    final count = p.held.length;
    await tester.scrollUntilVisible(find.text('Clear all'), 200);
    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();
    expect(find.text('Clear all $count?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(p.cleared, isEmpty);

    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Clear all').last);
    await tester.pumpAndSettle();
    expect(p.cleared, hasLength(count));
    expect(find.text('Nothing is being held right now.'), findsOneWidget);
    expect(find.text('Clear all'), findsNothing);
  });
}
