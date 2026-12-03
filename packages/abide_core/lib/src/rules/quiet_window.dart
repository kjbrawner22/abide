import 'app_ref.dart';

/// What a window is *for*. Drives which passages, questions and choices appear.
enum WindowKind { sabbath, night, prayer, work, custom }

/// How much friction stands between the person and a blocked app.
enum PauseTier {
  /// A short pause (default ~10s), then "Continue anyway".
  gentle,

  /// A longer, user-chosen pause.
  firm,

  /// A short pause, then the accountability partner's PIN.
  withFriend,
}

/// A recurring block of time during which some apps are paused.
///
/// Examples:
/// * Sabbath: Sunday, 00:00 → 00:00 (a full 24h day).
/// * Night Watch: every day, 21:00 → 07:00 (crosses midnight).
/// * Work: weekdays 09:00 → 17:00, or started by hand with a [Session].
///
/// [weekdays] uses [DateTime.monday]..[DateTime.sunday] and names the day the
/// window *starts* on. A window that crosses midnight stays active into the
/// next morning even if that next day is not in [weekdays].
///
/// What pauses, per app, in order:
/// 1. [blockedAppIds] — always paused in this window.
/// 2. [allowedAppIds] — never paused by this window.
/// 3. [allowOnly] — everything else non-essential is paused; otherwise
///    only apps in [blockedCategories].
/// Essential and emergency apps are never paused, whatever the lists say.
class QuietWindow {
  QuietWindow({
    required this.id,
    required this.name,
    required Set<int> weekdays,
    required this.startMinute,
    required this.endMinute,
    required Set<AppCategory> blockedCategories,
    Set<String> allowedAppIds = const {},
    Set<String> blockedAppIds = const {},
    this.allowOnly = false,
    this.scheduled = true,
    this.holdNotifications = true,
    this.peeks = 3,
    this.peopleOnlyMessaging = true,
    this.kind = WindowKind.custom,
    this.tier = PauseTier.gentle,
    this.enabled = true,
  })  : weekdays = Set.unmodifiable(weekdays),
        blockedCategories = Set.unmodifiable(blockedCategories),
        allowedAppIds = Set.unmodifiable(allowedAppIds),
        blockedAppIds = Set.unmodifiable(blockedAppIds) {
    if (weekdays.isEmpty || weekdays.any((d) => d < 1 || d > 7)) {
      throw ArgumentError.value(weekdays, 'weekdays', 'must be 1..7, non-empty');
    }
    _checkMinute(startMinute, 'startMinute');
    _checkMinute(endMinute, 'endMinute');
    if (blockedCategories.contains(AppCategory.essential)) {
      throw ArgumentError('Essential apps can never be blocked by a window.');
    }
    if (peeks < 0 || peeks > maxPeeks) {
      throw RangeError.range(peeks, 0, maxPeeks, 'peeks');
    }
  }

  final String id;
  final String name;
  final Set<int> weekdays;

  /// Minutes after local midnight, 0..1439.
  final int startMinute;

  /// Minutes after local midnight, 0..1439. Equal to [startMinute] means a full
  /// 24-hour window; less than [startMinute] means the window crosses midnight.
  final int endMinute;

  final Set<AppCategory> blockedCategories;

  /// Apps this window never pauses (a whitelist), by app id.
  final Set<String> allowedAppIds;

  /// Apps this window always pauses (a blacklist), by app id.
  final Set<String> blockedAppIds;

  /// "Only allow the apps I choose": pause every non-essential app not in
  /// [allowedAppIds], regardless of [blockedCategories].
  final bool allowOnly;

  /// Whether the weekday/time schedule applies. A window with
  /// `scheduled: false` is only in force during a [Session] started by hand.
  final bool scheduled;

  /// Hold (hide and silence) notifications from apps this window pauses,
  /// until it ends. Needs notification access on Android; Focus on iOS.
  final bool holdNotifications;

  /// How many times per occurrence the person may look at held
  /// notifications ("peeks"). 0 means none.
  final int peeks;

  /// Messaging apps stay open, but only messages from People notify; other
  /// chats wait quietly until the window ends. Applies when
  /// [holdNotifications] is on.
  final bool peopleOnlyMessaging;

  final WindowKind kind;
  final PauseTier tier;
  final bool enabled;

  static const minutesPerDay = 24 * 60;
  static const maxPeeks = 5;

  int get durationMinutes {
    final d = (endMinute - startMinute) % minutesPerDay;
    return d == 0 ? minutesPerDay : d;
  }

  bool get crossesMidnight => startMinute + durationMinutes > minutesPerDay;

  /// Whether this window's *schedule* is in force at local time [now].
  /// (Manual sessions are handled by [Policy]/[RuleEngine].)
  bool isActiveAt(DateTime now) => activeStartedAt(now) != null;

  /// The local start of the scheduled occurrence in force at [now], or null.
  DateTime? activeStartedAt(DateTime now) {
    if (!enabled || !scheduled) return null;
    final minuteOfDay = now.hour * 60 + now.minute;
    final today = now.weekday;
    final yesterday = today == DateTime.monday ? DateTime.sunday : today - 1;

    if (weekdays.contains(today)) {
      final offset = minuteOfDay - startMinute;
      if (offset >= 0 && offset < durationMinutes) {
        return DateTime(now.year, now.month, now.day).add(Duration(minutes: startMinute));
      }
    }
    if (weekdays.contains(yesterday)) {
      final offset = minuteOfDay + minutesPerDay - startMinute;
      if (offset < durationMinutes) {
        return DateTime(now.year, now.month, now.day - 1).add(Duration(minutes: startMinute));
      }
    }
    return null;
  }

  /// When the scheduled occurrence in force at [now] ends, or null.
  DateTime? activeUntil(DateTime now) {
    final start = activeStartedAt(now);
    if (start == null) return null;
    // Calendar arithmetic so a DST shift doesn't move the wall-clock end.
    final endDay = DateTime(start.year, start.month,
        start.day + (startMinute + durationMinutes) ~/ minutesPerDay);
    final endMin = (startMinute + durationMinutes) % minutesPerDay;
    return DateTime(endDay.year, endDay.month, endDay.day, endMin ~/ 60, endMin % 60);
  }

  /// Whether this window pauses a whole category (ignoring per-app lists).
  bool blocks(AppCategory category) =>
      category != AppCategory.essential && (allowOnly || blockedCategories.contains(category));

  /// Whether this window pauses one app, honouring the per-app lists.
  bool blocksApp(String appId, AppCategory category) {
    if (category == AppCategory.essential) return false;
    if (blockedAppIds.contains(appId)) return true;
    if (allowedAppIds.contains(appId)) return false;
    return blocks(category);
  }

  /// Whether this window (when in force) holds notifications from this app:
  /// apps it pauses, plus messaging apps when [peopleOnlyMessaging] is on.
  /// The per-app lists win: an allowed app is never held.
  bool holdsNotificationsFrom(String appId, AppCategory category) {
    if (!holdNotifications || category == AppCategory.essential) return false;
    if (blockedAppIds.contains(appId)) return true;
    if (allowedAppIds.contains(appId)) return false;
    if (blocks(category)) return true;
    return category == AppCategory.messaging && peopleOnlyMessaging;
  }

  QuietWindow copyWith({
    String? name,
    Set<int>? weekdays,
    int? startMinute,
    int? endMinute,
    Set<AppCategory>? blockedCategories,
    Set<String>? allowedAppIds,
    Set<String>? blockedAppIds,
    bool? allowOnly,
    bool? scheduled,
    bool? holdNotifications,
    int? peeks,
    bool? peopleOnlyMessaging,
    WindowKind? kind,
    PauseTier? tier,
    bool? enabled,
  }) =>
      QuietWindow(
        id: id,
        name: name ?? this.name,
        weekdays: weekdays ?? this.weekdays,
        startMinute: startMinute ?? this.startMinute,
        endMinute: endMinute ?? this.endMinute,
        blockedCategories: blockedCategories ?? this.blockedCategories,
        allowedAppIds: allowedAppIds ?? this.allowedAppIds,
        blockedAppIds: blockedAppIds ?? this.blockedAppIds,
        allowOnly: allowOnly ?? this.allowOnly,
        scheduled: scheduled ?? this.scheduled,
        holdNotifications: holdNotifications ?? this.holdNotifications,
        peeks: peeks ?? this.peeks,
        peopleOnlyMessaging: peopleOnlyMessaging ?? this.peopleOnlyMessaging,
        kind: kind ?? this.kind,
        tier: tier ?? this.tier,
        enabled: enabled ?? this.enabled,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'weekdays': (weekdays.toList()..sort()),
        'start': startMinute,
        'end': endMinute,
        'blocked': [for (final c in blockedCategories) c.name],
        'allowedApps': (allowedAppIds.toList()..sort()),
        'blockedApps': (blockedAppIds.toList()..sort()),
        'allowOnly': allowOnly,
        'scheduled': scheduled,
        'holdNotifications': holdNotifications,
        'peeks': peeks,
        'peopleOnlyMessaging': peopleOnlyMessaging,
        'kind': kind.name,
        'tier': tier.name,
        'enabled': enabled,
      };

  factory QuietWindow.fromJson(Map<String, Object?> j) => QuietWindow(
        id: j['id'] as String,
        name: j['name'] as String,
        weekdays: {for (final d in j['weekdays'] as List) d as int},
        startMinute: j['start'] as int,
        endMinute: j['end'] as int,
        blockedCategories: {
          for (final c in j['blocked'] as List) AppCategory.values.byName(c as String)
        },
        allowedAppIds: {for (final a in j['allowedApps'] as List? ?? const []) a as String},
        blockedAppIds: {for (final a in j['blockedApps'] as List? ?? const []) a as String},
        allowOnly: j['allowOnly'] as bool? ?? false,
        scheduled: j['scheduled'] as bool? ?? true,
        holdNotifications: j['holdNotifications'] as bool? ?? true,
        peeks: (j['peeks'] as int? ?? 3).clamp(0, maxPeeks),
        peopleOnlyMessaging: j['peopleOnlyMessaging'] as bool? ?? true,
        kind: WindowKind.values.byName(j['kind'] as String? ?? 'custom'),
        tier: PauseTier.values.byName(j['tier'] as String? ?? 'gentle'),
        enabled: j['enabled'] as bool? ?? true,
      );

  static void _checkMinute(int m, String name) {
    if (m < 0 || m >= minutesPerDay) {
      throw RangeError.range(m, 0, minutesPerDay - 1, name);
    }
  }
}

/// A window started by hand ("Begin work"), in force until [endsAt] or until
/// the person ends it.
class Session {
  const Session({
    required this.windowId,
    required this.startedAt,
    required this.endsAt,
    this.intention = '',
  });

  final String windowId;
  final DateTime startedAt;
  final DateTime endsAt;

  /// What the person said they'd work on. Shown back to them on the Pause.
  final String intention;

  bool coversAt(DateTime now) => !now.isBefore(startedAt) && now.isBefore(endsAt);

  Map<String, Object?> toJson() => {
        'windowId': windowId,
        'startedAt': startedAt.toIso8601String(),
        'endsAt': endsAt.toIso8601String(),
        'intention': intention,
      };

  factory Session.fromJson(Map<String, Object?> j) => Session(
        windowId: j['windowId'] as String,
        startedAt: DateTime.parse(j['startedAt'] as String),
        endsAt: DateTime.parse(j['endsAt'] as String),
        intention: j['intention'] as String? ?? '',
      );
}

/// Categories most people want paused. Shopping is opt-in.
const distractingCategories = {
  AppCategory.social,
  AppCategory.browser,
  AppCategory.news,
  AppCategory.games,
  AppCategory.video,
};

/// Work pauses the usual distractions plus shopping, but leaves browsers
/// alone: most work needs one.
const workCategories = {
  AppCategory.social,
  AppCategory.news,
  AppCategory.games,
  AppCategory.video,
  AppCategory.shopping,
};

QuietWindow defaultWorkWindow() => QuietWindow(
      id: 'work',
      name: 'Work',
      kind: WindowKind.work,
      weekdays: {1, 2, 3, 4, 5},
      startMinute: 9 * 60,
      endMinute: 17 * 60,
      blockedCategories: workCategories,
      // Started by hand until the person chooses a schedule.
      scheduled: false,
    );

/// Starting windows for a new install. Night Watch and Sabbath run on their
/// schedules; Work waits to be started; morning prayer is off.
List<QuietWindow> defaultWindows() => [
      QuietWindow(
        id: 'night-watch',
        name: 'Night Watch',
        kind: WindowKind.night,
        weekdays: {1, 2, 3, 4, 5, 6, 7},
        startMinute: 21 * 60,
        endMinute: 7 * 60,
        blockedCategories: distractingCategories,
      ),
      QuietWindow(
        id: 'sabbath',
        name: 'Sabbath',
        kind: WindowKind.sabbath,
        weekdays: {DateTime.sunday},
        startMinute: 0,
        endMinute: 0,
        blockedCategories: distractingCategories,
      ),
      defaultWorkWindow(),
      QuietWindow(
        id: 'morning-prayer',
        name: 'Morning prayer',
        kind: WindowKind.prayer,
        tier: PauseTier.firm,
        peeks: 1,
        weekdays: {1, 2, 3, 4, 5},
        startMinute: 6 * 60 + 30,
        endMinute: 7 * 60,
        blockedCategories: distractingCategories,
        enabled: false,
      ),
    ];
