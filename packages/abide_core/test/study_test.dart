import 'package:abide_core/abide_core.dart';
import 'package:test/test.dart';

String? verse(String book, int ch, int v) => {
      'JOH 3 16': 'For God so loved the world, that he gave his one and only Son.',
      'JOH 3 17': 'For God didn’t send his Son into the world to judge the world.',
    }['$book $ch $v'];

final t0 = DateTime(2026, 12, 4, 9);

StudyNote note(String id, StudyAnchor a, String text) => StudyNote(id: id, anchor: a, text: text, createdAt: t0);

void main() {
  group('StudyAnchor', () {
    test('labels', () {
      expect(StudyAnchor.chapters('JOH', 3).label, 'John 3');
      expect(StudyAnchor.chapters('JOH', 3, 4).label, 'John 3–4');
      expect(StudyAnchor.verses('JOH', 3, 16).label, 'John 3:16');
      expect(StudyAnchor.verses('JOH', 3, 18, 16).label, 'John 3:16–18', reason: 'range normalised');
      expect(StudyAnchor.chapters('PSA', 23).label, 'Psalm 23');
      expect(StudyAnchor.chapters('PSA', 23, 24).label, 'Psalms 23–24');
    });

    test('parse reads labels back', () {
      for (final a in [
        StudyAnchor.chapters('JOH', 3),
        StudyAnchor.chapters('JOH', 3, 4),
        StudyAnchor.verses('JOH', 3, 16),
        StudyAnchor.verses('1JO', 1, 8, 9),
        StudyAnchor.chapters('PSA', 23),
      ]) {
        expect(StudyAnchor.parse(a.label), a, reason: a.label);
      }
      expect(StudyAnchor.parse('Reflection'), isNull);
      expect(StudyAnchor.parse('Not a book 3'), isNull);
    });

    test('covers and Bible order', () {
      final ch = StudyAnchor.chapters('JOH', 3);
      final v = StudyAnchor.verses('JOH', 3, 16, 18);
      expect(ch.covers(3, 1), isTrue);
      expect(v.covers(3, 17), isTrue);
      expect(v.covers(3, 19), isFalse);
      expect(v.covers(4, 16), isFalse);
      final sorted = [v, StudyAnchor.verses('GEN', 1, 1), ch, StudyAnchor.verses('JOH', 3, 2)]
        ..sort((a, b) => a.compareTo(b));
      expect(sorted.map((a) => a.label), ['Genesis 1:1', 'John 3', 'John 3:2', 'John 3:16–18']);
    });

    test('JSON round trip, including a phrase', () {
      final p = StudyAnchor.phrase('JOH', 3,
          startVerse: 16, startChar: 4, endVerse: 16, endChar: 18, quote: 'God so loved');
      expect(StudyAnchor.fromJson(p.toJson()), p);
      expect(p.label, 'John 3:16');
    });
  });

  group('StudySession', () {
    test('title compresses chapters by book', () {
      var s = StudySession(id: 's', startedAt: t0);
      s = s.withChapter('JOH', 3).withChapter('JOH', 4).withChapter('ROM', 8).withChapter('JOH', 6);
      expect(s.title, 'John 3–4, 6; Romans 8');
      expect(StudySession(id: 's', startedAt: t0).withChapter('PSA', 23).title, 'Psalm 23');
    });

    test('empty notes are left out and sorted in Bible order', () {
      final s = StudySession(id: 's', startedAt: t0)
          .upsertNote(note('a', StudyAnchor.verses('JOH', 3, 16), 'Loved'))
          .upsertNote(note('b', StudyAnchor.chapters('JOH', 3), 'New birth'))
          .upsertNote(note('c', StudyAnchor.verses('JOH', 3, 5), '   '));
      expect(s.sortedNotes.map((n) => n.id), ['b', 'a']);
      expect(s.chapters, [(book: 'JOH', chapter: 3)]);
    });

    test('JSON round trip', () {
      final s = StudySession(id: 's', startedAt: t0)
          .upsertNote(note('a', StudyAnchor.verses('JOH', 3, 16), 'Loved'))
          .withReflection('Grace');
      final back = StudySession.fromJson(s.toJson())!;
      expect(back.notes.single.anchor, s.notes.single.anchor);
      expect(back.reflection, 'Grace');
      expect(back.chapters, s.chapters);
    });

    test('kept in AbideState', () {
      final s = StudySession(id: 's', startedAt: t0).upsertNote(note('a', StudyAnchor.chapters('JOH', 3), 'x'));
      final state = AbideState.initial().copyWith(studyDraft: s);
      final back = AbideState.fromJson(state.toJson());
      expect(back.studyDraft!.notes.single.text, 'x');
      expect(back.copyWith(clearStudyDraft: true).studyDraft, isNull);
    });
  });

  group('StudyFormat', () {
    final session = StudySession(id: 's', startedAt: t0)
        .withChapter('JOH', 3)
        .withChapter('JOH', 4)
        .upsertNote(note('a', StudyAnchor.verses('JOH', 3, 16, 17), 'He gave.'))
        .upsertNote(note('b', StudyAnchor.chapters('JOH', 4), 'Living water.\n\n- thirst'))
        .upsertNote(note('c', StudyAnchor.chapters('JOH', 3), 'New birth.'))
        .upsertNote(note(
            'd',
            StudyAnchor.phrase('JOH', 3, startVerse: 16, startChar: 4, endVerse: 16, endChar: 18, quote: 'God so loved'),
            'So loved.'))
        .withReflection('Thank you, Lord.');

    test('chapters by reference only; verses and phrases quoted', () {
      final md = StudyFormat.note(session, date: t0, translation: 'WEB', verseText: verse);
      expect(md, '''---
type: study
date: 2026-12-04
passages: ["John 3–4"]
translation: WEB
tags: [study]
---
## John 3
New birth.

## John 3:16–17
> **16** For God so loved the world, that he gave his one and only Son.
> **17** For God didn’t send his Son into the world to judge the world.

He gave.

## John 3:16
> God so loved

So loved.

## John 4
Living water.

- thirst

## Reflection
Thank you, Lord.
''');
    });

    test('parse reads notes and reflection back', () {
      final md = StudyFormat.note(session, date: t0, translation: 'WEB', verseText: verse);
      expect(StudyFormat.isStudy(md), isTrue);
      final p = StudyFormat.parse(md);
      expect(p.date, DateTime(2026, 12, 4));
      expect(p.notes.map((n) => n.anchor.label), ['John 3', 'John 3:16–17', 'John 3:16', 'John 4']);
      expect(p.notes.map((n) => n.text), ['New birth.', 'He gave.', 'So loved.', 'Living water.\n\n- thirst']);
      expect(p.reflection, 'Thank you, Lord.');
    });

    test('parse a local entry with a title line, and other headings stay in the note', () {
      final p = StudyFormat.parse('# John 3\n\n## John 3:3\n> quote\n\nBorn again.\n## Thoughts\nmore\n');
      expect(p.notes.single.text, 'Born again.\n## Thoughts\nmore');
    });

    test('file name', () {
      expect(StudyFormat.fileName(session, t0, {}), '2026-12-04 John 3–4.md');
      expect(StudyFormat.fileName(session, t0, {'2026-12-04 John 3–4.md'}), '2026-12-04 John 3–4 2.md');
    });
  });
}
