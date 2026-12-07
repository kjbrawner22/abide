import '../rules/rule_engine.dart';

/// One thing jotted down: in the inbox until it's sorted, then a todo (with
/// an optional day) until it's done.
///
/// Stored as a Markdown checkbox in the Obsidian Tasks plugin's format, e.g.
/// `- [ ] Call the plumber ➕ 2026-12-05 📅 2026-12-08`. [line] is the line as
/// last read; it is how a jot is found again when the file is changed.
class Jot {
  const Jot({
    required this.text,
    this.created,
    this.due,
    this.doneAt,
    this.inInbox = true,
    this.line = '',
  });

  final String text;
  final DateTime? created;
  final DateTime? due;
  final DateTime? doneAt;

  /// In the inbox (not yet sorted) rather than the todo list.
  final bool inInbox;

  /// The Markdown line this jot was read from ('' for a new one).
  final String line;

  bool get done => doneAt != null;

  /// Due on or before [today] and not done.
  bool dueBy(DateTime today) {
    final d = due;
    if (d == null || done) return false;
    return !_day(d).isAfter(_day(today));
  }

  Jot copyWith({
    String? text,
    DateTime? due,
    bool clearDue = false,
    DateTime? doneAt,
    bool clearDone = false,
    bool? inInbox,
  }) =>
      Jot(
        text: text ?? this.text,
        created: created,
        due: clearDue ? null : (due ?? this.due),
        doneAt: clearDone ? null : (doneAt ?? this.doneAt),
        inInbox: inInbox ?? this.inInbox,
        line: line,
      );

  /// This jot as a Tasks-plugin line.
  String toLine() {
    final b = StringBuffer(done ? '- [x] ' : '- [ ] ')..write(_oneLine(text));
    if (created != null) b.write(' ➕ ${_date(created!)}');
    if (due != null) b.write(' 📅 ${_date(due!)}');
    if (doneAt != null) b.write(' ✅ ${_date(doneAt!)}');
    return b.toString();
  }

  @override
  String toString() => toLine();
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

String _date(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _oneLine(String s) => s.trim().replaceAll(RegExp(r'\s*\n\s*'), ' ');

/// Reads and edits `Abide/Inbox.md` (or the same text kept in Abide):
///
/// ```markdown
/// ## Inbox
/// - [ ] Furnace filters ➕ 2026-12-06
///
/// ## Todo
/// - [ ] Call the plumber ➕ 2026-12-05 📅 2026-12-08
/// ```
///
/// Abide owns the checkbox lines under these two headings. Everything else
/// in the file — other text, other headings, lines it can't read — is left
/// exactly as it is.
class InboxFormat {
  const InboxFormat._();

  static const inboxHeading = '## Inbox';
  static const todoHeading = '## Todo';

  static final _task = RegExp(r'^[-*] \[( |x|X)\] (.*)$');
  static final _field = RegExp(r'\s*(➕|📅|✅)\s*(\d{4})-(\d{2})-(\d{2})');
  static final _heading = RegExp(r'^#{1,6} ');

  /// Parses one checkbox line, or null if it isn't one.
  static Jot? parseLine(String line, {required bool inInbox}) {
    final m = _task.firstMatch(line.trimRight());
    if (m == null) return null;
    DateTime? created, due, doneAt;
    final text = m.group(2)!.replaceAllMapped(_field, (f) {
      final d = DateTime(int.parse(f.group(2)!), int.parse(f.group(3)!), int.parse(f.group(4)!));
      switch (f.group(1)) {
        case '➕':
          created = d;
        case '📅':
          due = d;
        case '✅':
          doneAt = d;
      }
      return '';
    }).trim();
    if (text.isEmpty) return null;
    final checked = m.group(1) != ' ';
    return Jot(
      text: text,
      created: created,
      due: due,
      // Ticked in Obsidian without the Tasks plugin: done, date unknown.
      doneAt: checked ? (doneAt ?? DateTime(1970)) : null,
      inInbox: inInbox,
      line: line.trimRight(),
    );
  }

  /// Every jot in [md], inbox first, in file order.
  static List<Jot> parse(String? md) {
    if (md == null) return const [];
    final inbox = <Jot>[], todo = <Jot>[];
    bool? inInbox; // null: outside both sections
    for (final line in md.split('\n')) {
      final t = line.trimRight();
      if (_heading.hasMatch(t)) {
        inInbox = t == inboxHeading ? true : (t == todoHeading ? false : null);
        continue;
      }
      if (inInbox == null) continue;
      final j = parseLine(t, inInbox: inInbox);
      if (j != null) (inInbox ? inbox : todo).add(j);
    }
    return [...inbox, ...todo];
  }

  /// [md] with [jot] added at the end of its section (creating the file or
  /// the section if needed).
  static String add(String? md, Jot jot) {
    final lines = (md == null || md.trim().isEmpty) ? <String>[] : md.split('\n');
    if (lines.isNotEmpty && lines.last.isEmpty) lines.removeLast();
    _insert(lines, jot.inInbox ? inboxHeading : todoHeading, jot.toLine());
    return '${lines.join('\n')}\n';
  }

  /// [md] with [old] (found by its line) replaced by [updated], or removed if
  /// [updated] is null. A jot moving between inbox and todo moves sections.
  /// Returns null if [old] is no longer in the file (changed elsewhere).
  static String? replace(String md, Jot old, Jot? updated) {
    final lines = md.split('\n');
    if (lines.isNotEmpty && lines.last.isEmpty) lines.removeLast();
    final at = _find(lines, old);
    if (at < 0) return null;
    if (updated == null) {
      lines.removeAt(at);
    } else if (updated.inInbox == old.inInbox) {
      lines[at] = updated.toLine();
    } else {
      lines.removeAt(at);
      _insert(lines, updated.inInbox ? inboxHeading : todoHeading, updated.toLine());
    }
    return '${lines.join('\n')}\n';
  }

  /// [md] with every jot of [from] added (moving Abide's own inbox into a
  /// vault). Lines already there aren't added twice.
  static String merge(String? md, String from) {
    var out = md ?? '';
    final have = parse(md).map((j) => j.toLine()).toSet();
    for (final j in parse(from)) {
      if (!have.contains(j.toLine())) out = add(out, j);
    }
    return out;
  }

  /// The line index of [jot] within its section, or -1.
  static int _find(List<String> lines, Jot jot) {
    final heading = jot.inInbox ? inboxHeading : todoHeading;
    var inSection = false;
    for (var i = 0; i < lines.length; i++) {
      final t = lines[i].trimRight();
      if (_heading.hasMatch(t)) {
        inSection = t == heading;
        continue;
      }
      if (inSection && t == jot.line) return i;
    }
    return -1;
  }

  /// Inserts [entry] after the last non-blank line of [heading]'s section.
  /// A missing Inbox section goes before Todo; a missing Todo goes last.
  static void _insert(List<String> lines, String heading, String entry) {
    var start = lines.indexWhere((l) => l.trimRight() == heading);
    if (start < 0) {
      final todo = lines.indexWhere((l) => l.trimRight() == todoHeading);
      if (heading == inboxHeading && todo >= 0) {
        lines.insertAll(todo, [heading, entry, '']);
      } else {
        while (lines.isNotEmpty && lines.last.trim().isEmpty) {
          lines.removeLast();
        }
        lines.addAll([if (lines.isNotEmpty) '', heading, entry]);
      }
      return;
    }
    var end = lines.length;
    for (var i = start + 1; i < lines.length; i++) {
      if (_heading.hasMatch(lines[i])) {
        end = i;
        break;
      }
    }
    var insertAt = end;
    while (insertAt > start + 1 && lines[insertAt - 1].trim().isEmpty) {
      insertAt--;
    }
    lines.insert(insertAt, entry);
  }
}

/// When the inbox review shows on the home screen: on these weekdays at this
/// time, never as a notification.
class ReviewSchedule {
  const ReviewSchedule({
    this.weekdays = const {1, 2, 3, 4, 5, 6, 7},
    this.minute = 7 * 60 + 30,
    this.enabled = true,
  });

  /// Offered the first time: every day at 7:30 AM.
  static const suggested = ReviewSchedule();

  /// DateTime.monday (1) … DateTime.sunday (7).
  final Set<int> weekdays;

  /// Minutes after midnight.
  final int minute;
  final bool enabled;

  DateTime _at(DateTime day) => DateTime(day.year, day.month, day.day, minute ~/ 60, minute % 60);

  /// The latest scheduled time at or before [now], within the last 8 days.
  DateTime? previous(DateTime now) {
    if (!enabled || weekdays.isEmpty) return null;
    for (var i = 0; i <= 8; i++) {
      final t = _at(DateTime(now.year, now.month, now.day - i));
      if (weekdays.contains(t.weekday) && !t.isAfter(now)) return t;
    }
    return null;
  }

  /// The first scheduled time after [now].
  DateTime? next(DateTime now) {
    if (!enabled || weekdays.isEmpty) return null;
    for (var i = 0; i <= 8; i++) {
      final t = _at(DateTime(now.year, now.month, now.day + i));
      if (weekdays.contains(t.weekday) && t.isAfter(now)) return t;
    }
    return null;
  }

  ReviewSchedule copyWith({Set<int>? weekdays, int? minute, bool? enabled}) => ReviewSchedule(
        weekdays: weekdays ?? this.weekdays,
        minute: minute ?? this.minute,
        enabled: enabled ?? this.enabled,
      );

  Map<String, Object?> toJson() =>
      {'weekdays': (weekdays.toList()..sort()), 'minute': minute, 'enabled': enabled};

  static ReviewSchedule? fromJson(Object? j) {
    if (j is! Map) return null;
    return ReviewSchedule(
      weekdays: {for (final d in j['weekdays'] as List? ?? const []) d as int},
      minute: j['minute'] as int? ?? suggested.minute,
      enabled: j['enabled'] as bool? ?? true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ReviewSchedule &&
      other.minute == minute &&
      other.enabled == enabled &&
      other.weekdays.length == weekdays.length &&
      other.weekdays.containsAll(weekdays);

  @override
  int get hashCode => Object.hash(minute, enabled, Object.hashAllUnordered(weekdays));
}

extension InboxRules on RuleEngine {
  /// When a review scheduled for [at] actually shows: then, or when the quiet
  /// windows in force at that moment have all ended (followed through
  /// back-to-back windows). Null if a window in force has no end.
  DateTime? reviewShowsAt(Policy policy, DateTime at) {
    var t = at;
    for (var i = 0; i < 14; i++) {
      final active = activeWindows(policy, t);
      if (active.isEmpty) return t;
      DateTime? until;
      for (final w in active) {
        final end = activeUntil(policy, w, t);
        if (end == null) return null;
        if (until == null || end.isAfter(until)) until = end;
      }
      if (!until!.isAfter(t)) return t;
      t = until;
    }
    return t;
  }

  /// Whether the review card shows now: a scheduled time has passed since the
  /// last review (or "Not now"), something is waiting, and no quiet window is
  /// in force.
  bool reviewDue({
    required Policy policy,
    required ReviewSchedule schedule,
    required DateTime now,
    required DateTime? lastReviewAt,
    required List<Jot> jots,
  }) {
    final waiting = jots.any((j) => !j.done && (j.inInbox || j.dueBy(now)));
    if (!waiting) return false;
    final prev = schedule.previous(now);
    if (prev == null) return false;
    if (lastReviewAt != null && !lastReviewAt.isBefore(prev)) return false;
    return activeWindows(policy, now).isEmpty;
  }
}
