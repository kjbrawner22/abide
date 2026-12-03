import 'package:abide_core/abide_core.dart';
import 'package:test/test.dart';

DateTime mon(int h, [int m = 0]) => DateTime(2026, 12, 7, h, m);
DateTime sun(int h, [int m = 0]) => DateTime(2026, 12, 6, h, m);

const engine = RuleEngine();
const insta = AppRef(id: 'insta', category: AppCategory.social);
const whatsapp = AppRef(id: 'whatsapp', category: AppCategory.social);
const messages = AppRef(id: 'messages', category: AppCategory.essential);
const slack = AppRef(id: 'slack', category: AppCategory.social);
const people = [
  Person(id: '1', name: 'Mom', phone: '(555) 010-1234'),
  Person(id: '2', name: 'Sam Rivera', phone: '+1 555 010 9999'),
];

final night = defaultWindows().firstWhere((w) => w.id == 'night-watch');
final work = defaultWorkWindow().copyWith(allowedAppIds: {'slack'});

NotificationVerdict verdict(AppRef app, Policy p, DateTime now, {Sender? sender, List<AppPass> passes = const []}) =>
    engine.notificationDecision(app: app, policy: p, now: now, people: people, sender: sender, passes: passes);

void main() {
  final p = Policy(windows: [night, work]);

  test('outside any window everything is delivered', () {
    expect(verdict(insta, p, mon(12)).decision, NotificationDecision.deliver);
  });

  test('paused app during a holding window is held until the window ends', () {
    final v = verdict(insta, p, mon(22));
    expect(v.decision, NotificationDecision.hold);
    expect(v.window!.id, 'night-watch');
    expect(v.holdUntil, DateTime(2026, 12, 8, 7));
  });

  test('essential and allowed apps are delivered', () {
    expect(verdict(messages, p, mon(22)).decision, NotificationDecision.deliver);
    final working = Policy(windows: [night, work], sessions: [
      Session(windowId: 'work', startedAt: mon(9), endsAt: mon(11)),
    ]);
    expect(verdict(slack, working, mon(10)).decision, NotificationDecision.deliver);
    expect(verdict(insta, working, mon(10)).decision, NotificationDecision.hold);
  });

  test('a Continue pass lets its notifications through too', () {
    final pass = AppPass(appId: 'insta', expiresAt: mon(22, 15));
    expect(verdict(insta, p, mon(22, 5), passes: [pass]).decision, NotificationDecision.deliver);
  });

  test('a window that does not hold notifications delivers them', () {
    final open = Policy(windows: [night.copyWith(holdNotifications: false)]);
    expect(verdict(insta, open, mon(22)).decision, NotificationDecision.deliver);
  });

  group('People break through', () {
    test('by name, ignoring case and spacing', () {
      expect(verdict(whatsapp, p, mon(22), sender: const Sender(name: 'mom')).decision,
          NotificationDecision.breakThrough);
      expect(verdict(whatsapp, p, mon(22), sender: const Sender(name: ' Sam  Rivera ')).decision,
          NotificationDecision.breakThrough);
    });

    test('by phone number in any format', () {
      expect(verdict(whatsapp, p, mon(22), sender: const Sender(phone: '+15550101234')).decision,
          NotificationDecision.breakThrough);
    });

    test('strangers and partial names are held', () {
      expect(verdict(whatsapp, p, mon(22), sender: const Sender(name: 'Sam')).decision,
          NotificationDecision.hold);
      expect(verdict(whatsapp, p, mon(22), sender: const Sender(name: 'Pat', phone: '123')).decision,
          NotificationDecision.hold);
    });
  });

  test('held until the last overlapping holding window ends', () {
    // Work session 20:00–23:30 overlaps Night Watch (until 07:00 next day).
    final both = Policy(windows: [night, work], sessions: [
      Session(windowId: 'work', startedAt: mon(20), endsAt: mon(23, 30)),
    ]);
    expect(verdict(insta, both, mon(22)).holdUntil, DateTime(2026, 12, 8, 7));
  });

  test('quiet mode follows holding windows', () {
    expect(engine.holdingWindows(p, mon(22)).map((w) => w.id), ['night-watch']);
    expect(engine.holdingWindows(p, mon(12)), isEmpty);
  });

  group('peeks', () {
    test('occurrence keys differ per night and per session', () {
      final a = engine.occurrenceKey(p, night, mon(22))!;
      final b = engine.occurrenceKey(p, night, DateTime(2026, 12, 8, 3))!;
      final c = engine.occurrenceKey(p, night, DateTime(2026, 12, 8, 22))!;
      expect(a, b, reason: 'same night, after midnight');
      expect(a, isNot(c));
      final s1 = Policy(windows: [work], sessions: [Session(windowId: 'work', startedAt: mon(9), endsAt: mon(11))]);
      expect(engine.occurrenceKey(s1, work, mon(10)), 'work@${mon(9).toIso8601String()}');
      expect(engine.occurrenceKey(p, night, mon(12)), isNull);
    });

    test('counted per occurrence, persisted, and pruned', () {
      var s = AbideState.initial();
      s = s.usePeek('night@1').usePeek('night@1').usePeek('night@2');
      expect(s.peeksUsedFor('night@1'), 2);
      expect(AbideState.fromJson(s.toJson()).peeksUsedFor('night@1'), 2);
      for (var i = 0; i < 40; i++) {
        s = s.usePeek('w@$i');
      }
      expect(s.peeksUsed.length, lessThanOrEqualTo(30));
      expect(s.peeksUsedFor('w@39'), 1);
    });

    test('defaults: 3 peeks, firm morning prayer 1; peeks are bounded', () {
      expect(night.peeks, 3);
      expect(defaultWindows().firstWhere((w) => w.id == 'morning-prayer').peeks, 1);
      expect(() => night.copyWith(peeks: 6), throwsRangeError);
      expect(QuietWindow.fromJson(night.toJson()..['peeks'] = 99).peeks, QuietWindow.maxPeeks);
    });
  });

  group('messaging apps', () {
    const signal = AppRef(id: 'signal', category: AppCategory.messaging);

    test('open freely in every default window', () {
      final all = Policy(windows: defaultWindows());
      expect(engine.decide(app: signal, policy: all, now: mon(22)).allowed, isTrue);
      expect(engine.decide(app: signal, policy: all, now: sun(14)).allowed, isTrue);
    });

    test('only People notify during a window; others wait until it ends', () {
      expect(verdict(signal, p, mon(22), sender: const Sender(name: 'Mom')).decision,
          NotificationDecision.breakThrough);
      final v = verdict(signal, p, mon(22), sender: const Sender(name: 'Book club'));
      expect(v.decision, NotificationDecision.hold);
      expect(v.holdUntil, DateTime(2026, 12, 8, 7));
      expect(verdict(signal, p, mon(12)).decision, NotificationDecision.deliver);
    });

    test('a window can opt out', () {
      final open = Policy(windows: [night.copyWith(peopleOnlyMessaging: false)]);
      expect(verdict(signal, open, mon(22)).decision, NotificationDecision.deliver);
    });

    test('the window allowlist wins; holding off means delivered', () {
      final allowed = Policy(windows: [night.copyWith(allowedAppIds: {'signal'})]);
      expect(verdict(signal, allowed, mon(22)).decision, NotificationDecision.deliver);
      final noHold = Policy(windows: [night.copyWith(holdNotifications: false)]);
      expect(verdict(signal, noHold, mon(22)).decision, NotificationDecision.deliver);
    });

    test('a window that pauses messaging pauses the app too', () {
      final strict = Policy(windows: [night.copyWith(blockedCategories: {...distractingCategories, AppCategory.messaging})]);
      expect(engine.decide(app: signal, policy: strict, now: mon(22)).allowed, isFalse);
    });

    test('defaults: people-only on, and JSON keeps the opt-out', () {
      expect(night.peopleOnlyMessaging, isTrue);
      final back = QuietWindow.fromJson(night.copyWith(peopleOnlyMessaging: false).toJson());
      expect(back.peopleOnlyMessaging, isFalse);
      expect(QuietWindow.fromJson(night.toJson()..remove('peopleOnlyMessaging')).peopleOnlyMessaging, isTrue);
    });
  });
}
