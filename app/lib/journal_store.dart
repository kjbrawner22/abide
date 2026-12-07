import 'package:abide_core/abide_core.dart';

import 'controller.dart';

/// Where prayers and journal notes live: Abide's own storage, or the
/// connected Obsidian vault (as Markdown, edited in Obsidian).
abstract class JournalStore {
  bool get isVault;

  /// Prayers, plus journal notes (all of them locally; the last [days] days
  /// of daily notes in a vault).
  Future<List<JournalEntry>> load({int days = 14});

  Future<void> add(EntryKind kind, String text, {String? personId});

  Future<void> setAnswered(JournalEntry e, bool answered);

  /// Abide's own storage only; vault notes are edited in Obsidian.
  Future<void> edit(JournalEntry e, String text);
  Future<void> remove(JournalEntry e);

  /// Commits a Scripture study as one entry. In a vault, returns its path.
  Future<String?> addStudy(StudySession s);

  /// Every note from committed studies, for showing beside the text.
  Future<List<PastStudyNote>> loadStudies();

  /// The inbox as Markdown (see InboxFormat); null if there is none yet.
  Future<String?> readInbox();
  Future<void> writeInbox(String md);

  /// A line in today's daily note after a review (vault only).
  Future<void> logReview(String summary);
}

List<PastStudyNote> _pastNotes(String md, {required String title, DateTime? date, String? path}) {
  final parsed = StudyFormat.parse(md);
  return [
    for (final n in parsed.notes)
      if (n.text.isNotEmpty)
        PastStudyNote(anchor: n.anchor, text: n.text, title: title, date: parsed.date ?? date, path: path),
  ];
}

class LocalJournalStore implements JournalStore {
  LocalJournalStore(this.app);
  final AppController app;

  @override
  bool get isVault => false;

  @override
  Future<List<JournalEntry>> load({int days = 14}) async => app.state.journal;

  @override
  Future<void> add(EntryKind kind, String text, {String? personId}) => app.update((s) => s.upsertEntry(
      JournalEntry(id: app.newId(), kind: kind, text: text, createdAt: app.now(), personId: personId)));

  @override
  Future<void> setAnswered(JournalEntry e, bool answered) => app.update((s) => s.upsertEntry(
      answered ? e.copyWith(answeredAt: app.now()) : e.copyWith(clearAnswered: true)));

  @override
  Future<void> edit(JournalEntry e, String text) => app.update((s) => s.upsertEntry(e.copyWith(text: text)));

  @override
  Future<void> remove(JournalEntry e) => app.update((s) => s.removeEntry(e.id));

  @override
  Future<String?> addStudy(StudySession s) async {
    final text = '# ${s.title}\n\n${StudyFormat.body(s, app.verseText)}';
    await app.update((st) =>
        st.upsertEntry(JournalEntry(id: app.newId(), kind: EntryKind.study, text: text, createdAt: app.now())));
    return null;
  }

  @override
  Future<List<PastStudyNote>> loadStudies() async => [
        for (final e in app.state.journal)
          if (e.kind == EntryKind.study)
            ..._pastNotes(e.text, title: _title(e.text), date: e.createdAt),
      ];

  static String _title(String text) => StudyFormat.splitEntry(text).title;

  @override
  Future<String?> readInbox() async => app.state.inbox.isEmpty ? null : app.state.inbox;

  @override
  Future<void> writeInbox(String md) => app.updateQuietly((s) => s.copyWith(inbox: md));

  @override
  Future<void> logReview(String summary) async {}
}

class VaultWriteException implements Exception {
  const VaultWriteException(this.path);
  final String path;
  @override
  String toString() => 'Couldn\'t save $path in the vault';
}

/// Prayers as notes in `Abide/Prayers/`; journal notes appended to daily
/// notes. Every change re-reads the file first and touches only what it must.
class VaultJournalStore implements JournalStore {
  VaultJournalStore(this.app, this.vault);
  final AppController app;
  final VaultConfig vault;

  VaultLayout get layout => vault.layout;

  @override
  bool get isVault => true;

  Person? _person(String? id) {
    for (final p in app.state.people) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<void> _write(String path, String content) async {
    if (!await app.platform.vaultWrite(vault.uri, path, content)) throw VaultWriteException(path);
  }

  @override
  Future<List<JournalEntry>> load({int days = 14}) async {
    final out = <JournalEntry>[];
    final folder = layout.prayersFolder;
    for (final name in await app.platform.vaultList(vault.uri, folder) ?? const <String>[]) {
      if (!name.endsWith('.md')) continue;
      final path = '$folder/$name';
      final md = await app.platform.vaultRead(vault.uri, path);
      final e = md == null ? null : PrayerNotes.parse(path, md, people: app.state.people);
      if (e != null) out.add(e);
    }
    final today = app.now();
    for (var i = 0; i < days; i++) {
      final day = DateTime(today.year, today.month, today.day - i);
      final path = layout.dailyNotePath(day);
      final md = await app.platform.vaultRead(vault.uri, path);
      if (md == null) continue;
      final entries = DailyNotes.entries(md);
      for (var j = 0; j < entries.length; j++) {
        final t = entries[j].time.split(':');
        out.add(JournalEntry(
          id: 'daily:$path#$j',
          kind: EntryKind.note,
          text: entries[j].text,
          createdAt: DateTime(day.year, day.month, day.day, int.parse(t[0]), int.parse(t[1])),
        ));
      }
    }
    return out;
  }

  /// Writes the Bases view once; never overwrites the person's edits to it.
  Future<void> ensurePrayerList() async {
    if (await app.platform.vaultRead(vault.uri, layout.prayerListBase) == null) {
      await _write(layout.prayerListBase, PrayerNotes.baseFile(layout.prayersFolder));
    }
  }

  @override
  Future<void> add(EntryKind kind, String text, {String? personId, DateTime? at, DateTime? answeredAt}) async {
    final when = at ?? app.now();
    if (kind == EntryKind.study) {
      final e = StudyFormat.splitEntry(text);
      await _writeStudy(e.title, e.body, when, translation: null);
    } else if (kind == EntryKind.prayer) {
      final taken = {...?await app.platform.vaultList(vault.uri, layout.prayersFolder)};
      final path = '${layout.prayersFolder}/${PrayerNotes.fileName(text, taken)}';
      final entry = JournalEntry(
          id: path, kind: kind, text: text, createdAt: when, answeredAt: answeredAt, personId: personId);
      await _write(path, PrayerNotes.create(entry, person: _person(personId)));
      await ensurePrayerList();
    } else {
      final path = layout.dailyNotePath(when);
      final existing = await app.platform.vaultRead(vault.uri, path);
      await _write(path, DailyNotes.append(existing, when, linkPeople(text, app.state.people)));
    }
  }

  @override
  Future<void> setAnswered(JournalEntry e, bool answered) async {
    final md = await app.platform.vaultRead(vault.uri, e.id);
    if (md == null) throw VaultWriteException(e.id);
    await _write(e.id, PrayerNotes.setAnswered(md, answered ? app.now() : null));
  }

  @override
  Future<void> edit(JournalEntry e, String text) => throw UnsupportedError('Edit in Obsidian');

  @override
  Future<void> remove(JournalEntry e) => throw UnsupportedError('Delete in Obsidian');

  @override
  Future<String?> addStudy(StudySession s) => _writeStudy(
      s.title, StudyFormat.body(s, app.verseText), app.now(),
      translation: app.state.translationId.toUpperCase());

  /// Writes a study note to `Abide/Study/` and links it from that day's
  /// daily note.
  Future<String> _writeStudy(String title, String body, DateTime when, {required String? translation}) async {
    final folder = layout.studyFolder;
    final taken = {...?await app.platform.vaultList(vault.uri, folder)};
    final name = StudyFormat.fileNameFor(title, when, taken);
    final path = '$folder/$name';
    await _write(path, StudyFormat.withProperties(title, body, date: when, translation: translation));
    // A line in that day's daily note links to it.
    final daily = layout.dailyNotePath(when);
    final existing = await app.platform.vaultRead(vault.uri, daily);
    final link = name.substring(0, name.length - 3);
    await _write(daily, DailyNotes.append(existing, when, 'Studied [[$link]]'));
    return path;
  }

  @override
  Future<List<PastStudyNote>> loadStudies() async {
    final out = <PastStudyNote>[];
    final folder = layout.studyFolder;
    for (final name in await app.platform.vaultList(vault.uri, folder) ?? const <String>[]) {
      if (!name.endsWith('.md')) continue;
      final path = '$folder/$name';
      final md = await app.platform.vaultRead(vault.uri, path);
      if (md == null || !StudyFormat.isStudy(md)) continue;
      final title = name.substring(0, name.length - 3).replaceFirst(RegExp(r'^\d{4}-\d{2}-\d{2} '), '');
      out.addAll(_pastNotes(md, title: title, path: path));
    }
    return out;
  }

  @override
  Future<String?> readInbox() => app.platform.vaultRead(vault.uri, layout.inboxFile);

  @override
  Future<void> writeInbox(String md) => _write(layout.inboxFile, md);

  @override
  Future<void> logReview(String summary) async {
    final when = app.now();
    final path = layout.dailyNotePath(when);
    final existing = await app.platform.vaultRead(vault.uri, path);
    await _write(path, DailyNotes.append(existing, when, summary));
  }

  /// The note to open in Obsidian for [e].
  String pathFor(JournalEntry e) => e.id.startsWith('daily:') ? e.id.substring(6).split('#').first : e.id;
}
