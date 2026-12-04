import 'package:abide/platform/abide_platform.dart';
import 'package:abide/platform/demo_platform.dart';
import 'package:abide/screens/privacy_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

Future<void> openPrivacy(WidgetTester tester) async {
  await tester.drag(find.byType(ListView), const Offset(0, -600));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Settings'));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(find.text('Your privacy'), 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(find.text('Your privacy'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Your privacy'));
  await tester.pumpAndSettle();
  expect(find.byType(PrivacyScreen), findsOneWidget);
}

void main() {
  testWidgets('release build on Android: both checks pass', (tester) async {
    final p = DemoPlatform(kind: PlatformKind.android)
      ..privacy = const PrivacyCheck(checked: true, internet: false, backupAllowed: false);
    await pumpAbide(tester, platform: p);
    await openPrivacy(tester);
    expect(find.text('Abide cannot use the internet'), findsOneWidget);
    expect(find.text('No automatic backups'), findsOneWidget);
  });

  testWidgets('a build with internet says so honestly', (tester) async {
    final p = DemoPlatform(kind: PlatformKind.android)
      ..privacy = const PrivacyCheck(
          checked: true,
          internet: true,
          networkPermissions: ['android.permission.INTERNET'],
          backupAllowed: true);
    await pumpAbide(tester, platform: p);
    await openPrivacy(tester);
    expect(find.text('This build can use the internet (android.permission.INTERNET)'), findsOneWidget);
    expect(find.text('Android may back up Abide\'s data automatically'), findsOneWidget);
  });

  testWidgets('everything stored is viewable as plain text', (tester) async {
    await pumpAbide(tester);
    await openPrivacy(tester);
    final button = find.widgetWithText(OutlinedButton, 'See everything Abide stores');
    await tester.scrollUntilVisible(button, 200,
        scrollable: find.descendant(of: find.byType(PrivacyScreen), matching: find.byType(Scrollable)).first);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    final text = tester.widget<SelectableText>(find.byType(SelectableText)).data!;
    expect(text, contains('"windows"'));
    expect(text, contains('"journal"'));
  });
}
