import 'package:abide_core/abide_core.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../widgets/common.dart';

/// Pick apps for a window's allowlist or blocklist (Android). Essential apps
/// aren't listed: they're never paused, so they need no list.
class AppPickerScreen extends StatefulWidget {
  const AppPickerScreen({
    super.key,
    required this.title,
    required this.explanation,
    required this.selected,
  });

  final String title;
  final String explanation;
  final Set<String> selected;

  @override
  State<AppPickerScreen> createState() => _AppPickerScreenState();
}

class _AppPickerScreenState extends State<AppPickerScreen> {
  late final Set<String> _selected = {...widget.selected};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final q = _query.toLowerCase();
    final apps = app.apps
        .where((a) => a.id != app.state.policy.selfAppId)
        .where((a) => !a.isEmergency && a.category != AppCategory.essential)
        .where((a) => q.isEmpty || a.label.toLowerCase().contains(q))
        .toList()
      // Chosen apps first, so the list shows what's already decided.
      ..sort((a, b) {
        final c = (_selected.contains(b.id) ? 1 : 0) - (_selected.contains(a.id) ? 1 : 0);
        return c != 0 ? c : a.label.toLowerCase().compareTo(b.label.toLowerCase());
      });

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(_selected),
            child: const Text('Done'),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(widget.explanation,
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: TextField(
              decoration: const InputDecoration(hintText: 'Search', isDense: true),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: apps.isEmpty
                ? const Center(child: TextRow('No apps to show', dim: true))
                : ListView.builder(
                    itemCount: apps.length,
                    itemBuilder: (context, i) {
                      final a = apps[i];
                      return CheckboxListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                        title: Text(a.label),
                        subtitle: Text(categoryLabel(app.state.policy.categoryOverrides[a.id] ?? a.category)),
                        value: _selected.contains(a.id),
                        onChanged: (v) => setState(
                            () => v == true ? _selected.add(a.id) : _selected.remove(a.id)),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
