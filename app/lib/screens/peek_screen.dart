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
/// paused.
class PeekScreen extends StatefulWidget {
  const PeekScreen({super.key, required this.window});
  final QuietWindow window;

  @override
  State<PeekScreen> createState() => _PeekScreenState();
}

class _PeekScreenState extends State<PeekScreen> {
  late final Future<List<HeldNotification>> _held = AppScope.read(context).platform.heldNotifications();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final until = app.activeUntil(widget.window);

    return Scaffold(
      appBar: AppBar(title: const Text('Held notifications')),
      body: FutureBuilder<List<HeldNotification>>(
        future: _held,
        builder: (context, snap) {
          if (!snap.hasData) return const SizedBox.shrink();
          final held = snap.data!;
          final byApp = <String, List<HeldNotification>>{};
          for (final n in held) {
            byApp.putIfAbsent(n.label, () => []).add(n);
          }
          return ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  held.isEmpty
                      ? 'Nothing is being held right now.'
                      : 'These stay held${until == null ? '' : ' until ${formatTime(context, until)}'}. '
                          'Opening one goes through the Pause.',
                  style: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              for (final entry in byApp.entries) ...[
                SectionLabel(entry.key),
                for (final n in entry.value)
                  TextRow(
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
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Close'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
