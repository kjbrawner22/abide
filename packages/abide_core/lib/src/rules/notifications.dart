import '../people/people.dart';
import 'app_ref.dart';
import 'quiet_window.dart';
import 'rule_engine.dart';

/// What happens to a notification posted right now.
enum NotificationDecision {
  /// Shown as normal (silently, if Abide's quiet mode is on — Abide then
  /// plays one gentle alert of its own).
  deliver,

  /// Hidden until [NotificationVerdict.holdUntil]; visible only via a peek.
  hold,

  /// From someone on the People list: delivered even though its app is
  /// paused.
  breakThrough,
}

class NotificationVerdict {
  const NotificationVerdict(this.decision, {this.window, this.holdUntil});
  final NotificationDecision decision;

  /// The window holding it (for [NotificationDecision.hold]).
  final QuietWindow? window;

  /// When it should come back, for [NotificationDecision.hold].
  final DateTime? holdUntil;

  @override
  String toString() => 'NotificationVerdict(${decision.name}, ${window?.id}, $holdUntil)';
}

/// The sender of a messaging notification, as far as the platform tells us.
class Sender {
  const Sender({this.name = '', this.phone = ''});
  final String name;
  final String phone;
}

/// Matches a notification's sender to the People list by name (ignoring case
/// and spacing) or by phone number (last 10 digits).
class PeopleMatcher {
  const PeopleMatcher();

  static String _name(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static String _phone(String s) {
    final d = s.replaceAll(RegExp(r'\D'), '');
    return d.length > 10 ? d.substring(d.length - 10) : d;
  }

  Person? match(List<Person> people, Sender sender) {
    final name = _name(sender.name);
    final phone = _phone(sender.phone);
    for (final p in people) {
      if (name.isNotEmpty && _name(p.name) == name) return p;
      final pp = _phone(p.phone);
      if (phone.length >= 7 && pp.length >= 7 && pp == phone) return p;
    }
    return null;
  }
}

extension NotificationRules on RuleEngine {
  /// Decide a notification from [app] posted at [now].
  ///
  /// Held when a window in force holds notifications from this app: an app
  /// it pauses, or a messaging app when only People may notify. People
  /// always break through.
  NotificationVerdict notificationDecision({
    required AppRef app,
    required Policy policy,
    required DateTime now,
    Iterable<AppPass> passes = const [],
    List<Person> people = const [],
    Sender? sender,
    DateTime? focusUntil,
  }) {
    const deliver = NotificationVerdict(NotificationDecision.deliver);
    if (app.isEmergency) return deliver;
    try {
      // Praying or reading in Abide: everything waits except People.
      if (focusUntil != null && now.isBefore(focusUntil) && app.id != policy.selfAppId) {
        if (sender != null && const PeopleMatcher().match(people, sender) != null) {
          return const NotificationVerdict(NotificationDecision.breakThrough);
        }
        final windowRelease = _releaseTime(app, policy, now);
        return NotificationVerdict(NotificationDecision.hold,
            holdUntil: windowRelease != null && windowRelease.isAfter(focusUntil) ? windowRelease : focusUntil);
      }
      if (app.category == AppCategory.essential || app.id == policy.selfAppId) return deliver;
      final category = policy.categoryOverrides[app.id] ?? app.category;
      if (category == AppCategory.essential || policy.alwaysAllowedAppIds.contains(app.id)) {
        return deliver;
      }
      if (passes.any((p) => p.coversAt(app.id, now))) return deliver;

      final holding = activeWindows(policy, now)
          .where((w) => w.holdsNotificationsFrom(app.id, category))
          .toList();
      if (holding.isEmpty) return deliver;
      if (sender != null && const PeopleMatcher().match(people, sender) != null) {
        return const NotificationVerdict(NotificationDecision.breakThrough);
      }
      holding.sort((a, b) => b.tier.index.compareTo(a.tier.index));
      return NotificationVerdict(NotificationDecision.hold,
          window: holding.first, holdUntil: _releaseTime(app, policy, now));
    } catch (_) {
      return deliver; // fail open: never lose someone's message to a rule error
    }
  }

  /// When [app]'s notifications stop being held: the end of the holding
  /// windows in force, followed through any window that is already running
  /// (or starts exactly) at that moment — e.g. Sabbath ending at midnight
  /// inside Night Watch releases at 7:00, not at midnight.
  DateTime? _releaseTime(AppRef app, Policy policy, DateTime now) {
    final category = policy.categoryOverrides[app.id] ?? app.category;
    DateTime? endAt(DateTime t) {
      DateTime? until;
      for (final x in activeWindows(policy, t)) {
        if (!x.holdsNotificationsFrom(app.id, category)) continue;
        final end = activeUntil(policy, x, t);
        if (end != null && (until == null || end.isAfter(until))) until = end;
      }
      return until;
    }

    var until = endAt(now);
    // Follow chains of back-to-back windows (bounded: a week of windows).
    for (var i = 0; until != null && i < 14; i++) {
      final next = endAt(until);
      if (next == null || !next.isAfter(until)) break;
      until = next;
    }
    return until;
  }

  /// Windows in force now that hold notifications (drives Abide's quiet mode).
  List<QuietWindow> holdingWindows(Policy policy, DateTime now) =>
      activeWindows(policy, now).where((w) => w.holdNotifications).toList();

  /// Identifies this occurrence of [w] (for counting peeks): its schedule
  /// start, or its session start. Null if not active.
  String? occurrenceKey(Policy policy, QuietWindow w, DateTime now) {
    final start = w.activeStartedAt(now) ?? policy.sessionAt(w.id, now)?.startedAt;
    return start == null ? null : '${w.id}@${start.toIso8601String()}';
  }
}
