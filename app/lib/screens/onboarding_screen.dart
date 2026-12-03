import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../platform/abide_platform.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'people_screen.dart';

/// Five short steps. Everything is optional except understanding what Abide
/// does; nothing asks for an account.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> with WidgetsBindingObserver {
  int _step = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Coming back from Android/iOS settings: show the new permission state.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) AppScope.read(context).refreshPlatform();
  }
  late final _name = TextEditingController(text: AppScope.read(context).state.userName);

  static const _steps = 5;

  Future<void> _next() async {
    final app = AppScope.read(context);
    if (_step == 1) {
      await app.update((s) => s.copyWith(userName: _name.text.trim()));
    }
    if (_step < _steps - 1) {
      setState(() => _step++);
    } else {
      await app.update((s) => s.copyWith(onboarded: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final page = switch (_step) {
      0 => _Page(children: [
          Text('Abide', style: textTheme.displaySmall),
          const SizedBox(height: 28),
          Text('“Abide in me, and I in you.”', style: scriptureStyle(context, size: 24)),
          const SizedBox(height: 8),
          Text('— John 15:4, KJV', style: TextStyle(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 32),
          Text(
            'Abide keeps your phone quiet at the times you choose — nights, Sabbath, prayer — '
            'and when you reach for a distracting app, offers a short pause: a verse, '
            'a minute to pray, or someone to call.\n\nYou can always continue. Nothing is locked away from you.',
            style: textTheme.bodyLarge,
          ),
        ]),
      1 => _Page(children: [
          Text('What should we call you?', style: textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text('Optional. Used only in texts you choose to send, like asking a friend to pray.',
              style: TextStyle(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 24),
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'First name')),
        ]),
      2 => _Page(children: [
          Text('Quiet windows', style: textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text('Distracting apps pause during these. Phone, Messages and Maps never do. '
              'You can change all of this later.',
              style: TextStyle(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 16),
          for (final w in app.state.windows)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(w.name),
              subtitle: Text(w.scheduled
                  ? describeWindow(context, w)
                  : 'Start it when you need it, with "Begin work"'),
              value: w.enabled,
              onChanged: (v) => app.update((s) => s.upsertWindow(w.copyWith(enabled: v))),
            ),
        ]),
      3 => _Page(children: [
          Text('Who could you call instead?', style: textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text('Add one or two people. When you pause, Abide offers to call or text one of them. '
              'They stay on this phone only.',
              style: TextStyle(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 16),
          for (final p in app.state.people) TextRow(p.name, subtitle: p.phone),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: () => addPerson(context), child: const Text('Add someone')),
        ]),
      _ => _Page(children: [
          Text('Let Abide pause apps', style: textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(switch (app.platform.kind) {
            PlatformKind.android =>
              'Two settings make Abide work:\n\n1. Turn on Abide in Accessibility, so it can notice when a paused app opens. '
                  'Abide only looks at which app is in front — never what is on screen.\n\n'
                  '2. Make Abide your home screen, so your phone opens to quiet instead of a grid of apps.',
            PlatformKind.ios =>
              'Abide uses Apple\'s Screen Time to pause apps. You\'ll choose which apps each window pauses. '
                  'Apple never tells Abide what you use.',
            PlatformKind.other =>
              'This is a preview. On a phone, Abide would ask here for permission to pause apps.',
          }, style: TextStyle(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 20),
          if (app.platform.kind != PlatformKind.other) ...[
            OutlinedButton(
              onPressed: () => app.platform.requestBlocking(),
              child: Text(app.blockingStatus.authorized
                  ? 'Done ✓'
                  : app.platform.kind == PlatformKind.ios
                      ? 'Allow Screen Time access'
                      : 'Open Accessibility settings'),
            ),
            if (app.platform.kind == PlatformKind.android && !app.blockingStatus.authorized) ...[
              const SizedBox(height: 8),
              Text(
                'If Abide is greyed out there, open App info, tap ⋮ in the corner, '
                'choose "Allow restricted settings", then try again.',
                style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => app.platform.openAppInfo(),
                  child: const Text('Open App info'),
                ),
              ),
            ],
            if (app.platform.kind == PlatformKind.android) ...[
              const SizedBox(height: 20),
              Text(
                'Optional: keep notifications from paused apps quiet until a window ends. '
                'Calls, alarms, the apps you allow, and your People still reach you.',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: () => app.platform.requestNotificationAccess(),
                child: Text(app.blockingStatus.notificationAccess ? 'Holding notifications ✓' : 'Hold notifications'),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: () => app.platform.requestQuietModeAccess(),
                child: Text(app.blockingStatus.quietModeAccess ? 'Quiet mode ✓' : 'Allow quiet mode'),
              ),
            ],
            if (app.platform.kind == PlatformKind.android) ...[
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: () => app.platform.openLauncherSettings(),
                child: Text(app.blockingStatus.isDefaultLauncher ? 'Home screen set ✓' : 'Set as home screen'),
              ),
            ],
          ],
        ]),
    };

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: page),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Row(children: [
                for (var i = 0; i < _steps; i++)
                  Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i == _step ? scheme.onSurface : scheme.outline,
                    ),
                  ),
                const Spacer(),
                if (_step > 0)
                  TextButton(onPressed: () => setState(() => _step--), child: const Text('Back')),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(120, 48)),
                  onPressed: _next,
                  child: Text(_step == _steps - 1 ? 'Begin' : 'Next'),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _Page extends StatelessWidget {
  const _Page({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
        children: children,
      );
}
