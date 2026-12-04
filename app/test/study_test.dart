import 'package:abide/platform/demo_platform.dart';
import 'package:abide/screens/chapter_screen.dart';
import 'package:abide/screens/study_review_screen.dart';
import 'package:abide_core/abide_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

final friday = DateTime(2026, 12, 4, 7, 30);

Future<void> openChapter(WidgetTester tester, String book, int chapter) async {
  tester.state<NavigatorState>(find.byType(Navigator).first).push(
      MaterialPageRoute<void>(builder: (_) => ChapterScreen(bookCode: book, chapter: chapter)));
  await tester.pumpAndSettle();
}

Future<void> tapVerse(WidgetTester tester, String text) async {
  await tester.tapOnText(find.textRange.ofSubstring(text).first);
  await tester.pumpAndSettle();
}

Future<void> write(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump(const Duration(milliseconds: 500)); // the save debounce
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('tap verses to select and widen, write, and the note is kept as a draft', (tester) async {
    final h = await pumpAbide(tester, at: friday);
    await openChapter(tester, 'JOH', 3);

    await tapVerse(tester, 'JOH 3:16');
    expect(find.text('John 3:16'), findsOneWidget, reason: 'the panel names the selection');
    expect(find.text('JOH 3:16'), findsWidgets, reason: 'and quotes it');

    await write(tester, 'He **gave**.');
    await tapVerse(tester, 'JOH 3:18');
    expect(find.text('John 3:16–18'), findsOneWidget);
    await tapVerse(tester, 'JOH 3:18');
    expect(find.text('John 3:16–17'), findsOneWidget, reason: 'tapping an end narrows');

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Study · John 3 · 1 note'), findsOneWidget);

    final saved = h.store.saved!.studyDraft!;
    expect(saved.notes.single.anchor.label, 'John 3:16–17');
    expect(saved.notes.single.text, 'He **gave**.');

    // Tapping a noted verse reopens its note.
    await tapVerse(tester, 'JOH 3:17');
    expect(find.text('John 3:16–17'), findsOneWidget);
    expect(find.text('He **gave**.'), findsOneWidget);
  });

  testWidgets('an empty selection leaves nothing behind', (tester) async {
    final h = await pumpAbide(tester, at: friday);
    await openChapter(tester, 'JOH', 3);
    await tapVerse(tester, 'JOH 3:5');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(h.controller.studyDraft, isNull);
    expect(find.textContaining('Study ·'), findsNothing);
  });

  testWidgets('long-press a phrase and add a note on just those words', (tester) async {
    final h = await pumpAbide(tester, at: friday);
    await openChapter(tester, 'JOH', 3);
    // Long-press selects the word under the finger.
    final ctx = find.textRange.ofSubstring('JOH 3:20').evaluate().first;
    final box = ctx.renderObject
        .getBoxesForSelection(TextSelection(baseOffset: ctx.textRange.start, extentOffset: ctx.textRange.end))
        .first;
    await tester.longPressAt(ctx.renderObject.localToGlobal(box.toRect().center));
    await tester.pumpAndSettle();
    expect(find.text('Add note'), findsOneWidget);
    await tester.tap(find.text('Add note'));
    await tester.pumpAndSettle();
    await write(tester, 'This word.');
    final note = h.controller.studyDraft!.notes.single;
    expect(note.anchor.isPhrase, isTrue);
    expect(note.anchor.label, 'John 3:20');
    expect('JOH 3:20'.contains(note.anchor.quote!), isTrue, reason: note.anchor.quote);
  });

  testWidgets('across chapters, then finish: review in Bible order and save to the journal', (tester) async {
    final h = await pumpAbide(tester, at: friday);
    await openChapter(tester, 'JOH', 3);
    await tester.tap(find.text('Note on John 3'));
    await tester.pumpAndSettle();
    await write(tester, 'New birth.');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tapVerse(tester, 'JOH 3:3');
    await write(tester, 'Born again.');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Go on to John 4'), 400, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Go on to John 4'));
    await tester.pumpAndSettle();
    expect(find.text('Study · John 3–4 · 2 notes'), findsOneWidget, reason: 'the study carries on');
    await tapVerse(tester, 'JOH 4:14');
    await write(tester, 'Living water.');

    await tester.tap(find.text('Finish').first);
    await tester.pumpAndSettle();
    expect(find.byType(StudyReviewScreen), findsOneWidget);
    expect(find.text('John 3–4'), findsOneWidget);
    final labels = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).whereType<String>().toList();
    expect(labels.where((l) => l.startsWith('John ')).toList(), ['John 3–4', 'John 3', 'John 3:3', 'John 4:14']);

    await tester.enterText(find.byType(TextField), 'Thank you, Lord.');
    await tester.scrollUntilVisible(find.text('Save to journal'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Save to journal'));
    await tester.pumpAndSettle();

    expect(h.controller.studyDraft, isNull);
    final entry = h.controller.state.journal.single;
    expect(entry.kind, EntryKind.study);
    expect(entry.text, '''# John 3–4

## John 3
New birth.

## John 3:3
> JOH 3:3

Born again.

## John 4:14
> JOH 4:14

Living water.

## Reflection
Thank you, Lord.
''');
    expect(find.byType(ChapterScreen), findsNothing, reason: 'back to the reader');
  });

  testWidgets('with a vault: one study note, linked from the daily note, shown next time', (tester) async {
    final p = DemoPlatform();
    final h = await pumpAbide(tester,
        at: friday,
        platform: p,
        state: AbideState.initial().copyWith(
            onboarded: true, vault: const VaultConfig(uri: 'demo://vault', name: 'Notes')));
    await openChapter(tester, 'PSA', 23);
    await tapVerse(tester, 'PSA 23:1');
    await tapVerse(tester, 'PSA 23:2');
    await write(tester, 'He leads.');
    await tester.tap(find.text('Finish').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('one note in "Notes", Abide/Study'), findsOneWidget);
    await tester.tap(find.text('Save to Obsidian'));
    await tester.pumpAndSettle();

    expect(p.vaultFiles['Abide/Study/2026-12-04 Psalm 23.md'], '''---
type: study
date: 2026-12-04
passages: ["Psalm 23"]
translation: WEB
tags: [study]
---
## Psalm 23:1–2
> **1** PSA 23:1
> **2** PSA 23:2

He leads.
''');
    expect(p.vaultFiles['2026-12-04.md'], '## Abide\n\n- 07:30 — Studied [[2026-12-04 Psalm 23]]\n');
    expect(h.controller.studyDraft, isNull);

    // Reading Psalm 23 again: a mark beside verse 1 shows what was written.
    await openChapter(tester, 'PSA', 23);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Earlier note'));
    await tester.pumpAndSettle();
    expect(find.text('WHAT YOU WROTE BEFORE'), findsOneWidget);
    expect(find.text('He leads.'), findsOneWidget);
    expect(find.text('Open in Obsidian'), findsOneWidget);
  });

  testWidgets('discard asks first and clears the study', (tester) async {
    final h = await pumpAbide(tester, at: friday);
    await openChapter(tester, 'JOH', 1);
    await tapVerse(tester, 'JOH 1:1');
    await write(tester, 'The Word.');
    await tester.tap(find.text('Finish').first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Discard this study'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Discard this study'));
    await tester.pumpAndSettle();
    expect(find.text('Discard this study?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(h.controller.studyDraft, isNull);
    expect(h.controller.state.journal, isEmpty);
  });

  testWidgets('a study saved in Abide moves into a vault as a study note', (tester) async {
    final p = DemoPlatform();
    final h = await pumpAbide(tester,
        at: friday,
        platform: p,
        state: AbideState.initial().copyWith(onboarded: true, journal: [
          JournalEntry(
              id: 's',
              kind: EntryKind.study,
              text: '# John 3\n\n## John 3:3\n> JOH 3:3\n\nBorn again.\n',
              createdAt: DateTime(2026, 12, 1, 6, 45)),
        ]));
    await h.controller.update((s) => s.copyWith(vault: const VaultConfig(uri: 'demo://vault', name: 'Notes')));
    expect(await h.controller.moveJournalToVault(), 1);
    expect(p.vaultFiles['Abide/Study/2026-12-01 John 3.md'],
        '---\ntype: study\ndate: 2026-12-01\npassages: ["John 3"]\ntags: [study]\n---\n## John 3:3\n> JOH 3:3\n\nBorn again.\n');
    expect(p.vaultFiles['2026-12-01.md'], '## Abide\n\n- 06:45 — Studied [[2026-12-01 John 3]]\n');
    final past = await h.controller.pastStudyNotes();
    expect(past.single.anchor.label, 'John 3:3');
    expect(past.single.text, 'Born again.');
  });
}
