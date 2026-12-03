import 'package:abide_core/abide_core.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../widgets/common.dart';
import 'people_screen.dart';

/// Sabbath opens with what to *do*: rest and delight, not a list of locks.
class SabbathScreen extends StatelessWidget {
  const SabbathScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final now = app.now();
    final ref = DailyRhythm.rotate(Passages.sabbath, now);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    QuietWindow? sabbath;
    for (final w in app.state.windows) {
      if (w.kind == WindowKind.sabbath && app.isActive(w)) sabbath = w;
    }
    final until = sabbath == null ? null : app.activeUntil(sabbath);

    return Scaffold(
      appBar: AppBar(),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        children: [
          Text('Sabbath', style: textTheme.headlineMedium),
          const SizedBox(height: 4),
          Text(
            until == null ? 'A day to rest and delight.' : 'A day to rest and delight · until ${formatTime(context, until)}',
            style: textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 28),
          PassageView(reference: ref, text: app.passageText(ref), size: 21),
          const SizedBox(height: 32),
          Text('Today you might…', style: textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final s in sabbathInvitations)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(s, style: textTheme.bodyLarge),
            ),
          const SizedBox(height: 24),
          if (app.state.people.isEmpty)
            OutlinedButton(
              onPressed: () => addPerson(context),
              child: const Text('Add someone to call'),
            ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Put the phone down'),
          ),
        ],
      ),
    );
  }
}
