import 'app_ref.dart';
import 'quiet_window.dart';

enum DecisionReason {
  emergency,
  selfApp,
  essential,
  alwaysAllowed,
  pass,
  noActiveWindow,
  categoryNotBlocked,
  pausedByWindow,

  /// The rules could not be evaluated; we fail open rather than lock someone
  /// out of their own phone.
  engineError,
}

class Decision {
  const Decision._(this.allowed, this.reason, [this.window]);

  const Decision.allow(DecisionReason reason) : this._(true, reason);
  const Decision.pause(QuietWindow window)
      : this._(false, DecisionReason.pausedByWindow, window);

  /// True if the app may open immediately; false if the Pause screen shows.
  final bool allowed;
  final DecisionReason reason;

  /// The window responsible for a pause, used to show "Night Watch · until 7:00".
  final QuietWindow? window;

  @override
  String toString() =>
      'Decision(${allowed ? 'allow' : 'pause'}, ${reason.name}${window != null ? ', ${window!.name}' : ''})';
}

/// A time-limited pass for one app, earned by choosing "Continue anyway".
class AppPass {
  const AppPass({required this.appId, required this.expiresAt});
  final String appId;
  final DateTime expiresAt;
  bool coversAt(String id, DateTime now) => id == appId && now.isBefore(expiresAt);

  Map<String, Object?> toJson() =>
      {'appId': appId, 'expiresAt': expiresAt.toIso8601String()};
  factory AppPass.fromJson(Map<String, Object?> j) => AppPass(
      appId: j['appId'] as String, expiresAt: DateTime.parse(j['expiresAt'] as String));
}

/// The rule-relevant slice of the user's settings. Pure data.
class Policy {
  Policy({
    required List<QuietWindow> windows,
    Set<String> alwaysAllowedAppIds = const {},
    Map<String, AppCategory> categoryOverrides = const {},
    List<Session> sessions = const [],
    this.selfAppId = 'org.abide.abide',
  })  : windows = List.unmodifiable(windows),
        alwaysAllowedAppIds = Set.unmodifiable(alwaysAllowedAppIds),
        categoryOverrides = Map.unmodifiable(categoryOverrides),
        sessions = List.unmodifiable(sessions);

  final List<QuietWindow> windows;

  /// Windows started by hand (e.g. "Begin work"). Expired ones are harmless.
  final List<Session> sessions;

  Session? sessionAt(String windowId, DateTime now) {
    for (final s in sessions) {
      if (s.windowId == windowId && s.coversAt(now)) return s;
    }
    return null;
  }

  Policy copyWith({
    List<QuietWindow>? windows,
    Set<String>? alwaysAllowedAppIds,
    Map<String, AppCategory>? categoryOverrides,
    List<Session>? sessions,
  }) =>
      Policy(
        windows: windows ?? this.windows,
        alwaysAllowedAppIds: alwaysAllowedAppIds ?? this.alwaysAllowedAppIds,
        categoryOverrides: categoryOverrides ?? this.categoryOverrides,
        sessions: sessions ?? this.sessions,
        selfAppId: selfAppId,
      );

  /// User-chosen exceptions (e.g. a banking or ride-share app).
  final Set<String> alwaysAllowedAppIds;

  /// User corrections to the platform's category guess, by app id.
  final Map<String, AppCategory> categoryOverrides;
  final String selfAppId;

  Map<String, Object?> toJson() => {
        'windows': [for (final w in windows) w.toJson()],
        'alwaysAllowed': alwaysAllowedAppIds.toList()..sort(),
        'categoryOverrides': {
          for (final e in categoryOverrides.entries) e.key: e.value.name
        },
        'sessions': [for (final s in sessions) s.toJson()],
        'selfAppId': selfAppId,
      };

  factory Policy.fromJson(Map<String, Object?> j) => Policy(
        windows: [
          for (final w in j['windows'] as List? ?? const [])
            QuietWindow.fromJson((w as Map).cast<String, Object?>())
        ],
        alwaysAllowedAppIds: {
          for (final a in j['alwaysAllowed'] as List? ?? const []) a as String
        },
        categoryOverrides: {
          for (final e in ((j['categoryOverrides'] as Map?) ?? const {}).entries)
            e.key as String: AppCategory.values.byName(e.value as String)
        },
        sessions: [
          for (final s in j['sessions'] as List? ?? const [])
            Session.fromJson((s as Map).cast<String, Object?>())
        ],
        selfAppId: j['selfAppId'] as String? ?? 'org.abide.abide',
      );
}

/// Decides whether an app may open right now or should show the Pause.
///
/// Order matters: safety exceptions are checked before anything that could
/// throw, and any unexpected error fails open. The Kotlin evaluator in
/// `app/android` mirrors this; shared vectors in test/vectors keep them equal.
class RuleEngine {
  const RuleEngine();

  Decision decide({
    required AppRef app,
    required Policy policy,
    required DateTime now,
    Iterable<AppPass> passes = const [],
  }) {
    if (app.isEmergency) return const Decision.allow(DecisionReason.emergency);
    try {
      if (app.id == policy.selfAppId) {
        return const Decision.allow(DecisionReason.selfApp);
      }
      // Overrides can never demote an essential app.
      if (app.category == AppCategory.essential) {
        return const Decision.allow(DecisionReason.essential);
      }
      final category = policy.categoryOverrides[app.id] ?? app.category;
      if (category == AppCategory.essential) {
        return const Decision.allow(DecisionReason.essential);
      }
      if (policy.alwaysAllowedAppIds.contains(app.id)) {
        return const Decision.allow(DecisionReason.alwaysAllowed);
      }

      final active = activeWindows(policy, now);
      if (active.isEmpty) {
        return const Decision.allow(DecisionReason.noActiveWindow);
      }
      final pausing = active.where((w) => w.blocksApp(app.id, category)).toList();
      if (pausing.isEmpty) {
        return const Decision.allow(DecisionReason.categoryNotBlocked);
      }
      if (passes.any((p) => p.coversAt(app.id, now))) {
        return const Decision.allow(DecisionReason.pass);
      }
      // Strictest tier wins when windows overlap.
      pausing.sort((a, b) => b.tier.index.compareTo(a.tier.index));
      return Decision.pause(pausing.first);
    } catch (_) {
      return const Decision.allow(DecisionReason.engineError);
    }
  }

  /// Windows in force at [now]: by schedule, or by a session started by hand.
  List<QuietWindow> activeWindows(Policy policy, DateTime now) => policy.windows
      .where((w) => w.isActiveAt(now) || (w.enabled && policy.sessionAt(w.id, now) != null))
      .toList();

  /// When the window stops being in force — the later of its schedule and
  /// any session. Null if not active.
  DateTime? activeUntil(Policy policy, QuietWindow w, DateTime now) {
    final scheduled = w.activeUntil(now);
    final session = w.enabled ? policy.sessionAt(w.id, now)?.endsAt : null;
    if (scheduled == null) return session;
    if (session == null) return scheduled;
    return session.isAfter(scheduled) ? session : scheduled;
  }

  /// The window that should colour the home screen and passages right now:
  /// Sabbath over prayer over work over night over custom.
  QuietWindow? primaryWindow(Policy policy, DateTime now) {
    final active = activeWindows(policy, now);
    if (active.isEmpty) return null;
    const rank = [
      WindowKind.sabbath,
      WindowKind.prayer,
      WindowKind.work,
      WindowKind.night,
      WindowKind.custom,
    ];
    active.sort((a, b) => rank.indexOf(a.kind).compareTo(rank.indexOf(b.kind)));
    return active.first;
  }

  /// The set of categories paused right now. iOS builds its shield from the
  /// per-window selections instead; Android uses this to filter the launcher.
  Set<AppCategory> blockedCategoriesAt(Policy policy, DateTime now) => {
        for (final w in activeWindows(policy, now)) ...w.blockedCategories,
      };
}
