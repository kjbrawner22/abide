import 'package:abide_core/abide_core.dart';
import 'package:test/test.dart';

void main() {
  final dec6 = DateTime(2026, 12, 6);

  group('InboxFormat', () {
    test('a first jot creates the file', () {
      final md = InboxFormat.add(null, Jot(text: 'Furnace filters', created: dec6));
      expect(md, '## Inbox\n- [ ] Furnace filters ➕ 2026-12-06\n');
    });

    test('jots go at the end of their section; Inbox stays above Todo', () {
      var md = InboxFormat.add(null, Jot(text: 'Call the plumber', created: dec6, inInbox: false));
      md = InboxFormat.add(md, Jot(text: 'Filters', created: dec6));
      md = InboxFormat.add(md, Jot(text: 'Email elders', created: dec6));
      expect(md, '''## Inbox
- [ ] Filters ➕ 2026-12-06
- [ ] Email elders ➕ 2026-12-06

## Todo
- [ ] Call the plumber ➕ 2026-12-06
''');
    });

    test('reads Tasks fields in any order, and lines ticked without them', () {
      final jots = InboxFormat.parse('''## Todo
- [ ] Plumber 📅 2026-12-08 ➕ 2026-12-05
- [x] Library books ✅ 2026-12-06
- [x] Ticked by hand
''');
      expect(jots[0].text, 'Plumber');
      expect(jots[0].due, DateTime(2026, 12, 8));
      expect(jots[0].created, DateTime(2026, 12, 5));
      expect(jots[0].inInbox, isFalse);
      expect(jots[1].doneAt, dec6);
      expect(jots[2].done, isTrue);
    });

    test('leaves everything else in the file alone', () {
      const md = '''---
cssclasses: [wide]
---
Notes to self.

## Inbox
- [ ] Filters ➕ 2026-12-06
Not a task, keep me.

## Someday
- [ ] Not Abide's

## Todo
- [ ] Plumber
''';
      final jots = InboxFormat.parse(md);
      expect(jots.map((j) => j.text), ['Filters', 'Plumber']);
      final filters = jots.first;
      final moved = InboxFormat.replace(md, filters, filters.copyWith(inInbox: false, due: DateTime(2026, 12, 9)))!;
      expect(moved, '''---
cssclasses: [wide]
---
Notes to self.

## Inbox
Not a task, keep me.

## Someday
- [ ] Not Abide's

## Todo
- [ ] Plumber
- [ ] Filters ➕ 2026-12-06 📅 2026-12-09
''');
    });

    test('done, edit and drop in place; a line changed elsewhere is not found', () {
      var md = InboxFormat.add(null, Jot(text: 'A', created: dec6, inInbox: false));
      md = InboxFormat.add(md, Jot(text: 'B', created: dec6, inInbox: false));
      final a = InboxFormat.parse(md).first;
      md = InboxFormat.replace(md, a, a.copyWith(doneAt: dec6))!;
      expect(md, '## Todo\n- [x] A ➕ 2026-12-06 ✅ 2026-12-06\n- [ ] B ➕ 2026-12-06\n');
      final b = InboxFormat.parse(md).last;
      expect(InboxFormat.replace(md, b, null), '## Todo\n- [x] A ➕ 2026-12-06 ✅ 2026-12-06\n');
      expect(InboxFormat.replace(md.replaceFirst('- [ ] B', '- [ ] B edited'), b, null), isNull);
    });

    test('merging Abide\'s own inbox into a vault file skips duplicates', () {
      final local = InboxFormat.add(null, Jot(text: 'Filters', created: dec6));
      final vault = InboxFormat.add('# My inbox\n', Jot(text: 'Filters', created: dec6));
      expect(InboxFormat.merge(vault, local), vault);
      expect(InboxFormat.merge(null, local), local);
    });

    test('jots are one line', () {
      expect(Jot(text: '  two\n lines ').toLine(), '- [ ] two lines');
    });
  });

  group('ReviewSchedule', () {
    const daily = ReviewSchedule.suggested; // every day 7:30
    final weekly = const ReviewSchedule(weekdays: {DateTime.wednesday}, minute: 19 * 60);

    test('previous and next', () {
      final sun = DateTime(2026, 12, 6, 8); // a Sunday
      expect(daily.previous(sun), DateTime(2026, 12, 6, 7, 30));
      expect(daily.next(sun), DateTime(2026, 12, 7, 7, 30));
      expect(weekly.previous(sun), DateTime(2026, 12, 2, 19));
      expect(weekly.next(sun), DateTime(2026, 12, 9, 19));
      expect(daily.copyWith(enabled: false).next(sun), isNull);
    });

    test('JSON round trip', () {
      expect(ReviewSchedule.fromJson(weekly.toJson()), weekly);
      expect(ReviewSchedule.fromJson(null), isNull);
    });
  });

  group('the review card', () {
    const engine = RuleEngine();
    final policy = Policy(windows: defaultWindows()); // Night Watch 21–7, Sabbath Sundays
    final todo = Jot(text: 'Filters', created: DateTime(2026, 12, 7));

    bool due(DateTime now, {DateTime? last, List<Jot>? jots, ReviewSchedule s = ReviewSchedule.suggested}) =>
        engine.reviewDue(policy: policy, schedule: s, now: now, lastReviewAt: last, jots: jots ?? [todo]);

    test('shows after the scheduled time until reviewed', () {
      final mon = DateTime(2026, 12, 7, 7, 31);
      expect(due(mon), isTrue);
      expect(due(DateTime(2026, 12, 7, 7, 29), last: DateTime(2026, 12, 6, 12)), isFalse, reason: 'Sunday 7:30 was already reviewed');
      expect(due(mon, last: DateTime(2026, 12, 7, 7, 30)), isFalse);
      expect(due(mon.add(const Duration(days: 1)), last: DateTime(2026, 12, 7, 7, 30)), isTrue);
    });

    test('nothing waiting: no card; a todo due today counts', () {
      final mon = DateTime(2026, 12, 7, 9);
      expect(due(mon, jots: []), isFalse);
      expect(due(mon, jots: [todo.copyWith(inInbox: false)]), isFalse);
      expect(due(mon, jots: [todo.copyWith(inInbox: false, due: DateTime(2026, 12, 7))]), isTrue);
      expect(due(mon, jots: [todo.copyWith(doneAt: mon)]), isFalse);
    });

    test('waits out quiet windows', () {
      final nineAtNight = const ReviewSchedule(minute: 21 * 60 + 30);
      expect(due(DateTime(2026, 12, 7, 22), s: nineAtNight), isFalse, reason: 'Night Watch');
      expect(due(DateTime(2026, 12, 8, 7, 1), s: nineAtNight), isTrue);
      // Sunday's 7:30 falls in Sabbath, which runs into Night Watch: Monday 7:00.
      expect(engine.reviewShowsAt(policy, DateTime(2026, 12, 6, 7, 30)), DateTime(2026, 12, 7, 7));
      expect(engine.reviewShowsAt(policy, DateTime(2026, 12, 7, 7, 30)), DateTime(2026, 12, 7, 7, 30));
    });
  });

  test('AbideState keeps the inbox, schedule and last review', () {
    final s = AbideState.initial().copyWith(
      inbox: '## Inbox\n- [ ] A\n',
      reviewSchedule: const ReviewSchedule(weekdays: {7}),
      lastReviewAt: DateTime(2026, 12, 6, 8),
    );
    final back = AbideState.fromJson(s.toJson());
    expect(back.inbox, s.inbox);
    expect(back.reviewSchedule, s.reviewSchedule);
    expect(back.lastReviewAt, s.lastReviewAt);
  });
}
