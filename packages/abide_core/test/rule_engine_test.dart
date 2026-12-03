import 'package:abide_core/abide_core.dart';
import 'package:test/test.dart';

// 2026-12-06 is a Sunday; 2026-12-07 a Monday.
DateTime sun(int h, [int m = 0]) => DateTime(2026, 12, 6, h, m);
DateTime mon(int h, [int m = 0]) => DateTime(2026, 12, 7, h, m);
DateTime sat(int h, [int m = 0]) => DateTime(2026, 12, 5, h, m);

final sabbath = QuietWindow(
  id: 'sabbath',
  name: 'Sabbath',
  kind: WindowKind.sabbath,
  weekdays: {DateTime.sunday},
  startMinute: 0,
  endMinute: 0,
  blockedCategories: distractingCategories,
);

final nightWatch = QuietWindow(
  id: 'night',
  name: 'Night Watch',
  kind: WindowKind.night,
  weekdays: {1, 2, 3, 4, 5, 6, 7},
  startMinute: 21 * 60,
  endMinute: 7 * 60,
  blockedCategories: distractingCategories,
);

const instagram = AppRef(id: 'com.instagram.android', category: AppCategory.social);

void main() {
  test('fixture dates are on the expected weekdays', () {
    expect(sun(0).weekday, DateTime.sunday);
    expect(mon(0).weekday, DateTime.monday);
  });

  group('QuietWindow', () {
    test('full-day Sabbath covers all of Sunday and nothing else', () {
      expect(sabbath.durationMinutes, 24 * 60);
      expect(sabbath.isActiveAt(sun(0)), isTrue);
      expect(sabbath.isActiveAt(sun(23, 59)), isTrue);
      expect(sabbath.isActiveAt(sat(23, 59)), isFalse);
      expect(sabbath.isActiveAt(mon(0)), isFalse);
    });

    test('Night Watch crosses midnight', () {
      expect(nightWatch.crossesMidnight, isTrue);
      expect(nightWatch.isActiveAt(sat(20, 59)), isFalse);
      expect(nightWatch.isActiveAt(sat(21)), isTrue);
      expect(nightWatch.isActiveAt(sun(3)), isTrue);
      expect(nightWatch.isActiveAt(sun(7)), isFalse);
    });

    test('activeUntil gives the wall-clock end of the current occurrence', () {
      expect(nightWatch.activeUntil(sat(22)), sun(7));
      expect(nightWatch.activeUntil(sun(3)), sun(7));
      expect(sabbath.activeUntil(sun(14)), mon(0));
      expect(nightWatch.activeUntil(sun(12)), isNull);
    });

    test('refuses to block essential apps or take bad input', () {
      QuietWindow make({Set<int> days = const {7}, int start = 0, Set<AppCategory>? cats}) =>
          QuietWindow(
              id: 'x', name: 'x', weekdays: days, startMinute: start, endMinute: 0,
              blockedCategories: cats ?? distractingCategories);
      expect(() => make(cats: {AppCategory.essential}), throwsArgumentError);
      expect(() => make(days: {}), throwsArgumentError);
      expect(() => make(days: {8}), throwsArgumentError);
      expect(() => make(start: 1440), throwsRangeError);
    });

    test('JSON round trip', () {
      final w = nightWatch.copyWith(tier: PauseTier.withFriend);
      final back = QuietWindow.fromJson(w.toJson());
      expect(back.toJson(), w.toJson());
      expect(back.tier, PauseTier.withFriend);
    });
  });

  group('RuleEngine', () {
    const engine = RuleEngine();

    test('engine errors fail open, and emergency apps are allowed even then', () {
      final broken = _ThrowingPolicy();
      const dialer = AppRef(id: 'd', category: AppCategory.essential, isEmergency: true);
      expect(engine.decide(app: instagram, policy: broken, now: sun(14)).reason,
          DecisionReason.engineError);
      expect(engine.decide(app: dialer, policy: broken, now: sun(14)).reason,
          DecisionReason.emergency);
    });

    test('primaryWindow prefers Sabbath over Night Watch', () {
      final p = Policy(windows: [nightWatch, sabbath]);
      expect(engine.primaryWindow(p, sun(22))!.id, 'sabbath');
      expect(engine.primaryWindow(p, mon(3))!.id, 'night');
      expect(engine.primaryWindow(p, mon(12)), isNull);
    });

    test('blockedCategoriesAt unions every active window', () {
      final p = Policy(windows: [
        nightWatch,
        QuietWindow(id: 'shop', name: 'No shopping', weekdays: {7}, startMinute: 0, endMinute: 0,
            blockedCategories: {AppCategory.shopping}),
      ]);
      expect(engine.blockedCategoriesAt(p, sun(22)), {...distractingCategories, AppCategory.shopping});
      expect(engine.blockedCategoriesAt(p, mon(12)), isEmpty);
    });

    test('defaults: Night Watch and Sabbath on, morning prayer off', () {
      final ws = defaultWindows();
      expect({for (final w in ws) w.id: w.enabled},
          {'night-watch': true, 'sabbath': true, 'work': true, 'morning-prayer': false});
      final work = ws.firstWhere((w) => w.kind == WindowKind.work);
      expect(work.scheduled, isFalse, reason: 'Work waits to be started by hand');
      expect(work.blockedCategories, isNot(contains(AppCategory.browser)));
    });
  });
}

class _ThrowingPolicy implements Policy {
  @override
  String get selfAppId => 'org.abide.abide';
  @override
  Set<String> get alwaysAllowedAppIds => throw StateError('corrupt policy');
  @override
  Map<String, AppCategory> get categoryOverrides => throw StateError('corrupt policy');
  @override
  List<QuietWindow> get windows => throw StateError('corrupt policy');
  @override
  List<Session> get sessions => throw StateError('corrupt policy');
  @override
  Session? sessionAt(String windowId, DateTime now) => throw StateError('corrupt policy');
  @override
  Policy copyWith({
    List<QuietWindow>? windows,
    Set<String>? alwaysAllowedAppIds,
    Map<String, AppCategory>? categoryOverrides,
    List<Session>? sessions,
  }) =>
      throw UnimplementedError();
  @override
  Map<String, Object?> toJson() => throw UnimplementedError();
}
