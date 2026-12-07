import 'package:abide/backup.dart';
import 'package:abide/controller.dart';
import 'package:abide/platform/abide_platform.dart';
import 'package:abide/screens/pause_screen.dart';
import 'package:abide_core/abide_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

const instagram =
    PauseRequest(appId: 'com.instagram.android', label: 'Instagram', category: AppCategory.social);

Future<void> showPause(WidgetTester tester, Harness h, [PauseRequest r = instagram]) async {
  h.platform.simulatePause(r);
  await tester.pump();
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('fresh install walks through onboarding to a quiet home screen', (tester) async {
    await pumpAbide(tester, state: AbideState.initial());
    expect(find.text('Abide'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Begin'));
    await tester.pumpAndSettle();
    expect(find.text('ESSENTIALS'), findsOneWidget);
    expect(find.text('Sabbath · until 12:00 AM'), findsOneWidget);
  });

  testWidgets('home shows Night Watch status and the evening passage at 10 PM Monday', (tester) async {
    await pumpAbide(tester, at: DateTime(2026, 12, 7, 22));
    expect(find.text('Night Watch · until 7:00 AM'), findsOneWidget);
    expect(find.text('Phone'), findsOneWidget);
    expect(find.text('Evening prayer'), findsOneWidget);
    // No badges, counts or streaks anywhere on the home screen.
    expect(find.textContaining('streak'), findsNothing);
  });

  testWidgets('allowed apps launch straight through without a Pause', (tester) async {
    final h = await pumpAbide(tester, at: DateTime(2026, 12, 7, 12)); // Monday noon
    h.platform.simulatePause(instagram);
    await tester.pumpAndSettle();
    expect(find.byType(PauseScreen), findsNothing);
    expect(h.platform.launched, ['com.instagram.android']);
  });

  group('the Pause', () {
    testWidgets('Close is available at once and records stepping away', (tester) async {
      final h = await pumpAbide(tester);
      await showPause(tester, h);
      expect(find.byType(PauseScreen), findsOneWidget);
      expect(find.text('Sabbath · until 12:00 AM'), findsOneWidget);
      expect(find.text('Continue anyway (in 10s)'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(PauseScreen), findsNothing);
      expect(h.controller.state.pauseLog.single.outcome, PauseOutcome.closed);
      expect(h.platform.goHomeCount, 1);
      expect(h.platform.launched, isEmpty);
    });

    testWidgets('after the pause, Continue grants a pass and opens the app', (tester) async {
      final h = await pumpAbide(tester);
      await showPause(tester, h);
      h.time.advance(const Duration(seconds: 10));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Continue to Instagram'));
      await tester.pumpAndSettle();
      expect(h.platform.launched, ['com.instagram.android']);
      final pass = h.controller.state.passes.single;
      expect(pass.expiresAt, h.time.value.add(const Duration(minutes: 15)));
      expect(h.controller.state.pauseLog.single.outcome, PauseOutcome.continued);

      // With a pass, the next open goes straight through.
      h.platform.simulatePause(instagram);
      await tester.pumpAndSettle();
      expect(find.byType(PauseScreen), findsNothing);
      expect(h.platform.launched, hasLength(2));
    });

    testWidgets('suggests one person; Call is hidden during Night Watch', (tester) async {
      final people = [
        const Person(id: '1', name: 'Mom', phone: '555-0101'),
        const Person(id: '2', name: 'Sam Rivera', phone: '555-0102'),
      ];
      final h = await pumpAbide(tester,
          state: AbideState.initial().copyWith(onboarded: true, people: people),
          at: DateTime(2026, 12, 7, 23)); // Monday night
      await showPause(tester, h);
      expect(find.text('Night Watch · until 7:00 AM'), findsOneWidget);
      expect(find.text('Text Mom'), findsOneWidget);
      expect(find.text('Call Mom'), findsNothing);
      await tester.tap(find.text('Someone else'));
      await tester.pump();
      expect(find.text('Text Sam'), findsOneWidget);
    });

    testWidgets('Call shows during Sabbath daytime', (tester) async {
      final h = await pumpAbide(tester,
          state: AbideState.initial().copyWith(
              onboarded: true, people: const [Person(id: '1', name: 'Mom', phone: '555')]));
      await showPause(tester, h);
      expect(find.text('Call Mom'), findsOneWidget);
      expect(find.text('Text Mom'), findsOneWidget);
    });

    testWidgets('with-a-friend window asks for the partner PIN', (tester) async {
      const hasher = PinHasher(iterations: 5);
      const salt = 'salt';
      final partner = const Partner(person: Person(id: 'p', name: 'Sam', phone: '555'))
          .withPin(hasher.hash('2468', salt), salt);
      var state = AbideState.initial().copyWith(onboarded: true, partner: partner);
      final sabbath = state.windows.firstWhere((w) => w.id == 'sabbath');
      state = state.upsertWindow(sabbath.copyWith(tier: PauseTier.withFriend));

      final h = await pumpAbide(tester, state: state);
      await showPause(tester, h);
      expect(find.text('Ask Sam to pray for you'), findsOneWidget);
      h.time.advance(const Duration(seconds: 10));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Continue to Instagram'));
      await tester.pump();
      expect(find.text('Ask Sam for the PIN'), findsOneWidget);

      Future<void> enter(String pin) async {
        for (final d in pin.split('')) {
          await tester.tap(find.text(d));
          await tester.pump();
        }
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
      }

      await enter('1111');
      expect(find.text('2 tries left'), findsOneWidget);
      await enter('2468');
      expect(h.platform.launched, ['com.instagram.android']);
      expect(h.controller.state.passes, hasLength(1));
    });
  });

  testWidgets('with-a-friend window without a partner PIN falls back to a firm pause', (tester) async {
    var state = AbideState.initial().copyWith(onboarded: true);
    state = state.upsertWindow(
        state.windows.firstWhere((w) => w.id == 'sabbath').copyWith(tier: PauseTier.withFriend));
    final h = await pumpAbide(tester, state: state);
    await showPause(tester, h);
    expect(find.text('Continue anyway (in 5 min)'), findsOneWidget);
  });

  testWidgets('Home button returns to the home screen and closes a Pause', (tester) async {
    final h = await pumpAbide(tester);
    await showPause(tester, h);
    expect(find.byType(PauseScreen), findsOneWidget);
    h.platform.simulateHome();
    await tester.pumpAndSettle();
    expect(find.byType(PauseScreen), findsNothing);
    expect(find.text('ESSENTIALS'), findsOneWidget);
    expect(h.controller.state.pauseLog.single.outcome, PauseOutcome.closed);
  });

  testWidgets('journal: add a prayer and mark it answered', (tester) async {
    final h = await pumpAbide(tester);
    await tester.scrollUntilVisible(find.text('Prayer list & journal'), 200);
    await tester.tap(find.text('Prayer list & journal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add prayer'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), "Mom's surgery");
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text("Mom's surgery"), findsOneWidget);

    await tester.tap(find.text("Mom's surgery"));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark answered'));
    await tester.pumpAndSettle();
    expect(find.text('ANSWERED'), findsOneWidget);
    expect(h.store.saved!.journal.single.isAnswered, isTrue);
  });

  testWidgets('reader shows a chapter and ends with a full stop', (tester) async {
    await pumpAbide(tester);
    await tester.scrollUntilVisible(find.text('Scripture'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Scripture'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ruth'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('End of Ruth 1.'), 300);
    expect(find.text('End of Ruth 1.'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
  });

  testWidgets('editing a with-a-friend window needs the partner PIN', (tester) async {
    const hasher = PinHasher(iterations: 5);
    final partner = const Partner(person: Person(id: 'p', name: 'Sam', phone: '555'))
        .withPin(hasher.hash('2468', 's'), 's');
    var state = AbideState.initial().copyWith(onboarded: true, partner: partner);
    state = state.upsertWindow(
        state.windows.firstWhere((w) => w.id == 'sabbath').copyWith(tier: PauseTier.withFriend));
    await pumpAbide(tester, state: state, at: DateTime(2026, 12, 7, 12));
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quiet windows'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sabbath'));
    await tester.pumpAndSettle();
    expect(find.text('Ask Sam for the PIN'), findsOneWidget);
  });

  testWidgets('widget timeline switches to a night passage when Night Watch starts', (tester) async {
    final h = await pumpAbide(tester, at: DateTime(2026, 12, 8, 20, 10)); // Tuesday evening
    final t = h.controller.widgetTimeline();
    expect(t.first.at, DateTime(2026, 12, 8, 20, 10));
    final atNine = t.firstWhere((e) => e.at == DateTime(2026, 12, 8, 21));
    expect(Passages.night.map((r) => r.label), contains(atNine.reference));
    // One entry per change, not one per quarter hour.
    expect(t.length, lessThan(12));
    expect(h.platform.lastSync!['timeline'], isNotEmpty);
  });

  group('storage and backup', () {
    test('corrupt saved state falls back to a fresh start', () async {
      SharedPreferences.setMockInitialValues({'abide.state.v1': '{not json'});
      expect(await PrefsStateStore().load(), isNull);
    });

    test('encrypted backup round trip, wrong password rejected', () async {
      final s = AbideState.initial().copyWith(userName: 'Jordan', onboarded: true);
      const backup = Backup(iterations: 1000);
      final bytes = await backup.encrypt(s, 'correct horse');
      expect(String.fromCharCodes(bytes), isNot(contains('Jordan')));
      expect((await backup.decrypt(bytes, 'correct horse')).userName, 'Jordan');
      expect(() => backup.decrypt(bytes, 'wrong'), throwsA(isA<BackupException>()));
      expect(() => backup.decrypt([1, 2, 3], 'x'), throwsA(isA<BackupException>()));
    });
  });
}
