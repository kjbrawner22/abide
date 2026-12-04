import '../scripture/bible.dart';
import '../vault/frontmatter.dart';

/// What a study note is about: a whole chapter (or run of chapters), a verse
/// or range of verses, or an exact phrase within the text.
class StudyAnchor {
  const StudyAnchor._({
    required this.bookCode,
    required this.chapter,
    int? endChapter,
    this.startVerse,
    this.endVerse,
    this.startChar,
    this.endChar,
    this.quote,
  }) : endChapter = endChapter ?? chapter;

  /// A whole chapter, or chapters [chapter]–[endChapter] of one book.
  factory StudyAnchor.chapters(String bookCode, int chapter, [int? endChapter]) =>
      StudyAnchor._(bookCode: bookCode, chapter: chapter, endChapter: endChapter);

  /// Verse [start] (to [end]) of one chapter.
  factory StudyAnchor.verses(String bookCode, int chapter, int start, [int? end]) {
    final e = end ?? start;
    return StudyAnchor._(
        bookCode: bookCode, chapter: chapter, startVerse: e < start ? e : start, endVerse: e < start ? start : e);
  }

  /// An exact phrase: from character [startChar] of verse [startVerse] to
  /// character [endChar] (exclusive) of verse [endVerse].
  factory StudyAnchor.phrase(
    String bookCode,
    int chapter, {
    required int startVerse,
    required int startChar,
    required int endVerse,
    required int endChar,
    required String quote,
  }) =>
      StudyAnchor._(
        bookCode: bookCode,
        chapter: chapter,
        startVerse: startVerse,
        endVerse: endVerse,
        startChar: startChar,
        endChar: endChar,
        quote: quote,
      );

  final String bookCode;
  final int chapter;
  final int endChapter;
  final int? startVerse;
  final int? endVerse;
  final int? startChar;
  final int? endChar;

  /// The selected words, for a phrase.
  final String? quote;

  bool get isChapter => startVerse == null;
  bool get isPhrase => quote != null;

  BookInfo get book => BookInfo.byCode(bookCode)!;

  String get _bookName {
    if (bookCode == 'PSA' && chapter == endChapter) return 'Psalm';
    return book.name;
  }

  /// "John 3", "John 3–4", "John 3:16", "John 3:16–18".
  String get label {
    if (isChapter) return chapter == endChapter ? '$_bookName $chapter' : '$_bookName $chapter–$endChapter';
    final v = startVerse == endVerse ? '$startVerse' : '$startVerse–$endVerse';
    return '$_bookName $chapter:$v';
  }

  /// The verses, for looking up their text.
  Reference? get reference => isChapter ? null : Reference(book, chapter, startVerse!, endVerse);

  /// Whether this note is about [verse] of [chapterNumber] (chapter notes
  /// cover every verse of their chapters).
  bool covers(int chapterNumber, int verse) {
    if (isChapter) return chapterNumber >= chapter && chapterNumber <= endChapter;
    return chapterNumber == chapter && verse >= startVerse! && verse <= endVerse!;
  }

  bool isInChapter(String code, int chapterNumber) =>
      code == bookCode && chapterNumber >= chapter && chapterNumber <= endChapter;

  /// Bible order: book, chapter, then chapter notes before verse notes.
  int compareTo(StudyAnchor other) {
    int idx(String c) => bibleBooks.indexWhere((b) => b.code == c);
    final keys = [
      idx(bookCode) - idx(other.bookCode),
      chapter - other.chapter,
      (startVerse ?? 0) - (other.startVerse ?? 0),
      (startChar ?? -1) - (other.startChar ?? -1),
      (endVerse ?? 0) - (other.endVerse ?? 0),
    ];
    return keys.firstWhere((k) => k != 0, orElse: () => 0);
  }

  static final _labelPattern = RegExp(r'^\s*(.+?)\s+(\d+)(?:\s*[-–]\s*(\d+))?(?::(\d+)(?:\s*[-–]\s*(\d+))?)?\s*$');

  /// Reads a [label] back ("John 3", "John 3–4", "John 3:16–18"); null if it
  /// isn't a reference.
  static StudyAnchor? parse(String text) {
    final m = _labelPattern.firstMatch(text);
    if (m == null) return null;
    final book = BookInfo.byName(m.group(1)!);
    if (book == null) return null;
    final ch = int.parse(m.group(2)!);
    if (m.group(4) == null) {
      final end = m.group(3) == null ? ch : int.parse(m.group(3)!);
      return end < ch ? null : StudyAnchor.chapters(book.code, ch, end);
    }
    if (m.group(3) != null) return null; // "John 3–4:2" isn't something Abide writes
    final v = int.parse(m.group(4)!);
    return StudyAnchor.verses(book.code, ch, v, m.group(5) == null ? v : int.parse(m.group(5)!));
  }

  Map<String, Object?> toJson() => {
        'book': bookCode,
        'chapter': chapter,
        if (endChapter != chapter) 'endChapter': endChapter,
        if (startVerse != null) 'startVerse': startVerse,
        if (endVerse != null) 'endVerse': endVerse,
        if (startChar != null) 'startChar': startChar,
        if (endChar != null) 'endChar': endChar,
        if (quote != null) 'quote': quote,
      };

  factory StudyAnchor.fromJson(Map<String, Object?> j) => StudyAnchor._(
        bookCode: j['book'] as String,
        chapter: j['chapter'] as int,
        endChapter: j['endChapter'] as int?,
        startVerse: j['startVerse'] as int?,
        endVerse: j['endVerse'] as int?,
        startChar: j['startChar'] as int?,
        endChar: j['endChar'] as int?,
        quote: j['quote'] as String?,
      );

  @override
  bool operator ==(Object other) =>
      other is StudyAnchor &&
      other.bookCode == bookCode &&
      other.chapter == chapter &&
      other.endChapter == endChapter &&
      other.startVerse == startVerse &&
      other.endVerse == endVerse &&
      other.startChar == startChar &&
      other.endChar == endChar &&
      other.quote == quote;

  @override
  int get hashCode => Object.hash(bookCode, chapter, endChapter, startVerse, endVerse, startChar, endChar, quote);

  @override
  String toString() => label;
}

/// One note in a study, on one passage.
class StudyNote {
  const StudyNote({required this.id, required this.anchor, required this.text, required this.createdAt});

  final String id;
  final StudyAnchor anchor;
  final String text;
  final DateTime createdAt;

  StudyNote copyWith({StudyAnchor? anchor, String? text}) =>
      StudyNote(id: id, anchor: anchor ?? this.anchor, text: text ?? this.text, createdAt: createdAt);

  Map<String, Object?> toJson() => {
        'id': id,
        'anchor': anchor.toJson(),
        'text': text,
        'createdAt': createdAt.toIso8601String(),
      };

  factory StudyNote.fromJson(Map<String, Object?> j) => StudyNote(
        id: j['id'] as String,
        anchor: StudyAnchor.fromJson((j['anchor'] as Map).cast<String, Object?>()),
        text: j['text'] as String? ?? '',
        createdAt: DateTime.parse(j['createdAt'] as String),
      );
}

/// A chapter read during a study.
typedef StudyChapter = ({String book, int chapter});

/// A study in progress: notes taken while reading one or more chapters,
/// kept on the phone until they're committed together.
class StudySession {
  const StudySession({
    required this.id,
    required this.startedAt,
    this.notes = const [],
    this.chapters = const [],
    this.reflection = '',
  });

  final String id;
  final DateTime startedAt;
  final List<StudyNote> notes;

  /// Chapters read during the study, in the order they were opened.
  final List<StudyChapter> chapters;

  /// A closing thought on the whole study.
  final String reflection;

  /// Notes with something written, in Bible order.
  List<StudyNote> get sortedNotes =>
      notes.where((n) => n.text.trim().isNotEmpty).toList()..sort((a, b) => a.anchor.compareTo(b.anchor));

  bool get isEmpty => sortedNotes.isEmpty && reflection.trim().isEmpty;

  StudySession upsertNote(StudyNote note) {
    final list = [...notes];
    final i = list.indexWhere((n) => n.id == note.id);
    if (i == -1) {
      list.add(note);
    } else {
      list[i] = note;
    }
    return _copy(notes: list).withChapter(note.anchor.bookCode, note.anchor.chapter);
  }

  StudySession removeNote(String id) => _copy(notes: notes.where((n) => n.id != id).toList());

  StudySession withChapter(String book, int chapter) {
    if (chapters.any((c) => c.book == book && c.chapter == chapter)) return this;
    return _copy(chapters: [...chapters, (book: book, chapter: chapter)]);
  }

  StudySession withReflection(String text) => _copy(reflection: text);

  StudySession _copy({List<StudyNote>? notes, List<StudyChapter>? chapters, String? reflection}) => StudySession(
        id: id,
        startedAt: startedAt,
        notes: notes ?? this.notes,
        chapters: chapters ?? this.chapters,
        reflection: reflection ?? this.reflection,
      );

  /// The chapters studied, compactly: "John 3–4", "John 3; Romans 8",
  /// "Psalm 23", "Psalms 23, 27".
  String get title {
    final byBook = <String, Set<int>>{};
    for (final c in chapters) {
      byBook.putIfAbsent(c.book, () => {}).add(c.chapter);
    }
    for (final n in sortedNotes) {
      for (var ch = n.anchor.chapter; ch <= n.anchor.endChapter; ch++) {
        byBook.putIfAbsent(n.anchor.bookCode, () => {}).add(ch);
      }
    }
    final books = byBook.keys.toList()
      ..sort((a, b) => bibleBooks.indexWhere((x) => x.code == a) - bibleBooks.indexWhere((x) => x.code == b));
    return [
      for (final code in books) _bookChapters(code, byBook[code]!.toList()..sort()),
    ].join('; ');
  }

  static String _bookChapters(String code, List<int> chapters) {
    final runs = <String>[];
    for (var i = 0; i < chapters.length;) {
      var j = i;
      while (j + 1 < chapters.length && chapters[j + 1] == chapters[j] + 1) {
        j++;
      }
      runs.add(i == j ? '${chapters[i]}' : '${chapters[i]}–${chapters[j]}');
      i = j + 1;
    }
    final book = BookInfo.byCode(code)!;
    final name = code == 'PSA' ? (chapters.length == 1 ? 'Psalm' : 'Psalms') : book.name;
    return '$name ${runs.join(', ')}';
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'startedAt': startedAt.toIso8601String(),
        'notes': [for (final n in notes) n.toJson()],
        'chapters': [
          for (final c in chapters) {'book': c.book, 'chapter': c.chapter}
        ],
        'reflection': reflection,
      };

  static StudySession? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, Object?>();
    return StudySession(
      id: j['id'] as String,
      startedAt: DateTime.parse(j['startedAt'] as String),
      notes: [
        for (final n in j['notes'] as List? ?? const []) StudyNote.fromJson((n as Map).cast<String, Object?>())
      ],
      chapters: [
        for (final c in j['chapters'] as List? ?? const [])
          (book: (c as Map)['book'] as String, chapter: c['chapter'] as int)
      ],
      reflection: j['reflection'] as String? ?? '',
    );
  }
}

/// A note from a study that was already committed, read back for the reader.
class PastStudyNote {
  const PastStudyNote({required this.anchor, required this.text, required this.title, this.date, this.path});
  final StudyAnchor anchor;
  final String text;

  /// The study it came from, e.g. "John 3–4".
  final String title;
  final DateTime? date;

  /// In a vault: the study note's path.
  final String? path;
}

/// A committed study read back from Markdown.
class ParsedStudy {
  const ParsedStudy({required this.notes, this.reflection = '', this.date});
  final List<({StudyAnchor anchor, String text})> notes;
  final String reflection;
  final DateTime? date;
}

/// The Markdown a study is committed as. Each note is a `## Reference`
/// section: verses and phrases are quoted under it; chapters are cited by
/// reference only.
///
/// ```markdown
/// ---
/// type: study
/// date: 2026-12-04
/// passages: ["John 3", "John 4"]
/// translation: WEB
/// tags: [study]
/// ---
/// ## John 3
/// What the whole chapter says about new birth.
///
/// ## John 3:16
/// > For God so loved the world, …
///
/// My note.
///
/// ## Reflection
/// A closing thought.
/// ```
class StudyFormat {
  static const reflectionHeading = 'Reflection';

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// The body: one section per note, then the reflection. [verseText] gives
  /// each verse's text for quoting (null if it isn't in the Bible).
  static String body(StudySession s, String? Function(String book, int chapter, int verse) verseText) {
    final out = StringBuffer();
    for (final n in s.sortedNotes) {
      out.writeln('## ${n.anchor.label}');
      final quote = _quote(n.anchor, verseText);
      if (quote.isNotEmpty) {
        out.writeln(quote);
        out.writeln();
      }
      out.writeln(n.text.trim());
      out.writeln();
    }
    if (s.reflection.trim().isNotEmpty) {
      out.writeln('## $reflectionHeading');
      out.writeln(s.reflection.trim());
      out.writeln();
    }
    return '${out.toString().trimRight()}\n';
  }

  static String _quote(StudyAnchor a, String? Function(String, int, int) verseText) {
    if (a.isChapter) return '';
    if (a.isPhrase) return '> ${a.quote!.trim().replaceAll('\n', ' ')}';
    final lines = <String>[];
    for (var v = a.startVerse!; v <= a.endVerse!; v++) {
      final t = verseText(a.bookCode, a.chapter, v);
      if (t == null || t.isEmpty) continue;
      lines.add(a.startVerse == a.endVerse ? '> $t' : '> **$v** $t');
    }
    return lines.join('\n');
  }

  /// The whole note for a vault, with properties.
  static String note(
    StudySession s, {
    required DateTime date,
    required String translation,
    required String? Function(String book, int chapter, int verse) verseText,
  }) {
    return withProperties(s.title, body(s, verseText), date: date, translation: translation);
  }

  /// A study note from its [title] ("John 3–4") and Markdown [body].
  static String withProperties(String title, String body, {required DateTime date, String? translation}) {
    final passages = title.split('; ').map(Frontmatter.quote).join(', ');
    return '---\n'
        'type: study\n'
        'date: ${_date(date)}\n'
        'passages: [$passages]\n'
        '${translation == null ? '' : 'translation: $translation\n'}'
        'tags: [study]\n'
        '---\n'
        '$body';
  }

  /// A local study entry's title and body (it starts with `# Title`).
  static ({String title, String body}) splitEntry(String text) {
    final t = text.trimLeft();
    final first = t.split('\n').first;
    if (!first.startsWith('# ')) return (title: 'Study', body: t);
    return (title: first.substring(2).trim(), body: '${t.substring(first.length).trim()}\n');
  }

  /// "2026-12-04 John 3–4.md", with a number added if that's taken.
  static String fileName(StudySession s, DateTime date, Set<String> taken) => fileNameFor(s.title, date, taken);

  static String fileNameFor(String title, DateTime date, Set<String> taken) {
    var base = '${_date(date)} $title'.replaceAll(RegExp(r'[\\/:*?"<>|#^\[\]]'), '').trim();
    if (base.length > 80) base = base.substring(0, 80).trimRight();
    final lower = {for (final t in taken) t.toLowerCase()};
    var name = '$base.md';
    for (var i = 2; lower.contains(name.toLowerCase()); i++) {
      name = '$base $i.md';
    }
    return name;
  }

  static bool isStudy(String md) => Frontmatter.unquote(Frontmatter.read(md)['type'] ?? '') == 'study';

  /// Reads a committed study (a vault note, or a local journal entry, which
  /// may start with a `# Title` line). Sections that aren't references are
  /// kept with the note before them.
  static ParsedStudy parse(String md) {
    final props = Frontmatter.read(md);
    final dateText = Frontmatter.unquote(props['date'] ?? '');
    final date = DateTime.tryParse(dateText);
    final notes = <({StudyAnchor anchor, String text})>[];
    var reflection = '';
    StudyAnchor? current;
    var inReflection = false;
    final buf = <String>[];

    void flush() {
      final lines = [...buf];
      buf.clear();
      if (inReflection) {
        reflection = lines.join('\n').trim();
        return;
      }
      if (current == null) return;
      // Drop the quoted passage at the top; the rest is the note.
      var i = 0;
      while (i < lines.length && (lines[i].startsWith('>') || lines[i].trim().isEmpty)) {
        i++;
      }
      notes.add((anchor: current, text: lines.skip(i).join('\n').trim()));
    }

    for (final raw in Frontmatter.body(md).split('\n')) {
      final line = raw.trimRight();
      if (line.startsWith('## ')) {
        final heading = line.substring(3).trim();
        final anchor = StudyAnchor.parse(heading);
        if (anchor != null || heading == reflectionHeading) {
          flush();
          current = anchor;
          inReflection = anchor == null;
          continue;
        }
      }
      if (current == null && !inReflection) continue; // title, or anything before the first note
      buf.add(line);
    }
    flush();
    return ParsedStudy(notes: notes, reflection: reflection, date: date);
  }
}
