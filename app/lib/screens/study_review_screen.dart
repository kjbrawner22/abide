import 'dart:async';

import 'package:abide_core/abide_core.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../journal_store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/markdown_lite.dart';

/// The end of a study: every note in Bible order, a closing reflection, and
/// one commit for all of it. Pops `true` once committed or discarded.
class StudyReviewScreen extends StatefulWidget {
  const StudyReviewScreen({super.key});

  @override
  State<StudyReviewScreen> createState() => _StudyReviewScreenState();
}

class _StudyReviewScreenState extends State<StudyReviewScreen> {
  late final _reflection = TextEditingController(text: AppScope.read(context).studyDraft?.reflection ?? '');
  Timer? _debounce;
  bool _saving = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _reflection.dispose();
    super.dispose();
  }

  Future<void> _saveReflection() async {
    _debounce?.cancel();
    final app = AppScope.read(context);
    if ((app.studyDraft?.reflection ?? '') != _reflection.text) await app.setStudyReflection(_reflection.text);
  }

  Future<void> _edit(StudyNote n) async {
    final app = AppScope.read(context);
    final text = await promptText(context, title: n.anchor.label, initial: n.text, multiline: true, action: 'Save');
    if (text == null) return;
    if (text.trim().isEmpty) {
      await app.removeStudyNote(n.id);
    } else {
      await app.saveStudyNote(n.copyWith(text: text));
    }
  }

  Future<void> _remove(StudyNote n) async {
    if (await confirm(context,
        title: 'Delete this note?', message: 'Your note on ${n.anchor.label} will be removed.', action: 'Delete')) {
      if (mounted) await AppScope.read(context).removeStudyNote(n.id);
    }
  }

  Future<void> _commit() async {
    final app = AppScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    await _saveReflection();
    final vault = app.state.vault;
    try {
      final path = await app.commitStudy();
      messenger.showSnackBar(SnackBar(
        content: Text(vault == null ? 'Saved to your journal.' : 'Saved to ${path ?? 'your vault'}.'),
        action: vault == null || path == null
            ? null
            : SnackBarAction(label: 'Open', onPressed: () => app.platform.openInObsidian(vault.name, path)),
      ));
      navigator.pop(true);
    } on VaultWriteException {
      if (mounted) {
        setState(() => _saving = false);
        toast(context, 'Couldn\'t save to the vault. Your notes are kept here — try again.');
      }
    }
  }

  Future<void> _discard() async {
    final app = AppScope.read(context);
    final navigator = Navigator.of(context);
    if (await confirm(context,
        title: 'Discard this study?',
        message: 'All its notes will be deleted. This can\'t be undone.',
        action: 'Discard')) {
      await app.discardStudy();
      navigator.pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final draft = app.studyDraft;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final notes = draft?.sortedNotes ?? const <StudyNote>[];
    final vault = app.state.vault;
    final where = vault == null
        ? 'They\'ll be saved together in your journal.'
        : 'They\'ll be saved together as one note in "${vault.name}", ${vault.layout.studyFolder}, '
            'linked from today\'s daily note.';

    return Scaffold(
      appBar: AppBar(title: const Text('Finish study')),
      body: draft == null
          ? const SizedBox.shrink()
          : ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                  child: Text(draft.title, style: scriptureStyle(context, size: 24)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text('${notes.length} ${notes.length == 1 ? 'note' : 'notes'}. $where',
                      style: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                ),
                for (final n in notes) _NoteTile(note: n, onEdit: () => _edit(n), onDelete: () => _remove(n)),
                const SectionLabel('Reflection'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: TextField(
                    controller: _reflection,
                    minLines: 3,
                    maxLines: null,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) {
                      _debounce?.cancel();
                      _debounce = Timer(const Duration(milliseconds: 400), _saveReflection);
                    },
                    decoration: const InputDecoration(
                      hintText: 'A closing thought or prayer (optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                  child: FilledButton(
                    onPressed: _saving || (notes.isEmpty && _reflection.text.trim().isEmpty) ? null : _commit,
                    child: Text(vault == null ? 'Save to journal' : 'Save to Obsidian'),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: TextButton(onPressed: _saving ? null : _discard, child: const Text('Discard this study')),
                ),
              ],
            ),
    );
  }
}

class _NoteTile extends StatelessWidget {
  const _NoteTile({required this.note, required this.onEdit, required this.onDelete});
  final StudyNote note;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final a = note.anchor;
    final quote = a.isChapter
        ? null
        : a.isPhrase
            ? '“${a.quote}”'
            : [
                for (var v = a.startVerse!; v <= a.endVerse!; v++)
                  ?app.verseText(a.bookCode, a.chapter, v)
              ].join(' ');
    return InkWell(
      onTap: onEdit,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 8, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(a.label, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                  if (quote != null && quote.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2, bottom: 4),
                      child: Text(quote,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: scriptureStyle(context, size: 14)
                              .copyWith(fontStyle: FontStyle.italic, color: scheme.onSurfaceVariant)),
                    ),
                  MarkdownLite(note.text, style: TextStyle(fontSize: 16, height: 1.4, color: scheme.onSurface)),
                ],
              ),
            ),
            IconButton(tooltip: 'Delete note', icon: const Icon(Icons.close), onPressed: onDelete),
          ],
        ),
      ),
    );
  }
}
