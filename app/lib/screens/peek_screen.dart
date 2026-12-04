import 'package:abide_core/abide_core.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../platform/abide_platform.dart';
import '../widgets/common.dart';
import 'pause_screen.dart';
import 'people_screen.dart';

/// Asks before spending a peek (and for the partner's PIN in a with-a-friend
/// window), then shows everything held. Returns without spending if declined.
Future<void> startPeek(BuildContext context, QuietWindow window) async {
  final app = AppScope.read(context);
  final left = app.peeksLeft(window);
  if (left <= 0) return;
  final until = app.activeUntil(window);
  final ok = await confirm(
    context,
    title: 'Use 1 of $left ${left == 1 ? 'peek' : 'peeks'}?',
    message: 'You\'ll see everything held so far. It stays held'
        '${until == null ? '' : ' until ${formatTime(context, until)}'}.',
    action: 'Peek',
  );
  if (!ok || !context.mounted) return;
  if (app.needsPinToEdit(window)) {
    final pinOk = await askPartnerPin(context, reason: 'Peeking is held with a friend.');
    if (!pinOk || !context.mounted) return;
  }
  await app.usePeek(window);
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PeekScreen(window: window)));
}

/// Everything held right now, grouped by app. Read live from the phone;
/// nothing here is stored. Opening one goes through the Pause if its app is
/// paused. Swiping one away (or Clear all) clears it for good: it won't come
/// back when the hold ends.
class PeekScreen extends StatefulWidget {
  const PeekScreen({super.key, required this.window});
  final QuietWindow window;

  @override
  State<PeekScreen> createState() => _PeekScreenState();
}

class _PeekScreenState extends State<PeekScreen> {
  List<HeldNotification>? _held;

  @override
  void initState() {
    super.initState();
    AppScope.read(context).platform.heldNotifications().then((list) {
      if (mounted) setState(() => _held = list);
    });
  }

  Future<void> _clear(List<HeldNotification> items) async {
    final keys = {for (final n in items) n.key};
    setState(() => _held = _held!.where((n) => !keys.contains(n.key)).toList());
    await AppScope.read(context).platform.clearHeldNotifications(keys.toList());
  }

  Future<void> _clearAll() async {
    final held = _held!;
    final ok = await confirm(
      context,
      title: 'Clear ${held.length == 1 ? 'this notification' : 'all ${held.length}'}?',
      message: 'They won\'t come back when the hold ends. This can\'t be undone.',
      action: 'Clear all',
    );
    if (ok && mounted) await _clear(held);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final until = app.activeUntil(widget.window);
    final held = _held;

    return Scaffold(
      appBar: AppBar(title: const Text('Held notifications')),
      body: held == null
          ? const SizedBox.shrink()
          : ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    held.isEmpty
                        ? 'Nothing is being held right now.'
                        : 'These stay held${until == null ? '' : ' until ${formatTime(context, until)}'}. '
                            'Opening one goes through the Pause. Swipe one away to clear it '
                            'so it doesn\'t come back.',
                    style: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
                for (final entry in _byApp(held).entries) ...[
                  SectionLabel(entry.key),
                  for (final n in entry.value)
                    Dismissible(
                      key: ValueKey(n.key),
                      onDismissed: (_) => _clear([n]),
                      background: const _ClearHint(Alignment.centerLeft),
                      secondaryBackground: const _ClearHint(Alignment.centerRight),
                      child: TextRow(
                        n.title.isEmpty ? n.label : n.title,
                        subtitle: n.text.isEmpty ? null : n.text,
                        trailing: formatTime(context, n.postTime),
                        onTap: () => openApp(
                          context,
                          PauseRequest(
                            appId: n.appId,
                            label: n.label,
                            category: n.category,
                            notificationKey: n.key,
                          ),
                        ),
                      ),
                    ),
                ],
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FilledButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Close'),
                      ),
                      if (held.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        TextButton(onPressed: _clearAll, child: const Text('Clear all')),
                      ],
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  static Map<String, List<HeldNotification>> _byApp(List<HeldNotification> held) {
    final byApp = <String, List<HeldNotification>>{};
    for (final n in held) {
      byApp.putIfAbsent(n.label, () => []).add(n);
    }
    return byApp;
  }
}

/// Behind a held notification being swiped away: says what letting go does.
class _ClearHint extends StatelessWidget {
  const _ClearHint(this.alignment);
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = scheme.onSurfaceVariant;
    return Container(
      color: scheme.surfaceContainerHighest,
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.notifications_off_outlined, size: 20, color: color),
        const SizedBox(width: 8),
        Text('Clear', style: Theme.of(context).textTheme.labelLarge?.copyWith(color: color)),
      ]),
    );
  }
}
