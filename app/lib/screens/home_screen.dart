import 'dart:async';

import 'package:abide_core/abide_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../controller.dart';
import '../platform/abide_platform.dart';
import '../platform/demo_platform.dart';
import '../widgets/common.dart';
import 'all_apps_screen.dart';
import 'inbox_screen.dart';
import 'journal_screen.dart';
import 'office_screen.dart';
import 'pause_screen.dart';
import 'peek_screen.dart';
import 'people_screen.dart';
import 'reader_screen.dart';
import 'sabbath_screen.dart';
import 'settings_screen.dart';
import 'work_screen.dart';

/// The home screen. On Android this *is* the launcher: a quiet, text-only
/// list of what matters, with everything else one deliberate tap away.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  Timer? _minuteTicker;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleTick();
  }

  void _scheduleTick() {
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day, now.hour, now.minute + 1);
    _minuteTicker = Timer(next.difference(now), () {
      if (!mounted) return;
      setState(() {});
      _scheduleTick();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      AppScope.read(context)
        ..refreshPlatform()
        ..loadJots(); // ticked off in Obsidian meanwhile
      setState(() {});
    }
  }

  @override
  void dispose() {
    _minuteTicker?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _push(Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final now = app.now();
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final window = app.primaryWindow();
    final until = window == null ? null : app.activeUntil(window);
    final ref = app.ambientReference();
    final office = AppController.rhythm.officeAt(now);
    final isAndroid = app.platform.kind == PlatformKind.android;

    return PopScope(
      canPop: false, // a launcher has nowhere to go back to
      child: Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 32, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(formatTime(context, now), style: textTheme.displayMedium),
                    const SizedBox(height: 4),
                    Text(formatDate(now),
                        style: textTheme.titleMedium?.copyWith(color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 14),
                    _StatusLine(
                      text: window == null
                          ? 'No quiet window right now'
                          : (until == null
                              ? window.name
                              : '${window.name} · until ${formatTime(context, until)}'),
                      active: window != null,
                      onTap: window?.kind == WindowKind.sabbath
                          ? () => _push(const SabbathScreen())
                          : null,
                    ),
                    ..._heldLine(context, app),
                    ..._dueLine(context, app, window),
                  ],
                ),
              ),
              if (window == null && app.reviewDue) _ReviewCard(onOpen: () => _push(const InboxScreen())),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 4),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => window?.kind == WindowKind.sabbath
                      ? _push(const SabbathScreen())
                      : _push(const OfficeScreen()),
                  child: Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: scheme.outline),
                    ),
                    child: PassageView(reference: ref, text: app.passageText(ref)),
                  ),
                ),
              ),
              const SectionLabel('Essentials'),
              ..._essentials(context, app),
              const SectionLabel('Abide'),
              ..._workRow(context, app),
              TextRow('Jot something down', onTap: _jot),
              TextRow('${office.title} prayer', onTap: () => _push(const OfficeScreen())),
              TextRow('Scripture', onTap: () => _push(const ReaderScreen())),
              TextRow('Prayer list & journal', onTap: () => _push(const JournalScreen())),
              TextRow('Inbox', onTap: () => _push(const InboxScreen())),
              TextRow('People', onTap: () => _push(const PeopleScreen())),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    if (isAndroid || app.platform is DemoPlatform)
                      TextButton(
                        onPressed: () => _push(const AllAppsScreen()),
                        child: const Text('All apps'),
                      ),
                    if (app.platform is DemoPlatform && app.platform.kind == PlatformKind.other)
                      TextButton(
                        onPressed: () => openApp(
                          context,
                          const PauseRequest(
                              appId: 'com.instagram.android',
                              label: 'Instagram',
                              category: AppCategory.social),
                          window: window ?? app.state.windows.first,
                        ),
                        child: const Text('Preview the Pause'),
                      ),
                    TextButton(
                      onPressed: () => _push(const SettingsScreen()),
                      child: const Text('Settings'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// "Notifications held until 7:00 AM · 2 peeks left" — no count of what's
  /// waiting, so it doesn't work like a badge.
  List<Widget> _heldLine(BuildContext context, AppController app) {
    if (!app.canHoldNotifications) return const [];
    final w = app.holdingWindow();
    if (w == null) return const [];
    final until = app.activeUntil(w);
    final left = app.peeksLeft(w);
    final peeks = w.peeks == 0
        ? ''
        : left == 0
            ? ' · no peeks left'
            : ' · $left ${left == 1 ? 'peek' : 'peeks'} left';
    return [
      InkWell(
        onTap: left > 0 ? () => startPeek(context, w) : null,
        child: Padding(
          padding: const EdgeInsets.only(top: 8, left: 18),
          child: Text(
            'Notifications held${until == null ? '' : ' until ${formatTime(context, until)}'}$peeks',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ),
      ),
    ];
  }

  Future<void> _jot() async {
    if (await showJotSheet(context) > 0 && mounted) await offerReviewSchedule(context);
  }

  /// Todos due today (or overdue), outside quiet windows: "Today: Call the
  /// plumber". No count of the inbox, so it doesn't work like a badge.
  List<Widget> _dueLine(BuildContext context, AppController app, QuietWindow? window) {
    if (window != null) return const [];
    final due = app.dueTodos();
    if (due.isEmpty) return const [];
    final names = due.take(2).map((j) => j.text).join(' · ');
    final more = due.length > 2 ? ' · and more' : '';
    return [
      InkWell(
        onTap: () => _push(const InboxScreen()),
        child: Padding(
          padding: const EdgeInsets.only(top: 8, left: 18),
          child: Text('Today: $names$more',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  )),
        ),
      ),
    ];
  }

  /// "Begin work" when idle; "End work" (with the intention) while a session
  /// runs. A work schedule that's in force needs no button.
  List<Widget> _workRow(BuildContext context, AppController app) {
    final w = app.workWindow;
    if (w == null) return const [];
    final session = app.sessionFor(w);
    if (session != null) {
      final until = formatTime(context, session.endsAt);
      return [
        TextRow(
          'End work',
          subtitle: session.intention.isEmpty ? 'Until $until' : '${session.intention} · until $until',
          onTap: () => endWork(context, w),
        ),
      ];
    }
    if (app.isActive(w)) return const [];
    return [TextRow('Begin work', onTap: () => _push(BeginWorkScreen(window: w)))];
  }

  List<Widget> _essentials(BuildContext context, AppController app) {
    if (app.platform.kind == PlatformKind.ios) {
      // iOS apps can't launch other apps by id; use their URL schemes.
      return [
        TextRow('Messages', onTap: () => launchUrl(Uri.parse('sms:'))),
        TextRow('Maps', onTap: () => launchUrl(Uri.parse('maps://'))),
      ];
    }
    const labels = {
      Essential.phone: 'Phone',
      Essential.messages: 'Messages',
      Essential.maps: 'Maps',
      Essential.camera: 'Camera',
    };
    return [
      for (final e in Essential.values)
        if (app.essentials[e] != null)
          TextRow(labels[e]!, onTap: () => app.platform.launchApp(app.essentials[e]!)),
    ];
  }
}

/// The scheduled inbox review: a quiet invitation, never a notification.
class _ReviewCard extends StatelessWidget {
  const _ReviewCard({required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onOpen,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: scheme.outline),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Inbox review', style: textTheme.titleMedium),
            const SizedBox(height: 2),
            Text('Sort what you jotted down, whenever you\'re ready.',
                style: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(
                onPressed: () => AppScope.read(context).markReviewed(),
                child: const Text('Not now'),
              ),
              TextButton(onPressed: onOpen, child: const Text('Review')),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.text, required this.active, this.onTap});
  final String text;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? scheme.primary : Colors.transparent,
              border: Border.all(color: active ? scheme.primary : scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(text,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: active ? scheme.onSurface : scheme.onSurfaceVariant)),
          ),
        ],
      ),
    );
  }
}
