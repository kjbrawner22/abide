import 'package:abide_core/abide_core.dart';
import 'package:test/test.dart';

// 2026-12-07 is a Monday.
DateTime mon(int h, [int m = 0]) => DateTime(2026, 12, 7, h, m);

const engine = RuleEngine();
const youtube = AppRef(id: 'yt', category: AppCategory.video);
const chrome = AppRef(id: 'chrome', category: AppCategory.browser);
const slack = AppRef(id: 'slack', category: AppCategory.social);
const docs = AppRef(id: 'docs', category: AppCategory.other);
const solitaire = AppRef(id: 'solitaire', category: AppCategory.other);
const dialer = AppRef(id: 'dialer', category: AppCategory.essential, isEmergency: true);
const maps = AppRef(id: 'maps', category: AppCategory.essential);

QuietWindow work({bool scheduled = false, bool allowOnly = false}) => defaultWorkWindow().copyWith(
      scheduled: scheduled,
      allowOnly: allowOnly,
      allowedAppIds: {'slack', 'docs'},
      blockedAppIds: {'solitaire', 'maps'},
    );

Session session({int from = 9, int to = 11, String intention = 'Quarterly report'}) =>
    Session(windowId: 'work', startedAt: mon(from), endsAt: mon(to), intention: intention);

bool allowed(AppRef app, Policy p, DateTime now) => engine.decide(app: app, policy: p, now: now).allowed;

void main() {
  group('manual work sessions', () {
    test('a manual-only window does nothing until started', () {
      final p = Policy(windows: [work()]);
      expect(engine.activeWindows(p, mon(10)), isEmpty);
      expect(allowed(youtube, p, mon(10)), isTrue);
    });

    test('a session puts it in force until it ends', () {
      final p = Policy(windows: [work()], sessions: [session()]);
      expect(allowed(youtube, p, mon(10)), isFalse);
      expect(engine.activeUntil(p, p.windows.single, mon(10)), mon(11));
      expect(allowed(youtube, p, mon(11)), isTrue, reason: 'ended');
      expect(allowed(youtube, p, mon(8, 59)), isTrue, reason: 'not started');
    });

    test('a disabled window ignores its session', () {
      final p = Policy(windows: [work().copyWith(enabled: false)], sessions: [session()]);
      expect(allowed(youtube, p, mon(10)), isTrue);
    });

    test('activeUntil takes the later of schedule and session', () {
      final scheduled = work(scheduled: true); // weekdays 9–5
      final p = Policy(windows: [scheduled], sessions: [session(from: 16, to: 18)]);
      expect(engine.activeUntil(p, scheduled, mon(16, 30)), mon(18));
      expect(engine.activeUntil(p, scheduled, mon(10)), mon(17));
      expect(allowed(youtube, p, mon(17, 30)), isFalse, reason: 'session runs past schedule');
    });

    test('primary window: work outranks night', () {
      final night = defaultWindows().firstWhere((w) => w.kind == WindowKind.night);
      final p = Policy(windows: [night, work()], sessions: [session(from: 21, to: 23)]);
      expect(engine.primaryWindow(p, mon(22))!.kind, WindowKind.work);
    });
  });

  group('per-app lists', () {
    final p = Policy(windows: [work()], sessions: [session()]);

    test('blocklist pauses an app its category would not', () {
      expect(allowed(solitaire, p, mon(10)), isFalse);
      expect(allowed(docs, p, mon(10)), isTrue, reason: '"other" is not a work category');
    });

    test('allowlist lets through an app its category would pause', () {
      expect(allowed(slack, p, mon(10)), isTrue);
    });

    test('browsers stay usable during work by default', () {
      expect(allowed(chrome, p, mon(10)), isTrue);
    });

    test('essentials win over the blocklist; emergency always', () {
      expect(allowed(maps, p, mon(10)), isTrue);
      expect(allowed(dialer, p, mon(10)), isTrue);
    });

    test('only-allow mode pauses everything not on the allowlist', () {
      final strict = Policy(windows: [work(allowOnly: true)], sessions: [session()]);
      expect(allowed(chrome, strict, mon(10)), isFalse);
      expect(allowed(slack, strict, mon(10)), isTrue);
      expect(allowed(docs, strict, mon(10)), isTrue);
      expect(allowed(maps, strict, mon(10)), isTrue);
      expect(allowed(youtube, strict, mon(10)), isFalse);
    });

    test('lists are per window: night watch ignores the work allowlist', () {
      final night = defaultWindows().firstWhere((w) => w.kind == WindowKind.night);
      final both = Policy(windows: [night, work()], sessions: [session(from: 21, to: 23)]);
      final d = engine.decide(app: slack, policy: both, now: mon(22));
      expect(d.allowed, isFalse);
      expect(d.window!.id, 'night-watch');
    });
  });

  group('state', () {
    test('start, replace and end a session', () {
      var s = AbideState.initial();
      s = s.startSession(session());
      s = s.startSession(session(from: 10, to: 12, intention: 'Emails'));
      expect(s.policy.sessions.single.intention, 'Emails');
      s = s.endSession('work');
      expect(s.policy.sessions, isEmpty);
    });

    test('removing a window removes its sessions', () {
      final s = AbideState.initial().startSession(session()).removeWindow('work');
      expect(s.policy.sessions, isEmpty);
    });

    test('JSON round trip keeps lists, flags and sessions', () {
      final s = AbideState.initial().upsertWindow(work(allowOnly: true)).startSession(session());
      final back = AbideState.fromJson(s.toJson());
      final w = back.windows.firstWhere((w) => w.id == 'work');
      expect(w.allowedAppIds, {'slack', 'docs'});
      expect(w.blockedAppIds, {'solitaire', 'maps'});
      expect(w.allowOnly, isTrue);
      expect(w.scheduled, isFalse);
      expect(back.policy.sessions.single.intention, 'Quarterly report');
    });

    test('older saved state gains a Work window', () {
      final old = AbideState.initial().removeWindow('work').toJson();
      final back = AbideState.fromJson(old);
      expect(back.windows.where((w) => w.kind == WindowKind.work), hasLength(1));
    });
  });

  group('pause', () {
    test('work pauses ask about the work', () {
      final f = PauseFlow(appId: 'yt', window: work(), startedAt: mon(10));
      expect(PauseFlow.workQuestions, contains(f.question));
    });

    test('work passages come from the work list and change through the day', () {
      const r = DailyRhythm();
      final a = r.pausePassage(mon(10), work());
      final b = r.pausePassage(mon(11), work());
      expect(Passages.work, containsAll([a, b]));
      expect(a, isNot(b));
    });
  });

  group('WorkLength', () {
    test('until a time later today', () {
      const l = WorkLength.until(15 * 60 + 30);
      expect(l.endFrom(mon(10)), mon(15, 30));
      expect(l.endsTomorrow(mon(10)), isFalse);
    });

    test('a time already past means tomorrow', () {
      const l = WorkLength.until(2 * 60);
      expect(l.endFrom(mon(22)), DateTime(2026, 12, 8, 2));
      expect(l.endsTomorrow(mon(22)), isTrue);
      expect(const WorkLength.until(10 * 60).endFrom(mon(10)), DateTime(2026, 12, 8, 10),
          reason: 'exactly now is not "later"');
    });

    test('a fixed length', () {
      expect(const WorkLength.lasting(90).endFrom(mon(10)), mon(11, 30));
    });

    test('remembered across saves; bad data is ignored', () {
      final s = AbideState.initial().copyWith(lastWorkLength: const WorkLength.until(15 * 60 + 30));
      expect(AbideState.fromJson(s.toJson()).lastWorkLength, const WorkLength.until(930));
      final j = AbideState.initial().toJson()..['lastWorkLength'] = {'until': 9999};
      expect(AbideState.fromJson(j).lastWorkLength, isNull);
      expect(AbideState.fromJson(AbideState.initial().toJson()).lastWorkLength, isNull);
    });
  });
}
