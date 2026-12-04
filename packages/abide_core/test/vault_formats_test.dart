import 'package:abide_core/abide_core.dart';
import 'package:test/test.dart';

void main() {
  final created = DateTime(2026, 12, 3, 9, 15);
  const mom = Person(id: '1', name: 'Mom', phone: '555');
  const sam = Person(id: '2', name: 'Sam Rivera', phone: '556');

  group('Frontmatter', () {
    const note = '---\ntype: prayer\ncreated: 2026-12-03\nanswered:\nperson: "[[Mom]]"\ncustom: keep me\n---\nBody line\n\nMore body\n';

    test('reads simple properties, unquoted', () {
      final p = Frontmatter.read(note);
      expect(p['type'], 'prayer');
      expect(p['answered'], '');
      expect(p['person'], '[[Mom]]');
      expect(p['custom'], 'keep me');
    });

    test('set changes exactly one line', () {
      final out = Frontmatter.set(note, 'answered', '2026-12-10');
      expect(out, note.replaceFirst('answered:\n', 'answered: 2026-12-10\n'));
      expect(Frontmatter.set(out, 'answered', null), note);
    });

    test('set adds a missing property inside the block, or a new block', () {
      expect(Frontmatter.set('---\ntype: prayer\n---\nhi\n', 'answered', '2026-12-10'),
          '---\ntype: prayer\nanswered: 2026-12-10\n---\nhi\n');
      expect(Frontmatter.set('just text\n', 'a', 'b'), '---\na: b\n---\njust text\n');
    });

    test('body skips the block; notes without one are all body', () {
      expect(Frontmatter.body(note), 'Body line\n\nMore body\n');
      expect(Frontmatter.body('plain'), 'plain');
      expect(Frontmatter.read('plain'), isEmpty);
    });
  });

  group('PrayerNotes', () {
    test('create then parse round-trips, with the person linked', () {
      final e = JournalEntry(id: 'x', kind: EntryKind.prayer, text: "Mom's surgery on Friday", createdAt: created, personId: '1');
      final md = PrayerNotes.create(e, person: mom);
      expect(md, '---\ntype: prayer\ncreated: 2026-12-03\nanswered:\nperson: "[[Mom]]"\ntags: [prayer]\n---\nMom\'s surgery on Friday\n');
      final back = PrayerNotes.parse('Abide/Prayers/Mom.md', md, people: const [mom, sam])!;
      expect(back.text, "Mom's surgery on Friday");
      expect(back.createdAt, DateTime(2026, 12, 3));
      expect(back.isAnswered, isFalse);
      expect(back.personId, '1');
      expect(back.id, 'Abide/Prayers/Mom.md');
    });

    test('marking answered touches only that property; edits in Obsidian survive', () {
      final e = JournalEntry(id: 'x', kind: EntryKind.prayer, text: 'Job interview', createdAt: created);
      final editedInObsidian = PrayerNotes.create(e).replaceFirst('Job interview', 'Job interview\n\n> Update: second round! #thankful');
      final answered = PrayerNotes.setAnswered(editedInObsidian, DateTime(2026, 12, 10));
      expect(answered, contains('answered: 2026-12-10'));
      expect(answered, contains('> Update: second round! #thankful'));
      expect(PrayerNotes.parse('p.md', answered)!.answeredAt, DateTime(2026, 12, 10));
      expect(PrayerNotes.setAnswered(answered, null), editedInObsidian);
    });

    test('ignores notes that are not prayers', () {
      expect(PrayerNotes.parse('a.md', '# Meeting notes\n'), isNull);
      expect(PrayerNotes.parse('a.md', '---\ntype: idea\n---\nx'), isNull);
      expect(PrayerNotes.isPrayer('---\ntype: prayer\n---\n'), isTrue);
    });

    test('CRLF notes from other editors still parse', () {
      const md = '---\r\ntype: prayer\r\ncreated: 2026-12-03\r\nanswered:\r\n---\r\nPeace for Dad\r\n';
      expect(Frontmatter.read(md)['type'], 'prayer');
      expect(PrayerNotes.parse('p.md', md)!.text, 'Peace for Dad');
      final answered = PrayerNotes.setAnswered(md, DateTime(2026, 12, 10));
      expect(answered, contains('answered: 2026-12-10\r\n'), reason: 'keeps CRLF');
    });

    test('file names are safe, short and unique', () {
      expect(PrayerNotes.fileName('Mom: surgery / recovery?', {}), 'Mom surgery recovery.md');
      expect(PrayerNotes.fileName('Peace', {'peace.md'}), 'Peace 2.md');
      expect(PrayerNotes.fileName('Peace', {'Peace.md', 'Peace 2.md'}), 'Peace 3.md');
      expect(PrayerNotes.fileName('  ', {}), 'Prayer.md');
      expect(PrayerNotes.fileName('.hidden', {}), 'Prayer.md');
      expect(PrayerNotes.fileName('a' * 100, {}).length, 63);
      expect(PrayerNotes.fileName('First line\nsecond line', {}), 'First line.md');
    });

    test('the Bases view points at the prayers folder', () {
      final base = PrayerNotes.baseFile('Abide/Prayers');
      expect(base, contains('file.inFolder("Abide/Prayers")'));
      expect(base, contains('name: Still praying'));
      expect(base, contains('name: Answered'));
    });
  });

  group('DailyNotes', () {
    test('creates the note with an Abide section', () {
      expect(DailyNotes.append(null, created, 'Grateful'), '## Abide\n\n- 09:15 — Grateful\n');
    });

    test('appends a section to a note that has none, leaving the rest alone', () {
      const note = '# Thursday\n\nMeeting at 10.\n';
      expect(DailyNotes.append(note, created, 'Grateful'),
          '# Thursday\n\nMeeting at 10.\n\n## Abide\n\n- 09:15 — Grateful\n');
      expect(DailyNotes.append('No newline at end', created, 'x'),
          'No newline at end\n\n## Abide\n\n- 09:15 — x\n');
    });

    test('adds to the end of the Abide section, before the next section', () {
      const note = '## Abide\n\n- 09:15 — First\n\n## Work\n\n- standup\n';
      final out = DailyNotes.append(note, DateTime(2026, 12, 3, 21, 40), 'Second');
      expect(out, '## Abide\n\n- 09:15 — First\n- 21:40 — Second\n\n## Work\n\n- standup\n');
      expect(DailyNotes.entries(out).map((e) => e.text), ['First', 'Second']);
    });

    test('a heading with nothing under it yet', () {
      expect(DailyNotes.append('## Abide\n', created, 'x'), '## Abide\n\n- 09:15 — x\n');
    });

    test('multi-line text stays on one bullet; deeper headings stay in the section', () {
      const note = '## Abide\n\n- 09:15 — One\n### detail\n- 10:00 — Two\n';
      expect(DailyNotes.entries(note).length, 2);
      expect(DailyNotes.line(created, 'a\nb'), '- 09:15 — a b');
    });
  });

  group('VaultLayout', () {
    test('defaults', () {
      const l = VaultLayout();
      expect(l.dailyNotePath(created), '2026-12-03.md');
      expect(l.prayersFolder, 'Abide/Prayers');
      expect(l.prayerListBase, 'Abide/Prayer list.base');
    });

    test('reads Daily notes settings', () {
      final l = VaultLayout.fromDailyNotesJson('{"folder":"/Journal/Daily/","format":"YYYY/MM-MMMM/YYYY-MM-DD dddd","template":"T"}');
      expect(l.dailyNotePath(created), 'Journal/Daily/2026/12-December/2026-12-03 Thursday.md');
      expect(VaultLayout.fromDailyNotesJson('{}').dailyNotePath(created), '2026-12-03.md');
      expect(VaultLayout.fromDailyNotesJson(null).dailyNotePath(created), '2026-12-03.md');
      expect(VaultLayout.fromDailyNotesJson('{"format":""}').dailyFormat, 'YYYY-MM-DD');
    });

    test('moment tokens and literals', () {
      expect(MomentFormat.format(created, 'ddd, MMM Do YYYY'), 'Thu, Dec 3rd 2026');
      expect(MomentFormat.format(created, '[Week of] YY-M-D'), 'Week of 26-12-3');
      expect(MomentFormat.format(DateTime(2026, 12, 11), 'Do'), '11th');
      expect(MomentFormat.format(DateTime(2026, 12, 22), 'Do'), '22nd');
    });
  });

  test('People become links once, whole words only', () {
    expect(linkPeople('Lunch with Mom and Sam Rivera', [mom, sam]), 'Lunch with [[Mom]] and [[Sam Rivera]]');
    expect(linkPeople('Already [[Mom]]', [mom]), 'Already [[Mom]]');
    expect(linkPeople('Momentum', [mom]), 'Momentum');
  });

  test('vault connection survives a save', () {
    final s = AbideState.initial().copyWith(
        vault: VaultConfig(uri: 'content://tree/x', name: 'Obsidian', layout: VaultLayout.fromDailyNotesJson('{"folder":"Daily"}')));
    final back = AbideState.fromJson(s.toJson());
    expect(back.vault!.name, 'Obsidian');
    expect(back.vault!.layout.dailyFolder, 'Daily');
    expect(back.copyWith(clearVault: true).vault, isNull);
    expect(AbideState.fromJson(AbideState.initial().toJson()).vault, isNull);
  });
}
