/// Canonical book order with the 3-letter codes used in the bundled assets.
const bibleBooks = <BookInfo>[
  BookInfo('GEN', 'Genesis'), BookInfo('EXO', 'Exodus'), BookInfo('LEV', 'Leviticus'),
  BookInfo('NUM', 'Numbers'), BookInfo('DEU', 'Deuteronomy'), BookInfo('JOS', 'Joshua'),
  BookInfo('JDG', 'Judges'), BookInfo('RUT', 'Ruth'), BookInfo('1SA', '1 Samuel'),
  BookInfo('2SA', '2 Samuel'), BookInfo('1KI', '1 Kings'), BookInfo('2KI', '2 Kings'),
  BookInfo('1CH', '1 Chronicles'), BookInfo('2CH', '2 Chronicles'), BookInfo('EZR', 'Ezra'),
  BookInfo('NEH', 'Nehemiah'), BookInfo('EST', 'Esther'), BookInfo('JOB', 'Job'),
  BookInfo('PSA', 'Psalms', ['Psalm', 'Ps']), BookInfo('PRO', 'Proverbs'),
  BookInfo('ECC', 'Ecclesiastes'), BookInfo('SOL', 'Song of Solomon', ['Song of Songs', 'Song']),
  BookInfo('ISA', 'Isaiah'), BookInfo('JER', 'Jeremiah'), BookInfo('LAM', 'Lamentations'),
  BookInfo('EZE', 'Ezekiel'), BookInfo('DAN', 'Daniel'), BookInfo('HOS', 'Hosea'),
  BookInfo('JOE', 'Joel'), BookInfo('AMO', 'Amos'), BookInfo('OBA', 'Obadiah'),
  BookInfo('JON', 'Jonah'), BookInfo('MIC', 'Micah'), BookInfo('NAH', 'Nahum'),
  BookInfo('HAB', 'Habakkuk'), BookInfo('ZEP', 'Zephaniah'), BookInfo('HAG', 'Haggai'),
  BookInfo('ZEC', 'Zechariah'), BookInfo('MAL', 'Malachi'),
  BookInfo('MAT', 'Matthew'), BookInfo('MAR', 'Mark'), BookInfo('LUK', 'Luke'),
  BookInfo('JOH', 'John'), BookInfo('ACT', 'Acts'), BookInfo('ROM', 'Romans'),
  BookInfo('1CO', '1 Corinthians'), BookInfo('2CO', '2 Corinthians'),
  BookInfo('GAL', 'Galatians'), BookInfo('EPH', 'Ephesians'), BookInfo('PHI', 'Philippians'),
  BookInfo('COL', 'Colossians'), BookInfo('1TH', '1 Thessalonians'),
  BookInfo('2TH', '2 Thessalonians'), BookInfo('1TI', '1 Timothy'), BookInfo('2TI', '2 Timothy'),
  BookInfo('TIT', 'Titus'), BookInfo('PHM', 'Philemon'), BookInfo('HEB', 'Hebrews'),
  BookInfo('JAM', 'James'), BookInfo('1PE', '1 Peter'), BookInfo('2PE', '2 Peter'),
  BookInfo('1JO', '1 John'), BookInfo('2JO', '2 John'), BookInfo('3JO', '3 John'),
  BookInfo('JUD', 'Jude'), BookInfo('REV', 'Revelation'),
];

class BookInfo {
  const BookInfo(this.code, this.name, [this.aliases = const []]);
  final String code;
  final String name;
  final List<String> aliases;

  bool get isNewTestament => bibleBooks.indexOf(this) >= 39;

  static BookInfo? byCode(String code) {
    for (final b in bibleBooks) {
      if (b.code == code) return b;
    }
    return null;
  }

  static BookInfo? byName(String name) {
    final n = name.trim().toLowerCase();
    for (final b in bibleBooks) {
      if (b.name.toLowerCase() == n || b.aliases.any((a) => a.toLowerCase() == n)) return b;
    }
    return null;
  }
}

/// "Psalm 4:8", "Matthew 11:28-30", "1 John 1:9".
class Reference {
  const Reference(this.book, this.chapter, this.startVerse, [int? endVerse])
      : endVerse = endVerse ?? startVerse;

  final BookInfo book;
  final int chapter;
  final int startVerse;
  final int endVerse;

  static final _pattern = RegExp(r'^\s*(.+?)\s+(\d+):(\d+)(?:\s*[-–]\s*(\d+))?\s*$');

  static Reference parse(String text) {
    final m = _pattern.firstMatch(text);
    if (m == null) throw FormatException('Not a Bible reference', text);
    final book = BookInfo.byName(m.group(1)!);
    if (book == null) throw FormatException('Unknown book', m.group(1));
    final start = int.parse(m.group(3)!);
    final end = m.group(4) == null ? start : int.parse(m.group(4)!);
    if (end < start) throw FormatException('Verse range runs backwards', text);
    return Reference(book, int.parse(m.group(2)!), start, end);
  }

  /// "Psalm 4:8" style label (singular "Psalm" for one psalm).
  String get label {
    final name = book.code == 'PSA' ? 'Psalm' : book.name;
    final verses = startVerse == endVerse ? '$startVerse' : '$startVerse–$endVerse';
    return '$name $chapter:$verses';
  }

  @override
  String toString() => label;
}

class Verse {
  const Verse(this.number, this.text);
  final int number;
  final String text;
}

/// A whole translation held in memory. Loaded from the bundled JSON asset
/// produced by tool/build_bible.py.
class Bible {
  Bible({required this.id, required this.name, required Map<String, List<List<String>>> books})
      : _books = books;

  final String id;
  final String name;
  final Map<String, List<List<String>>> _books;

  factory Bible.fromJson(Map<String, Object?> j) => Bible(
        id: j['id'] as String,
        name: j['name'] as String,
        books: {
          for (final b in j['books'] as List)
            (b as Map)['code'] as String: [
              for (final ch in b['chapters'] as List) [for (final v in ch as List) v as String]
            ]
        },
      );

  bool hasBook(String code) => _books.containsKey(code);

  int chapterCount(String code) => _books[code]?.length ?? 0;

  List<Verse> chapter(String code, int chapter) {
    final chapters = _books[code];
    if (chapters == null || chapter < 1 || chapter > chapters.length) return const [];
    final verses = chapters[chapter - 1];
    return [
      for (var i = 0; i < verses.length; i++)
        if (verses[i].isNotEmpty) Verse(i + 1, verses[i])
    ];
  }

  List<Verse> passage(Reference ref) => chapter(ref.book.code, ref.chapter)
      .where((v) => v.number >= ref.startVerse && v.number <= ref.endVerse)
      .toList();

  /// Joined text of a passage, or null if the reference is not in this Bible.
  String? text(Reference ref) {
    final verses = passage(ref);
    if (verses.isEmpty) return null;
    return verses.map((v) => v.text).join(' ');
  }
}
