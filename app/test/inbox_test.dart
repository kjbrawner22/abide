import 'package:abide/platform/abide_platform.dart';
import 'package:abide/platform/demo_platform.dart';
import 'package:abide/screens/inbox_screen.dart';
import 'package:abide/screens/pause_screen.dart';
import 'package:abide_core/abide_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

/// Monday morning, after Night Watch: no window in force.
final monday = DateTime(2026, 12, 7, 7, 45);

Future<void> tapText(WidgetTester tester, String text) async {
  final f = find.text(text);
  await tester.scrollUntilVisible(f.first, 200, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
  await tester.tap(f.first);
  await tester.pumpAndSettle();
}

Future<void> jotLine(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

AbideState withInbox(String md, {VaultConfig? vault}) => AbideState.initial().copyWith(
      onboarded: true,
      inbox: vault == null ? md : '',
      vault: vault,
      reviewSchedule: ReviewSchedule.suggested,
    );

const threeJots = '''## Inbox
- [ ] Furnace filters ➕ 2026-12-06
- [ ] Email the elders ➕ 2026-12-06
- [ ] Old idea ➕ 2026-12-06
''';

void main() {
  testWidgets('jot from home: Enter saves and keeps the sheet open; first time asks when to review',
      (tester) async {
    final h = await pumpAbide(tester, at: monday);
    await tapText(tester, 'Jot something down');
    await jotLine(tester, 'Furnace filters');
    expect(find.text('Anything else?'), findsOneWidget, reason: 'still open, ready for the next');
    expect(tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isTrue,
        reason: 'the keyboard stays up for the next thought');
    await jotLine(tester, 'Email the elders');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(find.text('When should you go through your inbox?'), findsOneWidget);
    await tester.tap(find.text('Every day, 7:30 AM'));
    await tester.pumpAndSettle();
    expect(h.controller.state.reviewSchedule, ReviewSchedule.suggested);
    expect(h.controller.state.inbox,
        '## Inbox\n- [ ] Furnace filters ➕ 2026-12-07\n- [ ] Email the elders ➕ 2026-12-07\n');
    expect(find.text('Inbox review'), findsNothing, reason: 'not right after jotting; tomorrow at 7:30');
    h.time.value = DateTime(2026, 12, 8, 7, 31);
    expect(h.controller.reviewDue, isTrue);
  });

  testWidgets('two quick jots both land, in order', (tester) async {
    final h = await pumpAbide(tester, at: monday, state: withInbox(''));
    await Future.wait([h.controller.jot('A'), h.controller.jot('B'), h.controller.jot('C')]);
    expect(h.controller.state.inbox, '## Inbox\n- [ ] A ➕ 2026-12-07\n- [ ] B ➕ 2026-12-07\n- [ ] C ➕ 2026-12-07\n');
  });

  testWidgets('the review card: after the scheduled time, sort each jot, and it goes away', (tester) async {
    final h = await pumpAbide(tester, at: monday, state: withInbox(threeJots));
    expect(find.text('Inbox review'), findsOneWidget);
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(find.byType(InboxScreen), findsOneWidget);
    expect(h.controller.state.lastReviewAt, monday);

    // Filters: to do, tomorrow.
    await tester.tap(find.text('To do').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tomorrow'));
    await tester.pumpAndSettle();
    // Elders: done. Old idea: drop.
    await tester.tap(find.text('Done').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Drop').first);
    await tester.pumpAndSettle();

    expect(find.text('Nothing waiting.'), findsOneWidget);
    expect(find.text('Tomorrow'), findsOneWidget, reason: 'the todo\'s day');
    expect(h.controller.state.inbox, '''## Inbox
- [x] Email the elders ➕ 2026-12-06 ✅ 2026-12-07

## Todo
- [ ] Furnace filters ➕ 2026-12-06 📅 2026-12-08
''');

    // Tick it off from the list.
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(h.controller.jots.where((j) => !j.done), isEmpty);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Inbox review'), findsNothing);
  });

  testWidgets('"Not now" hides the card until the next scheduled time; none during a window', (tester) async {
    final h = await pumpAbide(tester, at: monday, state: withInbox(threeJots));
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.text('Inbox review'), findsNothing);

    expect(h.controller.reviewDue, isFalse);
    h.time.value = DateTime(2026, 12, 8, 6, 0); // Night Watch, after the next 7:30? not yet
    expect(h.controller.reviewDue, isFalse);
    h.time.value = DateTime(2026, 12, 13, 9); // Sunday: Sabbath holds it
    expect(h.controller.reviewDue, isFalse);
    h.time.value = DateTime(2026, 12, 8, 7, 31);
    expect(h.controller.reviewDue, isTrue);
  });

  testWidgets('a todo due today shows under the time', (tester) async {
    await pumpAbide(tester,
        at: monday,
        state: withInbox('## Todo\n- [ ] Call the plumber 📅 2026-12-07\n- [ ] Later 📅 2026-12-20\n')
            .copyWith(lastReviewAt: monday));
    expect(find.text('Today: Call the plumber'), findsOneWidget);
  });

  testWidgets('with a vault: Abide/Inbox.md, changes made in Obsidian win, and the review is noted', (tester) async {
    final p = DemoPlatform();
    p.vaultFiles['Abide/Inbox.md'] = '# My inbox\n\n$threeJots';
    final h = await pumpAbide(tester,
        at: monday,
        platform: p,
        state: withInbox('', vault: const VaultConfig(uri: 'demo://vault', name: 'Notes')));
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(find.text('Furnace filters'), findsOneWidget);

    // Meanwhile, edited in Obsidian.
    p.vaultFiles['Abide/Inbox.md'] = p.vaultFiles['Abide/Inbox.md']!.replaceFirst('Old idea', 'Old idea, rethought');
    await tester.tap(find.text('Drop').last);
    await tester.pumpAndSettle();
    expect(find.text('It changed in Obsidian, so the list was refreshed.'), findsOneWidget);
    expect(find.text('Old idea, rethought'), findsOneWidget);

    await tester.tap(find.text('Done').first);
    await tester.pumpAndSettle();
    expect(p.vaultFiles['Abide/Inbox.md'], '''# My inbox

## Inbox
- [x] Furnace filters ➕ 2026-12-06 ✅ 2026-12-07
- [ ] Email the elders ➕ 2026-12-06
- [ ] Old idea, rethought ➕ 2026-12-06
''');

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(p.vaultFiles['2026-12-07.md'], '## Abide\n\n- 07:45 — Inbox review: 1 done\n');

    // A jot goes straight to the file.
    await tapText(tester, 'Jot something down');
    await jotLine(tester, 'Buy salt');
    expect(p.vaultFiles['Abide/Inbox.md'], contains('- [ ] Buy salt ➕ 2026-12-07\n'));
    expect(h.controller.state.inbox, isEmpty);
  });

  testWidgets('connecting a vault moves Abide\'s own inbox into it', (tester) async {
    final p = DemoPlatform();
    final h = await pumpAbide(tester, at: monday, platform: p, state: withInbox(threeJots));
    await h.controller.update((s) => s.copyWith(vault: const VaultConfig(uri: 'demo://vault', name: 'Notes')));
    expect(await h.controller.moveJournalToVault(), 3);
    expect(p.vaultFiles['Abide/Inbox.md'], threeJots);
    expect(h.controller.state.inbox, isEmpty);
    expect(h.controller.jots, hasLength(3));
  });

  testWidgets('the Pause: jot it down, and that counts as stepping away', (tester) async {
    // Sunday afternoon: Sabbath pauses social apps.
    final h = await pumpAbide(tester, state: withInbox('').copyWith(lastReviewAt: monday));
    h.platform.simulatePause(const PauseRequest(
        appId: 'com.instagram.android', label: 'Instagram', category: AppCategory.social));
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(PauseScreen), findsOneWidget);
    await tester.tap(find.text('Jot it down'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byType(TextField), 'Look up that recipe');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Done'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(PauseScreen), findsNothing);
    expect(h.controller.state.pauseLog.last.outcome, PauseOutcome.jotted);
    expect(h.controller.state.inbox, contains('- [ ] Look up that recipe'));
  });

  testWidgets('schedule editor: weekly, at another time, and says when it will really show', (tester) async {
    final h = await pumpAbide(tester, at: monday, state: withInbox(''));
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute<void>(builder: (_) => const ReviewScheduleScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Next: Tomorrow, 7:30 AM.'), findsOneWidget);
    await tester.tap(find.text('Once a week'));
    await tester.pumpAndSettle();
    expect(h.controller.reviewSchedule.weekdays, {DateTime.saturday});
    await tester.tap(find.text('Sat'));
    await tester.pumpAndSettle();
    expect(h.controller.reviewSchedule.weekdays, {DateTime.saturday}, reason: 'at least one day');
    await tester.tap(find.text('Sun'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sat'));
    await tester.pumpAndSettle();
    expect(find.text('Next: Sunday, 7:30 AM. That\'s during a quiet window, so it will show Monday at 7:00 AM.'),
        findsOneWidget);
  });
}
