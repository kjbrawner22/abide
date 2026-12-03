import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  testWidgets('add someone by typing (no contact picker on web)', (tester) async {
    final h = await pumpAbide(tester);
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.tap(find.text('People'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add someone'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Mom');
    await tester.enterText(find.widgetWithText(TextField, 'Phone number'), '555-0101');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(h.controller.state.people.map((p) => p.name), ['Mom']);
    expect(find.text('Mom'), findsOneWidget);
  });
}
