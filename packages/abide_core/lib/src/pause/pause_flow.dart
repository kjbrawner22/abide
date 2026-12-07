import '../rules/quiet_window.dart';
import '../rules/rule_engine.dart';

/// How long each tier pauses, and how long a "Continue anyway" pass lasts.
class PauseSettings {
  const PauseSettings({
    this.gentlePause = const Duration(seconds: 10),
    this.firmPause = const Duration(minutes: 5),
    this.passLength = const Duration(minutes: 15),
  });

  final Duration gentlePause;
  final Duration firmPause;
  final Duration passLength;

  Duration pauseFor(PauseTier tier) => switch (tier) {
        PauseTier.gentle || PauseTier.withFriend => gentlePause,
        PauseTier.firm => firmPause,
      };

  Map<String, Object?> toJson() => {
        'gentleSeconds': gentlePause.inSeconds,
        'firmSeconds': firmPause.inSeconds,
        'passMinutes': passLength.inMinutes,
      };

  factory PauseSettings.fromJson(Map<String, Object?> j) => PauseSettings(
        gentlePause: Duration(seconds: j['gentleSeconds'] as int? ?? 10),
        firmPause: Duration(seconds: j['firmSeconds'] as int? ?? 300),
        passLength: Duration(minutes: j['passMinutes'] as int? ?? 15),
      );
}

/// What the person did at the Pause. Everything except [continued] means
/// they stepped away — the outcome the screen is designed to make easy.
enum PauseOutcome { closed, prayed, called, texted, askedForPrayer, jotted, continued, pinFailed }

enum PauseStep {
  /// Counting down; "Continue anyway" not yet available. Back-out always is.
  waiting,

  /// "Continue anyway" is available.
  ready,

  /// "Continue anyway" was chosen in a with-a-friend window; partner PIN needed.
  partnerApproval,

  /// Done — see [PauseFlow.outcome].
  finished,
}

/// Verifies an accountability partner's PIN. The app layer supplies one backed
/// by a salted hash; see [PinHasher].
typedef PinVerifier = bool Function(String pin);

/// One local record of a Pause, for the person's own reflection only.
class PauseRecord {
  const PauseRecord({
    required this.at,
    required this.appId,
    required this.windowId,
    required this.outcome,
  });

  final DateTime at;
  final String appId;
  final String windowId;
  final PauseOutcome outcome;

  bool get steppedAway =>
      outcome != PauseOutcome.continued && outcome != PauseOutcome.pinFailed;

  Map<String, Object?> toJson() => {
        'at': at.toIso8601String(),
        'appId': appId,
        'windowId': windowId,
        'outcome': outcome.name,
      };

  factory PauseRecord.fromJson(Map<String, Object?> j) => PauseRecord(
        at: DateTime.parse(j['at'] as String),
        appId: j['appId'] as String,
        windowId: j['windowId'] as String,
        outcome: PauseOutcome.values.byName(j['outcome'] as String),
      );
}

/// The moment between "I opened Instagram" and Instagram.
///
///   waiting ──(pause elapses)──▶ ready ──continue──▶ finished(continued) + AppPass
///      │                           │
///      │                           └─(withFriend)─▶ partnerApproval ──PIN──▶ finished
///      └──── stepAway(closed|prayed|called|texted|askedForPrayer) at any time ──▶ finished
///
/// Time is passed in, never read, so the flow is deterministic and testable.
class PauseFlow {
  PauseFlow({
    required this.appId,
    required this.window,
    required this.startedAt,
    this.settings = const PauseSettings(),
    this.verifyPin,
  }) {
    if (window.tier == PauseTier.withFriend && verifyPin == null) {
      throw ArgumentError('A with-a-friend window needs a PinVerifier');
    }
  }

  static const questions = [
    'What are you hoping to find?',
    'Is there something you are avoiding?',
    'What would rest look like right now?',
    'Who might need to hear from you?',
  ];

  /// During work the question points back to the work itself.
  static const workQuestions = [
    'What is the next small step?',
    'Who is served by the work in front of you?',
    'Is the task hard, or just unfinished?',
    'Could you give it ten more faithful minutes?',
  ];

  static const maxPinAttempts = 3;

  final String appId;
  final QuietWindow window;
  final DateTime startedAt;
  final PauseSettings settings;
  final PinVerifier? verifyPin;

  PauseOutcome? _outcome;
  PauseOutcome? get outcome => _outcome;

  bool _awaitingPin = false;
  int _failedPins = 0;

  Duration get pauseLength => settings.pauseFor(window.tier);

  /// Shown, never typed. Varies by time so it doesn't go stale.
  String get question {
    final list = window.kind == WindowKind.work ? workQuestions : questions;
    return list[startedAt.minute % list.length];
  }

  PauseStep stepAt(DateTime now) {
    if (_outcome != null) return PauseStep.finished;
    if (_awaitingPin) return PauseStep.partnerApproval;
    return remaining(now) == Duration.zero ? PauseStep.ready : PauseStep.waiting;
  }

  Duration remaining(DateTime now) {
    final left = startedAt.add(pauseLength).difference(now);
    return left.isNegative ? Duration.zero : left;
  }

  /// Step away from the app. Always allowed, from any unfinished step.
  PauseRecord stepAway(PauseOutcome how, DateTime now) {
    if (how == PauseOutcome.continued || how == PauseOutcome.pinFailed) {
      throw ArgumentError.value(how, 'how', 'not a way of stepping away');
    }
    _requireUnfinished();
    _outcome = how;
    return _record(now);
  }

  /// "Continue anyway". Returns a pass, or null if the partner PIN is next.
  AppPass? continueAnyway(DateTime now) {
    if (stepAt(now) != PauseStep.ready) {
      throw StateError('Continue is not available yet');
    }
    if (window.tier == PauseTier.withFriend) {
      _awaitingPin = true;
      return null;
    }
    return _grant(now);
  }

  /// Returns a pass on a correct PIN. After [maxPinAttempts] wrong tries the
  /// Pause ends with [PauseOutcome.pinFailed].
  AppPass? submitPartnerPin(String pin, DateTime now) {
    if (stepAt(now) != PauseStep.partnerApproval) {
      throw StateError('No PIN is being asked for');
    }
    if (verifyPin!(pin)) return _grant(now);
    if (++_failedPins >= maxPinAttempts) {
      _awaitingPin = false;
      _outcome = PauseOutcome.pinFailed;
    }
    return null;
  }

  int get pinAttemptsLeft => maxPinAttempts - _failedPins;

  PauseRecord record(DateTime now) {
    if (_outcome == null) throw StateError('Pause has not finished');
    return _record(now);
  }

  AppPass _grant(DateTime now) {
    _awaitingPin = false;
    _outcome = PauseOutcome.continued;
    return AppPass(appId: appId, expiresAt: now.add(settings.passLength));
  }

  PauseRecord _record(DateTime now) =>
      PauseRecord(at: now, appId: appId, windowId: window.id, outcome: _outcome!);

  void _requireUnfinished() {
    if (_outcome != null) throw StateError('Pause already finished');
  }
}
