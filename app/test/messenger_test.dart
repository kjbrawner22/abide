import 'package:abide/reach_out.dart';
import 'package:abide/screens/pause_screen.dart';
import 'package:abide/platform/abide_platform.dart';
import 'package:abide_core/abide_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

const mom = Person(id: '1', name: 'Mom', phone: '(555) 010-1234');

void main() {
  group('links', () {
    test('Messages keeps the draft, encoded for iOS', () {
      expect(ReachOut.messageUri(mom, 'Hi Mom, how are you?').toString(),
          'sms:5550101234?body=Hi%20Mom%2C%20how%20are%20you%3F');
    });

    test('Signal opens the chat by international number, no draft', () {
      final p = mom.copyWith(messenger: Messenger.signal);
      expect(ReachOut.messageUri(p, 'hello', region: 'US').toString(), 'https://signal.me/#p/+15550101234');
    });

    test('WhatsApp opens the chat with the draft', () {
      final p = mom.copyWith(messenger: Messenger.whatsapp);
      expect(ReachOut.messageUri(p, 'Praying for you', region: 'US').toString(),
          'https://wa.me/15550101234?text=Praying%20for%20you');
    });

    test('no country code and no known region: no link (falls back to Messages)', () {
      final p = mom.copyWith(messenger: Messenger.signal);
      expect(ReachOut.messageUri(p, 'hi', region: null), isNull);
    });

    test('labels', () {
      expect(ReachOut.textLabel(mom), 'Text Mom');
      expect(ReachOut.textLabel(mom.copyWith(messenger: Messenger.signal)), 'Signal Mom');
      expect(ReachOut.textLabel(mom.copyWith(messenger: Messenger.whatsapp)), 'WhatsApp Mom');
    });
  });

  testWidgets('the Pause offers "Signal Mom" for a Signal person', (tester) async {
    final h = await pumpAbide(tester,
        state: AbideState.initial()
            .copyWith(onboarded: true, people: [mom.copyWith(messenger: Messenger.signal)]));
    h.platform.simulatePause(const PauseRequest(
        appId: 'com.instagram.android', label: 'Instagram', category: AppCategory.social));
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(PauseScreen), findsOneWidget);
    expect(find.text('Signal Mom'), findsOneWidget);
    expect(find.text('Text Mom'), findsNothing);
  });

  testWidgets('choosing Signal requires a full number, then saves', (tester) async {
    final h = await pumpAbide(tester,
        state: AbideState.initial().copyWith(
            onboarded: true, people: const [Person(id: '1', name: 'Mom', phone: '010-1234')]));
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.tap(find.text('People'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mom'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Signal'));
    await tester.pump();
    expect(find.textContaining('copies it for you to paste'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('Signal needs the full number with country code, like +1 555 010 1234.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Phone number'), '+1 555 010 1234');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final saved = h.controller.state.people.single;
    expect(saved.messenger, Messenger.signal);
    expect(saved.phone, '+1 555 010 1234');
    expect(find.text('+1 555 010 1234 · Signal'), findsOneWidget);
  });

  testWidgets('Signal (messaging) opens straight through during Night Watch', (tester) async {
    final h = await pumpAbide(tester, at: DateTime(2026, 12, 7, 22));
    h.platform.simulatePause(const PauseRequest(
        appId: 'org.thoughtcrime.securesms', label: 'Signal', category: AppCategory.messaging));
    await tester.pumpAndSettle();
    expect(find.byType(PauseScreen), findsNothing);
    expect(h.platform.launched, ['org.thoughtcrime.securesms']);
  });

  testWidgets('window editor: messaging people-only switch saves', (tester) async {
    final h = await pumpAbide(tester, at: DateTime(2026, 12, 7, 12));
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quiet windows'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Night Watch'));
    await tester.pumpAndSettle();
    final sw = find.text('Messaging apps: only People notify');
    await tester.scrollUntilVisible(sw, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(sw);
    await tester.pump();
    expect(find.text('Every message from chat apps reaches you.'), findsOneWidget);
    await tester.tap(find.text('Save').first);
    await tester.pumpAndSettle();
    expect(h.controller.state.windows.firstWhere((w) => w.id == 'night-watch').peopleOnlyMessaging, isFalse);
  });
}
