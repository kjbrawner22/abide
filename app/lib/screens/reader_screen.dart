import 'package:abide_core/abide_core.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../widgets/common.dart';
import '../widgets/quiet_while_open.dart';
import 'chapter_screen.dart';
import 'study_review_screen.dart';

export 'chapter_screen.dart';

/// Offline Bible: books → chapters → a chapter with a clear end.
class ReaderScreen extends StatelessWidget {
  const ReaderScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return QuietWhileOpen(child: Scaffold(
      appBar: AppBar(title: Text(translations[app.state.translationId] ?? 'Scripture')),
      body: ListView(
        children: [
          if (app.studyDraft case final draft? when !draft.isEmpty) _StudyBanner(draft: draft),
          const SectionLabel('Old Testament'),
          for (final b in bibleBooks.take(39)) _bookRow(context, b),
          const SectionLabel('New Testament'),
          for (final b in bibleBooks.skip(39)) _bookRow(context, b),
          const SizedBox(height: 24),
        ],
      ),
    ));
  }

  Widget _bookRow(BuildContext context, BookInfo b) => TextRow(
        b.name,
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => _ChapterPicker(book: b))),
      );
}

/// A study in progress: pick up where you left off, or finish it.
class _StudyBanner extends StatelessWidget {
  const _StudyBanner({required this.draft});
  final StudySession draft;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final count = draft.sortedNotes.length;
    final last = draft.chapters.isEmpty ? null : draft.chapters.last;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
      decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Study in progress', style: Theme.of(context).textTheme.labelMedium),
          Text('${draft.title} · $count ${count == 1 ? 'note' : 'notes'}',
              style: Theme.of(context).textTheme.titleMedium),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (last != null)
                TextButton(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => ChapterScreen(bookCode: last.book, chapter: last.chapter))),
                  child: Text('Continue'),
                ),
              FilledButton.tonal(
                style: FilledButton.styleFrom(minimumSize: const Size(88, 40)),
                onPressed: () =>
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StudyReviewScreen())),
                child: const Text('Finish'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChapterPicker extends StatelessWidget {
  const _ChapterPicker({required this.book});
  final BookInfo book;

  @override
  Widget build(BuildContext context) {
    final count = AppScope.of(context).bible?.chapterCount(book.code) ?? 0;
    if (count == 1) {
      return ChapterScreen(bookCode: book.code, chapter: 1);
    }
    return Scaffold(
      appBar: AppBar(title: Text(book.name)),
      body: GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 64,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        ),
        itemCount: count,
        itemBuilder: (context, i) => InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => Navigator.of(context).pushReplacement(MaterialPageRoute(
              builder: (_) => ChapterScreen(bookCode: book.code, chapter: i + 1))),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border.all(color: Theme.of(context).colorScheme.outline),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text('${i + 1}'),
          ),
        ),
      ),
    );
  }
}
