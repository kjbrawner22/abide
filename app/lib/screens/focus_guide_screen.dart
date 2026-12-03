import 'package:abide_core/abide_core.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../widgets/common.dart';

/// iPhone can't let Abide hold other apps' notifications, but Focus can.
/// Walks through setting one up to match a window. Honest that iPhone can't
/// limit peeking.
class FocusGuideScreen extends StatelessWidget {
  const FocusGuideScreen({super.key, required this.window});
  final QuietWindow window;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final people = app.state.people.map((p) => p.name).toList();
    final when = window.scheduled ? describeWindow(context, window) : 'when you begin it';

    final steps = <String>[
      'Open Settings → Focus, tap +, and choose Custom. Name it "${window.name}".',
      'Under People, choose Allow Notifications From and add '
          '${people.isEmpty ? 'the people you want to always reach you' : people.join(', ')}. '
          'Calls from them will ring too.',
      'Under Apps, choose Allow Notifications From and add only the apps that should reach you during '
          '"${window.name}" — the same ones you allowed in Abide.',
      if (window.scheduled)
        'Tap Add Schedule → Time, and set it to $when.'
      else
        'Leave it without a schedule; turn it on from Control Center when you begin.',
      'Turn on "Share Across Devices" if you want your other Apple devices quiet too.',
    ];

    return Scaffold(
      appBar: AppBar(title: Text('Focus for ${window.name}')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: [
          Text(
            'On iPhone, notifications are held by Focus. iPhone keeps them quietly in Notification '
            'Center until the Focus ends — but unlike Android, it can\'t limit how often you look.',
            style: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 28, child: Text('${i + 1}.', style: textTheme.titleMedium)),
                Expanded(child: Text(steps[i], style: textTheme.bodyLarge)),
              ]),
            ),
          const SizedBox(height: 24),
          FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done')),
        ],
      ),
    );
  }
}
