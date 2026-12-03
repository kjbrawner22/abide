import 'package:abide_core/abide_core.dart';
import 'package:test/test.dart';

final t0 = DateTime(2026, 12, 6, 14, 0);
DateTime at(int seconds) => t0.add(Duration(seconds: seconds));

QuietWindow window(PauseTier tier, [WindowKind kind = WindowKind.custom]) => QuietWindow(
      id: 'w',
      name: 'W',
      kind: kind,
      tier: tier,
      weekdays: {7},
      startMinute: 0,
      endMinute: 0,
      blockedCategories: distractingCategories,
    );

void main() {
  group('gentle', () {
    late PauseFlow flow;
    setUp(() => flow = PauseFlow(appId: 'ig', window: window(PauseTier.gentle), startedAt: t0));

    test('waits ~10s, then continue grants a 15-minute pass', () {
      expect(flow.pauseLength, const Duration(seconds: 10));
      expect(flow.stepAt(at(0)), PauseStep.waiting);
      expect(flow.remaining(at(4)), const Duration(seconds: 6));
      expect(() => flow.continueAnyway(at(9)), throwsStateError);
      expect(flow.stepAt(at(10)), PauseStep.ready);

      final pass = flow.continueAnyway(at(12))!;
      expect(pass.appId, 'ig');
      expect(pass.expiresAt, at(12).add(const Duration(minutes: 15)));
      expect(flow.outcome, PauseOutcome.continued);
      expect(flow.record(at(12)).steppedAway, isFalse);
    });

    test('stepping away is available immediately, before the countdown ends', () {
      final r = flow.stepAway(PauseOutcome.texted, at(1));
      expect(r.outcome, PauseOutcome.texted);
      expect(r.steppedAway, isTrue);
      expect(flow.stepAt(at(30)), PauseStep.finished);
      expect(() => flow.continueAnyway(at(30)), throwsStateError);
      expect(() => flow.stepAway(PauseOutcome.closed, at(30)), throwsStateError);
    });

    test('continued is not a way of stepping away', () {
      expect(() => flow.stepAway(PauseOutcome.continued, at(1)), throwsArgumentError);
    });

    test('shows a question without requiring an answer', () {
      expect(PauseFlow.questions, contains(flow.question));
    });
  });

  test('firm tier uses the longer pause', () {
    final flow = PauseFlow(appId: 'ig', window: window(PauseTier.firm), startedAt: t0);
    expect(flow.pauseLength, const Duration(minutes: 5));
    expect(flow.stepAt(at(299)), PauseStep.waiting);
    expect(flow.stepAt(at(300)), PauseStep.ready);
  });

  group('with a friend', () {
    PauseFlow make() => PauseFlow(
          appId: 'yt',
          window: window(PauseTier.withFriend),
          startedAt: t0,
          verifyPin: (pin) => pin == '4321',
        );

    test('continue leads to the PIN, correct PIN grants', () {
      final flow = make();
      expect(flow.continueAnyway(at(10)), isNull);
      expect(flow.stepAt(at(11)), PauseStep.partnerApproval);
      expect(flow.submitPartnerPin('0000', at(12)), isNull);
      expect(flow.pinAttemptsLeft, 2);
      expect(flow.submitPartnerPin('4321', at(13)), isNotNull);
      expect(flow.outcome, PauseOutcome.continued);
    });

    test('can still step away (ask for prayer) at the PIN step', () {
      final flow = make()..continueAnyway(at(10));
      expect(flow.stepAway(PauseOutcome.askedForPrayer, at(11)).steppedAway, isTrue);
    });

    test('three wrong PINs end the Pause', () {
      final flow = make()..continueAnyway(at(10));
      for (var i = 0; i < PauseFlow.maxPinAttempts; i++) {
        flow.submitPartnerPin('0000', at(11));
      }
      expect(flow.outcome, PauseOutcome.pinFailed);
      expect(() => flow.submitPartnerPin('4321', at(12)), throwsStateError);
    });

    test('requires a verifier', () {
      expect(() => PauseFlow(appId: 'x', window: window(PauseTier.withFriend), startedAt: t0),
          throwsArgumentError);
    });
  });

  group('PinHasher', () {
    const h = PinHasher(iterations: 50);
    test('verifies the right PIN only', () {
      final salt = PinHasher.newSalt();
      final hash = h.hash('2468', salt);
      expect(h.verify('2468', hash: hash, salt: salt), isTrue);
      expect(h.verify('2469', hash: hash, salt: salt), isFalse);
      expect(h.hash('2468', PinHasher.newSalt()), isNot(hash));
    });
    test('PIN format', () {
      expect(PinHasher.isValidPin('1234'), isTrue);
      expect(PinHasher.isValidPin('123'), isFalse);
      expect(PinHasher.isValidPin('12a4'), isFalse);
    });
  });
}
