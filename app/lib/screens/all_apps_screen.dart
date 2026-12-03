import 'package:abide_core/abide_core.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../platform/abide_platform.dart';
import '../widgets/common.dart';
import 'pause_screen.dart';

/// Android app drawer: plain text, alphabetical, paused apps marked in words.
/// Opening a paused app from here goes straight to the Pause.
class AllAppsScreen extends StatefulWidget {
  const AllAppsScreen({super.key});

  @override
  State<AllAppsScreen> createState() => _AllAppsScreenState();
}

class _AllAppsScreenState extends State<AllAppsScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final q = _query.toLowerCase();
    final apps = app.apps
        .where((a) => a.id != app.state.policy.selfAppId)
        .where((a) => q.isEmpty || a.label.toLowerCase().contains(q))
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('All apps')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: TextField(
              decoration: const InputDecoration(hintText: 'Search', isDense: true),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: apps.length,
              itemBuilder: (context, i) {
                final a = apps[i];
                final d = app.decide(a.ref);
                final until = d.window == null ? null : app.activeUntil(d.window!);
                return TextRow(
                  a.label,
                  dim: !d.allowed,
                  trailing: d.allowed
                      ? null
                      : 'paused${until == null ? '' : ' until ${formatTime(context, until)}'}',
                  onTap: () => openApp(
                    context,
                    PauseRequest(appId: a.id, label: a.label, category: a.category),
                  ),
                  // Long-press handled in Settings → Apps to keep this list calm.
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Settings → Apps: correct a category or mark an app as always allowed.
class ManageAppsScreen extends StatelessWidget {
  const ManageAppsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final policy = app.state.policy;
    final apps = app.apps.where((a) => a.id != policy.selfAppId).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Apps')),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Text(
              'Phone, Messages, Maps, Camera and emergency apps are never paused. '
              'Tap an app to change its category or always allow it.',
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
          for (final a in apps)
            TextRow(
              a.label,
              subtitle: a.isEmergency
                  ? 'Emergency — never paused'
                  : policy.alwaysAllowedAppIds.contains(a.id)
                      ? 'Always allowed'
                      : categoryLabel(policy.categoryOverrides[a.id] ?? a.category),
              onTap: a.isEmergency || a.category == AppCategory.essential
                  ? null
                  : () => _edit(context, app, a),
            ),
        ],
      ),
    );
  }

  Future<void> _edit(BuildContext context, AppController app, InstalledApp a) async {
    final policy = app.state.policy;
    final allowed = policy.alwaysAllowedAppIds.contains(a.id);
    final current = policy.categoryOverrides[a.id] ?? a.category;
    final choice = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          SectionLabel(a.label),
          TextRow(allowed ? 'Stop always allowing' : 'Always allow',
              onTap: () => Navigator.pop(c, 'toggle')),
          const SectionLabel('Category'),
          for (final cat in AppCategory.values.where((c) => c != AppCategory.essential))
            TextRow(categoryLabel(cat),
                trailing: cat == current ? '✓' : null, onTap: () => Navigator.pop(c, cat)),
        ]),
      ),
    );
    if (choice == 'toggle') {
      await app.update((s) => s.setAlwaysAllowed(a.id, !allowed));
    } else if (choice is AppCategory) {
      await app.update((s) => s.setCategoryOverride(a.id, choice == a.category ? null : choice));
    }
  }
}
