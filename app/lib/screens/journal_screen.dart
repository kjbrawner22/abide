import 'package:abide_core/abide_core.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../reach_out.dart';
import '../widgets/common.dart';
import '../widgets/quiet_while_open.dart';

/// Prayer list and private notes. Plain text, on-device.
class JournalScreen extends StatefulWidget {
  const JournalScreen({super.key});

  @override
  State<JournalScreen> createState() => _JournalScreenState();
}

final _emptyRef = Reference.parse('Philippians 4:6');

class _JournalScreenState extends State<JournalScreen> {
  EntryKind _tab = EntryKind.prayer;

  Future<void> _add() async {
    final app = AppScope.read(context);
    final text = await promptText(
      context,
      title: _tab == EntryKind.prayer ? 'Prayer request' : 'Note',
      hint: _tab == EntryKind.prayer ? 'Who or what are you praying for?' : 'Write freely…',
      action: 'Add',
      multiline: true,
    );
    if (text == null || text.isEmpty) return;
    String? personId;
    if (_tab == EntryKind.prayer && app.state.people.isNotEmpty && mounted) {
      personId = await _pickPerson(app.state.people);
    }
    await app.update((s) => s.upsertEntry(JournalEntry(
          id: app.newId(),
          kind: _tab,
          text: text,
          createdAt: app.now(),
          personId: personId,
        )));
  }

  Future<String?> _pickPerson(List<Person> people) => showModalBottomSheet<String>(
        context: context,
        builder: (c) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const SectionLabel('Link to someone? (optional)'),
              for (final p in people)
                TextRow(p.name, onTap: () => Navigator.pop(c, p.id)),
              TextRow('No one', dim: true, onTap: () => Navigator.pop(c)),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final entries = app.state.journal.where((e) => e.kind == _tab).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final open = entries.where((e) => !e.isAnswered).toList();
    final answered = entries.where((e) => e.isAnswered).toList();

    return QuietWhileOpen(child: Scaffold(
      appBar: AppBar(title: const Text('Prayer list & journal')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        elevation: 0,
        label: Text(_tab == EntryKind.prayer ? 'Add prayer' : 'Add note'),
        icon: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: SegmentedButton<EntryKind>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: EntryKind.prayer, label: Text('Prayers')),
                ButtonSegment(value: EntryKind.note, label: Text('Notes')),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
            ),
          ),
          Expanded(
            child: entries.isEmpty
                ? _empty(context)
                : ListView(
                    padding: const EdgeInsets.only(bottom: 96),
                    children: [
                      for (final e in _tab == EntryKind.prayer ? open : entries)
                        _EntryTile(entry: e),
                      if (_tab == EntryKind.prayer && answered.isNotEmpty) ...[
                        const SectionLabel('Answered'),
                        for (final e in answered) _EntryTile(entry: e),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    ));
  }

  Widget _empty(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Text(
            _tab == EntryKind.prayer
                ? '${AppScope.of(context).passageText(_emptyRef)}\n— ${_emptyRef.label}'
                : 'A private place to write. Nothing here leaves this phone.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
      );
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry});
  final JournalEntry entry;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    Person? person;
    for (final p in app.state.people) {
      if (p.id == entry.personId) person = p;
    }
    final scheme = Theme.of(context).colorScheme;
    final meta = [
      formatShortDate(entry.createdAt),
      if (person != null) person.name,
      if (entry.isAnswered) 'answered ${formatShortDate(entry.answeredAt!)}',
    ].join(' · ');

    return InkWell(
      onTap: () => _actions(context, app, person),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(entry.text,
                style: TextStyle(
                  fontSize: 16,
                  color: entry.isAnswered ? scheme.onSurfaceVariant : scheme.onSurface,
                )),
            const SizedBox(height: 4),
            Text(meta, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }

  Future<void> _actions(BuildContext context, AppController app, Person? person) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (entry.kind == EntryKind.prayer)
              TextRow(entry.isAnswered ? 'Mark as still praying' : 'Mark answered',
                  onTap: () => Navigator.pop(c, 'answer')),
            if (person != null)
              TextRow(ReachOut.textLabel(person), onTap: () => Navigator.pop(c, 'text')),
            TextRow('Edit', onTap: () => Navigator.pop(c, 'edit')),
            TextRow('Delete', dim: true, onTap: () => Navigator.pop(c, 'delete')),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    switch (choice) {
      case 'answer':
        await app.update((s) => s.upsertEntry(entry.isAnswered
            ? entry.copyWith(clearAnswered: true)
            : entry.copyWith(answeredAt: app.now())));
      case 'text':
        final result = await ReachOut.text(person!, Drafts.checkIn(person));
        if (result == ReachResult.openedDraftCopied && context.mounted) {
          toast(context, 'Draft copied — paste it in ${person.messenger.label}');
        }
      case 'edit':
        final text = await promptText(context,
            title: 'Edit', initial: entry.text, multiline: true);
        if (text != null && text.isNotEmpty) {
          await app.update((s) => s.upsertEntry(entry.copyWith(text: text)));
        }
      case 'delete':
        if (await confirm(context,
            title: 'Delete this entry?',
            message: 'It will be removed from this phone. This cannot be undone.',
            action: 'Delete')) {
          await app.update((s) => s.removeEntry(entry.id));
        }
    }
  }
}
