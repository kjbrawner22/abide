import '../journal/journal.dart';
import '../people/people.dart';
import 'frontmatter.dart';

/// A connected Obsidian vault: where it is and how its notes are laid out.
class VaultConfig {
  const VaultConfig({required this.uri, required this.name, this.layout = const VaultLayout()});

  /// Platform handle to the folder (Android tree URI / iOS bookmark).
  final String uri;

  /// The vault's name, as Obsidian links use it (its folder name).
  final String name;
  final VaultLayout layout;

  Map<String, Object?> toJson() => {
        'uri': uri,
        'name': name,
        'abideFolder': layout.abideFolder,
        'dailyFolder': layout.dailyFolder,
        'dailyFormat': layout.dailyFormat,
      };

  static VaultConfig? fromJson(Object? j) {
    if (j is! Map) return null;
    final uri = j['uri'];
    final name = j['name'];
    if (uri is! String || name is! String) return null;
    return VaultConfig(
      uri: uri,
      name: name,
      layout: VaultLayout(
        abideFolder: j['abideFolder'] as String? ?? 'Abide',
        dailyFolder: j['dailyFolder'] as String? ?? '',
        dailyFormat: j['dailyFormat'] as String? ?? 'YYYY-MM-DD',
      ),
    );
  }
}

/// Where Abide keeps its notes inside a vault, and how daily notes are named.
class VaultLayout {
  const VaultLayout({
    this.abideFolder = 'Abide',
    this.dailyFolder = '',
    this.dailyFormat = 'YYYY-MM-DD',
  });

  /// Abide's own folder (prayers, the Bases view).
  final String abideFolder;

  /// From the vault's `.obsidian/daily-notes.json` (`folder`, `format`).
  final String dailyFolder;
  final String dailyFormat;

  String get prayersFolder => _join(abideFolder, 'Prayers');

  /// Committed Scripture studies, one note each.
  String get studyFolder => _join(abideFolder, 'Study');
  /// Jots and todos (Tasks plugin format).
  String get inboxFile => _join(abideFolder, 'Inbox.md');
  String get prayerListBase => _join(abideFolder, 'Prayer list.base');

  String dailyNotePath(DateTime day) => _join(dailyFolder, '${MomentFormat.format(day, dailyFormat)}.md');

  /// Reads the Daily notes core plugin's settings (missing → defaults).
  static VaultLayout fromDailyNotesJson(String? json, {String abideFolder = 'Abide'}) {
    String? field(String name) {
      if (json == null) return null;
      final m = RegExp('"$name"\\s*:\\s*"((?:[^"\\\\]|\\\\.)*)"').firstMatch(json);
      return m?.group(1)?.replaceAll(r'\"', '"');
    }

    final folder = (field('folder') ?? '').replaceAll(RegExp(r'^/+|/+$'), '');
    final format = field('format');
    return VaultLayout(
      abideFolder: abideFolder,
      dailyFolder: folder,
      dailyFormat: (format == null || format.trim().isEmpty) ? 'YYYY-MM-DD' : format,
    );
  }

  static String _join(String a, String b) => a.isEmpty ? b : '$a/$b';
}

/// The subset of Moment.js date tokens Obsidian's daily notes use.
class MomentFormat {
  const MomentFormat._();

  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
    'September', 'October', 'November', 'December'
  ];
  static const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

  static String format(DateTime d, String pattern) {
    // Longest first: "Do" before "D", "dddd" before "ddd".
    final tokens = RegExp(r'\[[^\]]*\]|YYYY|YY|MMMM|MMM|MM|M|Do|DD|D|dddd|ddd');
    String two(int n) => n.toString().padLeft(2, '0');
    String ordinal(int n) {
      if (n % 100 >= 11 && n % 100 <= 13) return '${n}th';
      return '$n${['th', 'st', 'nd', 'rd'][n % 10 < 4 ? n % 10 : 0]}';
    }

    return pattern.replaceAllMapped(tokens, (m) {
      final t = m.group(0)!;
      if (t.startsWith('[')) return t.substring(1, t.length - 1);
      return switch (t) {
        'YYYY' => '${d.year}',
        'YY' => two(d.year % 100),
        'MMMM' => _months[d.month - 1],
        'MMM' => _months[d.month - 1].substring(0, 3),
        'MM' => two(d.month),
        'M' => '${d.month}',
        'DD' => two(d.day),
        'D' => '${d.day}',
        'Do' => ordinal(d.day),
        'dddd' => _days[d.weekday - 1],
        'ddd' => _days[d.weekday - 1].substring(0, 3),
        _ => t,
      };
    });
  }
}

/// A prayer as an Obsidian note in `Abide/Prayers/`.
class PrayerNotes {
  const PrayerNotes._();

  static String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// A new prayer note.
  static String create(JournalEntry e, {Person? person}) {
    final lines = [
      '---',
      'type: prayer',
      'created: ${_date(e.createdAt)}',
      'answered:${e.answeredAt == null ? '' : ' ${_date(e.answeredAt!)}'}',
      if (person != null) 'person: ${Frontmatter.quote('[[${person.name}]]')}',
      'tags: [prayer]',
      '---',
      e.text.trim(),
      '',
    ];
    return lines.join('\n');
  }

  /// Whether a note is one of Abide's prayers.
  static bool isPrayer(String md) => Frontmatter.read(md)['type'] == 'prayer';

  /// Reads a prayer note into a journal entry; [id] is its vault path.
  static JournalEntry? parse(String id, String md, {List<Person> people = const []}) {
    final p = Frontmatter.read(md);
    if (p['type'] != 'prayer') return null;
    final created = DateTime.tryParse(p['created'] ?? '') ?? DateTime(1970);
    final answered = DateTime.tryParse(p['answered'] ?? '');
    final link = RegExp(r'^\[\[([^\]|#]+)').firstMatch(p['person'] ?? '')?.group(1);
    String? personId;
    for (final person in people) {
      if (link != null && person.name == link) personId = person.id;
    }
    final body = Frontmatter.body(md).trim();
    return JournalEntry(
      id: id,
      kind: EntryKind.prayer,
      text: body.isEmpty ? id.split('/').last.replaceFirst(RegExp(r'\.md$'), '') : body,
      createdAt: created,
      answeredAt: answered,
      personId: personId,
    );
  }

  /// Marks answered (or not) by changing only the `answered` property.
  static String setAnswered(String md, DateTime? when) =>
      Frontmatter.set(md, 'answered', when == null ? null : _date(when));

  /// A safe, readable file name from the prayer's first line, unique among
  /// [taken] (case-insensitive). Without the folder.
  static String fileName(String text, Set<String> taken) {
    var base = text.trim().split('\n').first;
    base = base.replaceAll(RegExp(r'[\\/:*?"<>|#^\[\]]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (base.length > 60) base = base.substring(0, 60).trimRight();
    if (base.isEmpty || base.startsWith('.')) base = 'Prayer';
    final lower = {for (final t in taken) t.toLowerCase()};
    var name = '$base.md';
    for (var i = 2; lower.contains(name.toLowerCase()); i++) {
      name = '$base $i.md';
    }
    return name;
  }

  /// A Bases view of the prayers: still praying, and answered.
  static String baseFile(String prayersFolder) => '''
filters:
  and:
    - file.inFolder("$prayersFolder")
    - type == "prayer"
views:
  - type: table
    name: Still praying
    filters:
      and:
        - answered.isEmpty()
    order:
      - file.name
      - person
      - created
  - type: table
    name: Answered
    filters:
      and:
        - "!answered.isEmpty()"
    order:
      - file.name
      - person
      - answered
''';
}

/// One line Abide wrote in a daily note.
class DailyEntry {
  const DailyEntry({required this.time, required this.text});
  final String time; // "09:15"
  final String text;
}

/// Abide's section in a daily note:
///
///   ## Abide
///
///   - 09:15 — Grateful for a quiet morning. [[Mom]] seemed brighter.
class DailyNotes {
  const DailyNotes._();

  static const heading = '## Abide';
  static final _bullet = RegExp(r'^- (\d{1,2}:\d{2}) — (.*)$');

  static String line(DateTime at, String text) =>
      '- ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')} — ${text.trim().replaceAll('\n', ' ')}';

  /// [existing] with one entry appended to the Abide section, creating the
  /// note or the section if needed. Nothing else in the note changes.
  static String append(String? existing, DateTime at, String text) {
    final entry = line(at, text);
    if (existing == null || existing.trim().isEmpty) return '$heading\n\n$entry\n';
    final lines = existing.split('\n');
    final start = lines.indexWhere((l) => l.trimRight() == heading);
    if (start < 0) {
      final sep = existing.endsWith('\n') ? '' : '\n';
      return '$existing$sep\n$heading\n\n$entry\n';
    }
    // End of the section: the next heading of the same or higher level.
    var end = lines.length;
    for (var i = start + 1; i < lines.length; i++) {
      if (RegExp(r'^#{1,2} ').hasMatch(lines[i])) {
        end = i;
        break;
      }
    }
    // Insert after the section's last non-blank line.
    var insertAt = end;
    while (insertAt > start + 1 && lines[insertAt - 1].trim().isEmpty) {
      insertAt--;
    }
    final blankBefore = insertAt == start + 1; // heading with nothing under it yet
    lines.insertAll(insertAt, [if (blankBefore) '', entry]);
    var out = lines.join('\n');
    if (!out.endsWith('\n')) out += '\n';
    return out;
  }

  /// The entries in a daily note's Abide section.
  static List<DailyEntry> entries(String md) {
    final lines = md.split('\n');
    final start = lines.indexWhere((l) => l.trimRight() == heading);
    if (start < 0) return const [];
    final out = <DailyEntry>[];
    for (var i = start + 1; i < lines.length; i++) {
      if (RegExp(r'^#{1,2} ').hasMatch(lines[i])) break;
      final m = _bullet.firstMatch(lines[i].trimRight());
      if (m != null) out.add(DailyEntry(time: m.group(1)!, text: m.group(2)!));
    }
    return out;
  }
}

/// Turns names from the People list into `[[Name]]` links (whole words, not
/// already inside a link).
String linkPeople(String text, List<Person> people) {
  var out = text;
  final names = [for (final p in people) p.name.trim()]..sort((a, b) => b.length.compareTo(a.length));
  for (final name in names) {
    if (name.isEmpty) continue;
    final re = RegExp('(?<!\\[\\[)(?<![\\w])${RegExp.escape(name)}(?![\\w])(?!\\]\\])');
    out = out.replaceAll(re, '[[$name]]');
  }
  return out;
}
