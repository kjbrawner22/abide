import 'package:abide/platform/abide_platform.dart';
import 'package:abide/screens/pause_screen.dart';
import 'package:abide/screens/work_screen.dart';
import 'package:abide_core/abide_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

// Monday 2026-12-07, 10:00 — no other window is active.
final monday10 = DateTime(2026, 12, 7, 10);

const youtube =
    PauseRequest(appId: 'com.google.android.youtube', label: 'YouTube', category: AppCategory.video);

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The Begin button sits below the fold on a phone-sized screen.
Future<void> tapBegin(WidgetTester tester) async {
  // Scroll the page's list (the text field has a Scrollable of its own).
  await tester.drag(find.byType(ListView).last, const Offset(0, -600));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FilledButton, 'Begin'));
}

Future<void> beginWork(WidgetTester tester, {String intention = 'Finish the lesson plan'}) async {
  await tester.tap(find.text('Begin work'));
  await tester.pumpAndSettle();
  expect(find.byType(BeginWorkScreen), findsOneWidget);
  await tester.enterText(find.byType(TextField), intention);
  await tester.tap(find.text('1 hour'));
  await tester.pump();
  await tapBegin(tester);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('begin work: status, then a work Pause with the intention and no calls', (tester) async {
    final h = await pumpAbide(tester,
        at: monday10,
        state: AbideState.initial().copyWith(
            onboarded: true, people: const [Person(id: '1', name: 'Mom', phone: '555')]));
    expect(find.text('No quiet window right now'), findsOneWidget);

    await beginWork(tester);
    expect(find.text('Work · until 11:00 AM'), findsOneWidget);
    expect(find.text('End work'), findsOneWidget);
    expect(find.text('Finish the lesson plan · until 11:00 AM'), findsOneWidget);
    expect(h.controller.state.policy.sessions.single.intention, 'Finish the lesson plan');

    h.platform.simulatePause(youtube);
    await settle(tester);
    expect(find.byType(PauseScreen), findsOneWidget);
    expect(find.text('You set out to:'), findsOneWidget);
    expect(find.text('Finish the lesson plan'), findsOneWidget);
    expect(PauseFlow.workQuestions.any((q) => find.text(q).evaluate().isNotEmpty), isTrue);
    expect(find.text('Back to work'), findsOneWidget);
    expect(find.text('Text Mom'), findsNothing);
    expect(find.text('Call Mom'), findsNothing);

    await tester.tap(find.text('Back to work'));
    await tester.pumpAndSettle();
    expect(h.controller.state.pauseLog.single.outcome, PauseOutcome.closed);
  });

  testWidgets('browsers stay open during work by default', (tester) async {
    final h = await pumpAbide(tester, at: monday10);
    await beginWork(tester);
    h.platform.simulatePause(
        const PauseRequest(appId: 'com.android.chrome', label: 'Chrome', category: AppCategory.browser));
    await tester.pumpAndSettle();
    expect(find.byType(PauseScreen), findsNothing);
    expect(h.platform.launched, ['com.android.chrome']);
  });

  testWidgets('end work early: a gentle close, then Begin work again', (tester) async {
    final h = await pumpAbide(tester, at: monday10);
    await beginWork(tester);
    await tester.tap(find.text('End work'));
    await tester.pumpAndSettle();
    expect(find.byType(WorkDoneScreen), findsOneWidget);
    expect(find.text('Leave the rest with Him. Rest now.'), findsOneWidget);
    await tester.tap(find.text('Amen'));
    await tester.pumpAndSettle();
    expect(find.text('Begin work'), findsOneWidget);
    expect(h.controller.state.policy.sessions, isEmpty);
  });

  testWidgets('a session ends on its own at its time', (tester) async {
    final h = await pumpAbide(tester, at: monday10);
    await beginWork(tester);
    h.time.advance(const Duration(hours: 1));
    h.platform.simulatePause(youtube);
    await tester.pumpAndSettle();
    expect(find.byType(PauseScreen), findsNothing);
    expect(h.platform.launched, ['com.google.android.youtube']);
  });

  testWidgets('ending a with-a-friend work session needs the partner PIN', (tester) async {
    const hasher = PinHasher(iterations: 5);
    final partner = const Partner(person: Person(id: 'p', name: 'Sam', phone: '555'))
        .withPin(hasher.hash('2468', 's'), 's');
    var state = AbideState.initial().copyWith(onboarded: true, partner: partner);
    state = state.upsertWindow(
        state.windows.firstWhere((w) => w.id == 'work').copyWith(tier: PauseTier.withFriend));
    await pumpAbide(tester, at: monday10, state: state);
    await beginWork(tester);
    await tester.tap(find.text('End work'));
    await tester.pumpAndSettle();
    expect(find.text('Ask Sam for the PIN'), findsOneWidget);
  });

  testWidgets('work allowlist: an allowed social app opens; only-allow pauses the rest', (tester) async {
    var state = AbideState.initial().copyWith(onboarded: true);
    state = state.upsertWindow(state.windows
        .firstWhere((w) => w.id == 'work')
        .copyWith(allowedAppIds: {'com.reddit.frontpage'}));
    final h = await pumpAbide(tester, at: monday10, state: state);
    await beginWork(tester);
    final c = h.controller;
    expect(c.decide(const AppRef(id: 'com.reddit.frontpage', category: AppCategory.social)).allowed, isTrue);
    expect(c.decide(const AppRef(id: 'com.instagram.android', category: AppCategory.social)).allowed, isFalse);
    expect(c.decide(const AppRef(id: 'com.android.chrome', category: AppCategory.browser)).allowed, isTrue);

    await c.update((s) => s.upsertWindow(
        s.windows.firstWhere((w) => w.id == 'work').copyWith(allowOnly: true)));
    expect(c.decide(const AppRef(id: 'com.android.chrome', category: AppCategory.browser)).allowed, isFalse);
    expect(c.decide(const AppRef(id: 'com.reddit.frontpage', category: AppCategory.social)).allowed, isTrue);
    expect(c.decide(const AppRef(id: 'com.android.dialer', category: AppCategory.essential, isEmergency: true)).allowed,
        isTrue);
  });

  testWidgets('default is the window end time; the choice is remembered next time', (tester) async {
    final h = await pumpAbide(tester, at: monday10);
    await tester.tap(find.text('Begin work'));
    await tester.pumpAndSettle();
    final untilChip = find.widgetWithText(ChoiceChip, 'Until 5:00 PM');
    expect(tester.widget<ChoiceChip>(untilChip).selected, isTrue);

    await tester.tap(find.text('2 hours'));
    await tester.pump();
    expect(find.text('Ends at 12:00 PM. Abide will remember this choice.'), findsOneWidget);
    await tapBegin(tester);
    await tester.pumpAndSettle();
    expect(h.controller.state.lastWorkLength, const WorkLength.lasting(120));
    expect(h.store.saved!.lastWorkLength, const WorkLength.lasting(120), reason: 'persisted');

    await tester.tap(find.text('End work'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Amen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Begin work'));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '2 hours')).selected, isTrue);
  });

  testWidgets('a remembered custom time is offered and used', (tester) async {
    final h = await pumpAbide(tester,
        at: monday10,
        state: AbideState.initial()
            .copyWith(onboarded: true, lastWorkLength: const WorkLength.until(15 * 60 + 30)));
    await tester.tap(find.text('Begin work'));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Until 3:30 PM')).selected, isTrue);
    await tapBegin(tester);
    await tester.pumpAndSettle();
    expect(h.controller.state.policy.sessions.single.endsAt, DateTime(2026, 12, 7, 15, 30));
    expect(find.text('Work · until 3:30 PM'), findsOneWidget);
  });

  testWidgets('Other time… opens a time picker and selects the picked time', (tester) async {
    final h = await pumpAbide(tester, at: monday10);
    await tester.tap(find.text('Begin work'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('25 minutes'));
    await tester.pump();
    await tester.tap(find.text('Other time…'));
    await tester.pumpAndSettle();
    expect(find.text('Work until'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    // Accepting the picker's starting time (the window end) selects "Until".
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Until 5:00 PM')).selected, isTrue);
    await tapBegin(tester);
    await tester.pumpAndSettle();
    expect(h.controller.state.lastWorkLength, const WorkLength.until(17 * 60));
  });

  testWidgets('a time earlier than now ends tomorrow, and says so', (tester) async {
    await pumpAbide(tester,
        at: DateTime(2026, 12, 7, 22),
        state: AbideState.initial().copyWith(onboarded: true, lastWorkLength: const WorkLength.until(120)));
    await tester.scrollUntilVisible(find.text('Begin work'), 200);
    await tester.tap(find.text('Begin work'));
    await tester.pumpAndSettle();
    expect(find.text('Until 2:00 AM tomorrow'), findsOneWidget);
  });
}
