import 'dart:async';

import 'package:abide_core/abide_core.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../platform/abide_platform.dart';
import '../reach_out.dart';
import '../widgets/common.dart';
import '../widgets/pin_pad.dart';
import 'inbox_screen.dart';
import 'people_screen.dart';
import 'pray_screen.dart';

/// Shown instead of a blocked app. Stepping away is always one tap and is the
/// primary action; "Continue anyway" becomes available after the pause.
class PauseScreen extends StatefulWidget {
  const PauseScreen({super.key, required this.request, required this.window});

  final PauseRequest request;
  final QuietWindow window;

  @override
  State<PauseScreen> createState() => _PauseScreenState();
}

class _PauseScreenState extends State<PauseScreen> {
  late final AppController _app;
  late final PauseFlow _flow;
  late final Reference _passage;
  Timer? _ticker;
  int _swap = 0;
  bool _finishing = false;

  @override
  void initState() {
    super.initState();
    _app = AppScope.read(context);
    final now = _app.now();
    // A with-a-friend window with no partner PIN (e.g. after restoring an old
    // backup) would ask for a PIN nobody has; treat it as Firm instead.
    final verify = _app.pinVerifier;
    final window = widget.window.tier == PauseTier.withFriend && verify == null
        ? widget.window.copyWith(tier: PauseTier.firm)
        : widget.window;
    _flow = PauseFlow(
      appId: widget.request.appId,
      window: window,
      startedAt: now,
      settings: _app.state.pauseSettings,
      verifyPin: verify,
    );
    _passage = AppController.rhythm.pausePassage(now, widget.window);
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      setState(() {});
      if (_flow.stepAt(_app.now()) != PauseStep.waiting) _ticker?.cancel();
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Person? get _person => AppController.rotation
      .suggest(_app.state.people, cursor: _app.state.personCursor, swap: _swap);

  /// Opens [p]'s chat in their app. Signal can't take a draft, so say it's
  /// been copied, just before Signal opens.
  Future<void> _message(BuildContext context, Person p, String body) async {
    if (!p.messenger.acceptsDraft) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
        content: Text('Draft copied — paste it in ${p.messenger.label}'),
      ));
    }
    await ReachOut.text(p, body);
  }

  /// [then] runs after recording; when it opens another app (dialer,
  /// Messages) pass [leaves] so we don't pull the home screen over it.
  Future<void> _stepAway(PauseOutcome how,
      {Future<void> Function()? then, bool leaves = false}) async {
    if (_finishing) return;
    _finishing = true;
    final record = _flow.stepAway(how, _app.now());
    await _app.recordPause(record);
    if (then != null) await then();
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    if (!leaves) await _app.platform.goHome();
  }

  Future<void> _continue() async {
    final pass = _flow.continueAnyway(_app.now());
    if (pass == null) {
      setState(() {}); // now asking for the partner PIN
      return;
    }
    await _finishWithPass(pass);
  }

  Future<void> _finishWithPass(AppPass pass) async {
    if (_finishing) return;
    _finishing = true;
    await _app.recordPause(_flow.record(_app.now()), pass: pass);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    if (_app.platform.kind == PlatformKind.ios) {
      // iOS can't open another app for us; the shield is lifted for this app.
      messenger.showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('You can open it now, for ${_app.state.pauseSettings.passLength.inMinutes} minutes.'),
      ));
    } else if (widget.request.notificationKey != null) {
      // From a peek: open what the notification points to.
      final opened = await _app.platform.openNotification(widget.request.notificationKey!);
      if (!opened) await _app.platform.launchApp(widget.request.appId);
    } else {
      await _app.platform.launchApp(widget.request.appId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final now = app.now();
    final step = _flow.stepAt(now);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final until = app.activeUntil(widget.window);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _stepAway(PauseOutcome.closed);
        } else if (!_finishing && _flow.outcome == null) {
          // Removed from outside (e.g. the Home button): still a step away.
          _finishing = true;
          _app.recordPause(_flow.stepAway(PauseOutcome.closed, _app.now()));
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: step == PauseStep.partnerApproval
              ? _partnerStep(context)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                  children: [
                    Text(
                      until == null
                          ? widget.window.name
                          : '${widget.window.name} · until ${formatTime(context, until)}',
                      style: textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 28),
                    PassageView(reference: _passage, text: app.passageText(_passage), size: 22),
                    const SizedBox(height: 32),
                    if (_intention.isNotEmpty) ...[
                      Text('You set out to:',
                          style: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                      const SizedBox(height: 4),
                      Text(_intention, style: textTheme.titleLarge),
                      const SizedBox(height: 20),
                    ],
                    Text(_flow.question, style: textTheme.titleMedium),
                    const SizedBox(height: 24),
                    ..._choices(context, app),
                    const SizedBox(height: 28),
                    Center(child: _continueButton(context, step)),
                  ],
                ),
        ),
      ),
    );
  }

  String get _intention =>
      widget.window.kind == WindowKind.work ? (_app.sessionFor(widget.window)?.intention ?? '') : '';

  List<Widget> _choices(BuildContext context, AppController app) {
    // During work, the way back is the work itself: no calls or texts to
    // trade one distraction for another.
    if (widget.window.kind == WindowKind.work) {
      return [
        Row(children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => _stepAway(PauseOutcome.prayed, then: () async {
                final ref = Reference.parse('Proverbs 16:3');
                await Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => PrayScreen(line: app.passageText(ref), reference: ref.label)));
              }),
              child: const Text('Pray for a minute'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: _jotButton()),
        ]),
        const SizedBox(height: 10),
        FilledButton(
          onPressed: () => _stepAway(PauseOutcome.closed),
          child: const Text('Back to work'),
        ),
      ];
    }
    final person = _person;
    final partner = app.state.partner;
    final showCall = AppController.rotation
        .showCall(window: widget.window, hideCallAtNight: app.state.hideCallAtNight);
    final gap = const SizedBox(height: 10);

    return [
      Row(children: [
        Expanded(
          child: OutlinedButton(
            onPressed: () => _stepAway(PauseOutcome.prayed, then: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PrayScreen()));
            }),
            child: const Text('Pray for a minute'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: _jotButton()),
      ]),
      gap,
      if (person != null) ...[
        Row(children: [
          if (showCall) ...[
            Expanded(
              child: OutlinedButton(
                onPressed: () =>
                    _stepAway(PauseOutcome.called,
                        leaves: true, then: () => ReachOut.call(person)),
                child: Text('Call ${person.firstName}', overflow: TextOverflow.ellipsis),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: OutlinedButton(
              onPressed: () => _stepAway(PauseOutcome.texted, leaves: true,
                  then: () => _message(context, person, Drafts.checkIn(person))),
              child: Text(ReachOut.textLabel(person), overflow: TextOverflow.ellipsis),
            ),
          ),
        ]),
        if (app.state.people.length > 1)
          Align(
            child: TextButton(
              onPressed: () => setState(() => _swap++),
              child: const Text('Someone else'),
            ),
          )
        else
          gap,
      ],
      if (person == null)
        Align(
          child: TextButton(
            onPressed: () => _stepAway(PauseOutcome.closed, then: () async {
              await Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const PeopleScreen()));
            }),
            child: const Text('Add someone you could call instead'),
          ),
        ),
      if (partner != null && partner.person.id != person?.id) ...[
        OutlinedButton(
          onPressed: () => _stepAway(PauseOutcome.askedForPrayer, leaves: true,
              then: () => _message(context, 
                  partner.person, Drafts.askPartnerToPray(fromName: app.state.userName))),
          child: Text('Ask ${partner.person.firstName} to pray for you'),
        ),
        gap,
      ],
      FilledButton(
        onPressed: () => _stepAway(PauseOutcome.closed),
        child: const Text('Close'),
      ),
    ];
  }

  /// Often the urge to open an app is a thought trying to get out: park it,
  /// and that counts as stepping away.
  Widget _jotButton() => OutlinedButton(
        onPressed: () async {
          if (await showJotSheet(context) > 0) await _stepAway(PauseOutcome.jotted);
        },
        child: const Text('Jot it down'),
      );

  Widget _continueButton(BuildContext context, PauseStep step) {
    if (step == PauseStep.waiting) {
      final s = _flow.remaining(_app.now()).inMilliseconds / 1000;
      final label = s >= 60 ? '${(s / 60).ceil()} min' : '${s.ceil()}s';
      return TextButton(onPressed: null, child: Text('Continue anyway (in $label)'));
    }
    return TextButton(
      onPressed: step == PauseStep.ready ? _continue : null,
      child: Text('Continue to ${widget.request.label}'),
    );
  }

  Widget _partnerStep(BuildContext context) {
    final partner = _app.state.partner;
    final name = partner?.person.firstName ?? 'your partner';
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 40, 24, 24),
      children: [
        PinPad(
          title: 'Ask $name for the PIN',
          subtitle: 'This window is held with a friend.',
          onSubmit: (pin) async {
            final pass = _flow.submitPartnerPin(pin, _app.now());
            if (pass != null) {
              await _finishWithPass(pass);
              return null;
            }
            if (_flow.outcome == PauseOutcome.pinFailed) {
              await _app.recordPause(_flow.record(_app.now()));
              if (!mounted) return null;
              Navigator.of(this.context).popUntil((r) => r.isFirst);
              await _app.platform.goHome();
              return null;
            }
            final left = _flow.pinAttemptsLeft;
            return '$left ${left == 1 ? 'try' : 'tries'} left';
          },
        ),
        const SizedBox(height: 24),
        if (partner != null)
          OutlinedButton(
            onPressed: () => _stepAway(PauseOutcome.askedForPrayer, leaves: true,
                then: () => _message(context, 
                    partner.person, Drafts.askPartnerToPray(fromName: _app.state.userName))),
            child: Text('Ask $name to pray for you instead'),
          ),
        const SizedBox(height: 10),
        FilledButton(onPressed: () => _stepAway(PauseOutcome.closed), child: const Text('Close')),
      ],
    );
  }
}

/// Decides and routes: allowed apps launch, paused apps get the Pause.
Future<void> openApp(BuildContext context, PauseRequest request, {QuietWindow? window}) async {
  final app = AppScope.read(context);
  QuietWindow? pausing = window;
  if (pausing == null && request.windowId != null) {
    for (final w in app.state.windows) {
      if (w.id == request.windowId) pausing = w;
    }
  }
  if (pausing == null) {
    final installed = app.appById(request.appId);
    final ref = installed?.ref ?? AppRef(id: request.appId, category: request.category);
    final d = app.decide(ref);
    if (d.allowed) {
      final key = request.notificationKey;
      if (key == null || !await app.platform.openNotification(key)) {
        await app.platform.launchApp(request.appId);
      }
      return;
    }
    pausing = d.window;
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => PauseScreen(request: request, window: pausing!),
  ));
}
