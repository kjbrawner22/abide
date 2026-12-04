import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'platform/abide_platform.dart';
import 'platform/channel_platform.dart';
import 'platform/demo_platform.dart';
import 'screens/home_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/pause_screen.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final AbidePlatform platform = kIsWeb
      ? DemoPlatform()
      : switch (defaultTargetPlatform) {
          TargetPlatform.android => ChannelPlatform(PlatformKind.android),
          TargetPlatform.iOS => ChannelPlatform(PlatformKind.ios),
          _ => DemoPlatform(),
        };
  final controller = AppController(platform: platform);
  runApp(AbideApp(controller: controller));
  unawaited(controller.load());
}

class AbideApp extends StatefulWidget {
  const AbideApp({super.key, required this.controller});
  final AppController controller;

  @override
  State<AbideApp> createState() => _AbideAppState();
}

class _AbideAppState extends State<AbideApp> with WidgetsBindingObserver {
  final _navigator = GlobalKey<NavigatorState>();
  StreamSubscription<PauseRequest>? _sub;
  StreamSubscription<void>? _homeSub;
  bool _checkedInitial = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sub = widget.controller.platform.pauseRequests.listen(_showPause);
    _homeSub = widget.controller.platform.homePresses.listen((_) {
      // Leaving a Pause this way counts as closing it (PauseScreen's PopScope
      // records that), so every route can simply be popped.
      _navigator.currentState?.popUntil((route) => route.isFirst);
    });
    widget.controller.addListener(_onLoaded);
    _onLoaded();
  }

  void _onLoaded() {
    if (!widget.controller.loaded || _checkedInitial) return;
    _checkedInitial = true;
    widget.controller.platform.takeInitialPauseRequest().then((r) {
      if (r != null) _showPause(r);
    });
  }

  void _showPause(PauseRequest r) {
    final ctx = _navigator.currentContext;
    if (ctx == null || !widget.controller.loaded) return;
    // Replace anything already open (e.g. a previous Pause) with this one.
    _navigator.currentState!.popUntil((route) => route.isFirst);
    openApp(ctx, r);
  }

  /// Prayer/reading focus only applies while Abide is in front.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    widget.controller.setForeground(state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    _homeSub?.cancel();
    widget.controller.removeListener(_onLoaded);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      controller: widget.controller,
      child: MaterialApp(
        title: 'Abide',
        navigatorKey: _navigator,
        debugShowCheckedModeBanner: false,
        theme: abideTheme(Brightness.light),
        darkTheme: abideTheme(Brightness.dark),
        home: ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final c = widget.controller;
            if (!c.loaded) return const Scaffold(body: SizedBox.shrink());
            return c.state.onboarded ? const HomeScreen() : const OnboardingScreen();
          },
        ),
      ),
    );
  }
}
