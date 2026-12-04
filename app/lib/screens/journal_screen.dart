import 'package:abide_core/abide_core.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../journal_store.dart';
import '../reach_out.dart';
import '../widgets/common.dart';
import '../widgets/markdown_lite.dart';
import '../widgets/quiet_while_open.dart';

/// Prayer list and journal. Kept on this phone — or, once an Obsidian vault
/// is connected, as Markdown in the vault (edited in Obsidian).
class JournalScreen extends StatefulWidget {
  const JournalScreen({super.key});

  @override
  State<JournalScreen> createState() => _JournalScreenState();
}

final _emptyRef = Reference.parse('Philippians 4:6');

class _JournalScreenState extends State<JournalScreen> with WidgetsBindingObserver {
  EntryKind _tab = EntryKind.prayer;
  List<JournalEntry>? _entries;
  String? _error;

  JournalStore get _store => AppScope.read(context).journalStore;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Coming back from Obsidian: show what changed there.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  Future<void> _reload() async {
    try {
      final list = await _store.load();
      if (mounted) {
        setState(() {
          _entries = list;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Couldn\'t read the vault. Reconnect it in Settings.');
    }
  }

  Future<void> _run(Future<void> Function() change) async {
    try {
      await change();
    } on VaultWriteException {
      if (mounted) toast(context, 'Couldn\'t save — open it in Obsidian instead.');
    }
    await _reload();
  }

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
    await _run(() => _store.add(_tab, text, personId: personId));
  }

  Future<String?> _pickPerson(List<Person> people) => showModalBottomSheet<String>(
        context: context,
        builder: (c) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const SectionLabel('Link to someone? (optional)'),
              for (final p in people) TextRow(p.name, onTap: () => Navigator.pop(c, p.id)),
              TextRow('No one', dim: true, onTap: () => Navigator.pop(c)),
            ],
          ),
        ),
      );

  Future<void> _openTodayInObsidian() async {
    final app = AppScope.read(context);
    final v = app.state.vault!;
    await _openInObsidian(v.layout.dailyNotePath(app.now()));
  }

  Future<void> _openInObsidian(String path) async {
    final app = AppScope.read(context);
    final ok = await app.platform.openInObsidian(app.state.vault!.name, path);
    if (!ok && mounted) toast(context, 'Obsidian isn\'t installed on this phone.');
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final vault = app.state.vault;
    final entries = (_entries ?? const <JournalEntry>[])
        .where((e) => e.kind == _tab || (_tab == EntryKind.note && e.kind == EntryKind.study))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final open = entries.where((e) => !e.isAnswered).toList();
    final answered = entries.where((e) => e.isAnswered).toList();

    return QuietWhileOpen(
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Prayer list & journal'),
          actions: [
            if (vault != null && _tab == EntryKind.note)
              TextButton(onPressed: _openTodayInObsidian, child: const Text('Today in Obsidian')),
          ],
        ),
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
            if (vault != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(
                  _tab == EntryKind.prayer
                      ? 'In your "${vault.name}" vault, ${vault.layout.prayersFolder}'
                      : 'Added to your daily notes in "${vault.name}" (last two weeks shown)',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
            Expanded(
              child: _error != null
                  ? _message(context, _error!)
                  : _entries == null
                      ? const SizedBox.shrink()
                      : entries.isEmpty
                          ? _empty(context)
                          : RefreshIndicator(
                              onRefresh: _reload,
                              child: ListView(
                                padding: const EdgeInsets.only(bottom: 96),
                                children: [
                                  for (final e in _tab == EntryKind.prayer ? open : entries)
                                    _EntryTile(entry: e, onChanged: _reload, run: _run, openInObsidian: _openInObsidian),
                                  if (_tab == EntryKind.prayer && answered.isNotEmpty) ...[
                                    const SectionLabel('Answered'),
                                    for (final e in answered)
                                      _EntryTile(entry: e, onChanged: _reload, run: _run, openInObsidian: _openInObsidian),
                                  ],
                                ],
                              ),
                            ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _message(BuildContext context, String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ),
      );

  Widget _empty(BuildContext context) {
    final app = AppScope.of(context);
    return _message(
      context,
      _tab == EntryKind.prayer
          ? '${app.passageText(_emptyRef)}\n— ${_emptyRef.label}'
          : app.state.vault == null
              ? 'A private place to write. Nothing here leaves this phone.'
              : 'Notes you add here go into today\'s daily note in Obsidian.',
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({
    required this.entry,
    required this.onChanged,
    required this.run,
    required this.openInObsidian,
  });

  final JournalEntry entry;
  final Future<void> Function() onChanged;
  final Future<void> Function(Future<void> Function()) run;
  final Future<void> Function(String path) openInObsidian;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    Person? person;
    for (final p in app.state.people) {
      if (p.id == entry.personId) person = p;
    }
    final scheme = Theme.of(context).colorScheme;
    final note = entry.kind != EntryKind.prayer;
    final meta = [
      note && app.state.vault != null
          ? '${formatShortDate(entry.createdAt)}, ${formatTime(context, entry.createdAt)}'
          : formatShortDate(entry.createdAt),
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
            MarkdownLite(
              entry.text,
              style: TextStyle(
                fontSize: 16,
                height: 1.4,
                color: entry.isAnswered ? scheme.onSurfaceVariant : scheme.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Text(meta, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }

  Future<void> _actions(BuildContext context, AppController app, Person? person) async {
    final store = app.journalStore;
    final inVault = store is VaultJournalStore;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (entry.kind == EntryKind.prayer)
              TextRow(entry.isAnswered ? 'Mark as still praying' : 'Mark answered',
                  onTap: () => Navigator.pop(c, 'answer')),
            if (person != null) TextRow(ReachOut.textLabel(person), onTap: () => Navigator.pop(c, 'text')),
            if (inVault)
              TextRow('Open in Obsidian', onTap: () => Navigator.pop(c, 'obsidian'))
            else ...[
              TextRow('Edit', onTap: () => Navigator.pop(c, 'edit')),
              TextRow('Delete', dim: true, onTap: () => Navigator.pop(c, 'delete')),
            ],
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    switch (choice) {
      case 'answer':
        await run(() => store.setAnswered(entry, !entry.isAnswered));
      case 'text':
        final result = await ReachOut.text(person!, Drafts.checkIn(person));
        if (result == ReachResult.openedDraftCopied && context.mounted) {
          toast(context, 'Draft copied — paste it in ${person.messenger.label}');
        }
      case 'obsidian':
        await openInObsidian((store as VaultJournalStore).pathFor(entry));
      case 'edit':
        final text = await promptText(context, title: 'Edit', initial: entry.text, multiline: true);
        if (text != null && text.isNotEmpty) await run(() => store.edit(entry, text));
      case 'delete':
        if (await confirm(context,
            title: 'Delete this entry?',
            message: 'It will be removed from this phone. This cannot be undone.',
            action: 'Delete')) {
          await run(() => store.remove(entry));
        }
    }
  }
}
