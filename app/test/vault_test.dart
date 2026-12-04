import 'package:abide/platform/abide_platform.dart';
import 'package:abide/platform/demo_platform.dart';
import 'package:abide_core/abide_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

final thursday = DateTime(2026, 12, 3, 9, 15);
const mom = Person(id: '1', name: 'Mom', phone: '555');

Future<void> tapText(WidgetTester tester, String text) async {
  final f = find.text(text);
  await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> openSettings(WidgetTester tester) async {
  await tester.drag(find.byType(ListView), const Offset(0, -600));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Settings'));
  await tester.pumpAndSettle();
}

AbideState connected() => AbideState.initial().copyWith(
      onboarded: true,
      people: const [mom],
      vault: const VaultConfig(uri: 'demo://vault', name: 'Notes'),
    );

void main() {
  testWidgets('connect, then move existing prayers and notes into the vault', (tester) async {
    final p = DemoPlatform();
    final h = await pumpAbide(tester,
        platform: p,
        at: thursday,
        state: AbideState.initial().copyWith(onboarded: true, people: const [
          mom
        ], journal: [
          JournalEntry(id: 'a', kind: EntryKind.prayer, text: "Mom's surgery", createdAt: DateTime(2026, 11, 30), personId: '1'),
          JournalEntry(id: 'b', kind: EntryKind.prayer, text: 'New job', createdAt: DateTime(2026, 11, 1), answeredAt: DateTime(2026, 11, 20)),
          JournalEntry(id: 'c', kind: EntryKind.note, text: 'Quiet morning with Mom', createdAt: DateTime(2026, 12, 2, 7, 5)),
        ]));
    await openSettings(tester);
    await tapText(tester, 'Connect Obsidian vault');
    expect(find.text('Move your journal into "Notes"?'), findsOneWidget);
    await tester.tap(find.text('Move'));
    await tester.pumpAndSettle();

    expect(h.controller.state.journal, isEmpty);
    expect(h.controller.state.vault!.name, 'Notes');
    expect(p.vaultFiles["Abide/Prayers/Mom's surgery.md"],
        '---\ntype: prayer\ncreated: 2026-11-30\nanswered:\nperson: "[[Mom]]"\ntags: [prayer]\n---\nMom\'s surgery\n');
    expect(p.vaultFiles['Abide/Prayers/New job.md'], contains('answered: 2026-11-20'));
    expect(p.vaultFiles['2026-12-02.md'], '## Abide\n\n- 07:05 — Quiet morning with [[Mom]]\n');
    expect(p.vaultFiles['Abide/Prayer list.base'], contains('file.inFolder("Abide/Prayers")'));
  });

  testWidgets('journal reads the vault; add, mark answered, edits from Obsidian show up', (tester) async {
    final p = DemoPlatform()
      ..vaultFiles['Abide/Prayers/Peace for Dad.md'] =
          '---\ntype: prayer\ncreated: 2026-12-01\nanswered:\ntags: [prayer]\n---\nPeace for **Dad**\n'
      ..vaultFiles['2026-12-03.md'] = '# Thursday\n\nWork stuff.\n\n## Abide\n\n- 08:00 — Read Psalm 23\n';
    await pumpAbide(tester, platform: p, at: thursday, state: connected());
    await tapText(tester, 'Prayer list & journal');
    expect(find.text('In your "Notes" vault, Abide/Prayers'), findsOneWidget);
    expect(find.textContaining('Peace for', findRichText: true), findsOneWidget);

    // Add a prayer for Mom.
    await tester.tap(find.text('Add prayer'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Rest for Mom');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mom'));
    await tester.pumpAndSettle();
    expect(p.vaultFiles['Abide/Prayers/Rest for Mom.md'], contains('person: "[[Mom]]"'));

    // Mark the existing one answered: only that property changes.
    await tester.tap(find.textContaining('Peace for', findRichText: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark answered'));
    await tester.pumpAndSettle();
    expect(p.vaultFiles['Abide/Prayers/Peace for Dad.md'],
        '---\ntype: prayer\ncreated: 2026-12-01\nanswered: 2026-12-03\ntags: [prayer]\n---\nPeace for **Dad**\n');
    expect(find.text('ANSWERED'), findsOneWidget);

    // Notes come from the daily note; adding one leaves the rest alone.
    await tester.tap(find.text('Notes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Read Psalm 23', findRichText: true), findsOneWidget);
    await tester.tap(find.text('Add note'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Called Mom');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(p.vaultFiles['2026-12-03.md'],
        '# Thursday\n\nWork stuff.\n\n## Abide\n\n- 08:00 — Read Psalm 23\n- 09:15 — Called [[Mom]]\n');

    // Someone edits the note in Obsidian; pulling to refresh shows it.
    p.vaultFiles['2026-12-03.md'] = p.vaultFiles['2026-12-03.md']!.replaceFirst('Read Psalm 23', 'Read Psalm 23 slowly');
    await tester.fling(find.byType(ListView).last, const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.textContaining('slowly', findRichText: true), findsOneWidget);
  });

  testWidgets('Open in Obsidian goes to the right note; no Edit/Delete for vault notes', (tester) async {
    final p = DemoPlatform()
      ..vaultFiles['Abide/Prayers/Peace.md'] = '---\ntype: prayer\ncreated: 2026-12-01\nanswered:\n---\nPeace\n';
    await pumpAbide(tester, platform: p, at: thursday, state: connected());
    await tapText(tester, 'Prayer list & journal');
    await tester.tap(find.textContaining('Peace', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Delete'), findsNothing);
    await tester.tap(find.text('Open in Obsidian'));
    await tester.pumpAndSettle();
    expect(p.obsidianOpened, ['Notes/Abide/Prayers/Peace.md']);

    await tester.tap(find.text('Notes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Today in Obsidian'));
    await tester.pumpAndSettle();
    expect(p.obsidianOpened.last, 'Notes/2026-12-03.md');
  });

  testWidgets('without Obsidian installed, it says so', (tester) async {
    final p = DemoPlatform()
      ..obsidianInstalled = false
      ..vaultFiles['Abide/Prayers/Peace.md'] = '---\ntype: prayer\ncreated: 2026-12-01\nanswered:\n---\nPeace\n';
    await pumpAbide(tester, platform: p, at: thursday, state: connected());
    await tapText(tester, 'Prayer list & journal');
    await tester.tap(find.textContaining('Peace', findRichText: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open in Obsidian'));
    await tester.pump();
    expect(find.text('Obsidian isn\'t installed on this phone.'), findsOneWidget);
  });

  testWidgets('a folder without .obsidian asks first; disconnect keeps the files', (tester) async {
    final p = DemoPlatform()
      ..nextVault = const VaultInfoStub(uri: 'demo://x', name: 'Downloads', isVault: false).info;
    final h = await pumpAbide(tester, platform: p, at: thursday);
    await openSettings(tester);
    await tapText(tester, 'Connect Obsidian vault');
    expect(find.text('Not an Obsidian vault?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(h.controller.state.vault, isNull);

    p.nextVault = const VaultInfoStub(uri: 'demo://vault', name: 'Notes', isVault: true).info;
    await tapText(tester, 'Connect Obsidian vault');
    expect(h.controller.state.vault!.name, 'Notes');
    await tapText(tester, 'Obsidian vault: Notes');
    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disconnect').last);
    await tester.pumpAndSettle();
    expect(h.controller.state.vault, isNull);
    expect(p.vaultFiles['Abide/Prayer list.base'], isNotNull, reason: 'files stay');
  });
}

class VaultInfoStub {
  const VaultInfoStub({required this.uri, required this.name, required this.isVault});
  final String uri;
  final String name;
  final bool isVault;
  VaultInfo get info => VaultInfo(uri: uri, name: name, isVault: isVault);
}
