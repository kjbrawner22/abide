import 'package:abide_core/abide_core.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/quiet_while_open.dart';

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

/// One chapter. Ends with a full stop, not an autoplay: "Next" is offered
/// quietly, "Close" is the primary action.
class ChapterScreen extends StatelessWidget {
  const ChapterScreen({super.key, required this.bookCode, required this.chapter});
  final String bookCode;
  final int chapter;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final bible = app.bible;
    final book = BookInfo.byCode(bookCode)!;
    final verses = bible?.chapter(bookCode, chapter) ?? const <Verse>[];
    final total = bible?.chapterCount(bookCode) ?? 0;
    final scheme = Theme.of(context).colorScheme;
    final title = bookCode == 'PSA' ? 'Psalm $chapter' : '${book.name} $chapter';
    final base = scriptureStyle(context, size: 19);

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
        children: [
          Text.rich(
            TextSpan(children: [
              for (final v in verses) ...[
                TextSpan(
                  text: '${v.number} ',
                  style: base.copyWith(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
                TextSpan(text: '${v.text} ', style: base),
              ]
            ]),
          ),
          const SizedBox(height: 40),
          Center(
            child: Text('End of $title.',
                style: TextStyle(color: scheme.onSurfaceVariant)),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
          if (chapter < total)
            TextButton(
              onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute(
                  builder: (_) => ChapterScreen(bookCode: bookCode, chapter: chapter + 1))),
              child: Text('Go on to ${bookCode == 'PSA' ? 'Psalm' : book.name} ${chapter + 1}'),
            ),
        ],
      ),
    );
  }
}
