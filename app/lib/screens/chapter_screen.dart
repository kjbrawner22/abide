import 'dart:async';

import 'package:abide_core/abide_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/markdown_lite.dart';
import 'study_review_screen.dart';

/// One chapter, for reading and for study. Tap a verse to take a note on it
/// (tap more verses to widen or narrow), long-press to pick an exact phrase,
/// or take a note on the whole chapter. The note panel sits below the text,
/// so the chapter stays readable while you write. Notes are kept on the
/// phone until the study is committed together ("Finish").
///
/// Ends with a full stop, not an autoplay: "Next" is offered quietly,
/// "Close" is the primary action.
class ChapterScreen extends StatefulWidget {
  const ChapterScreen({super.key, required this.bookCode, required this.chapter, this.continuingStudy = false});
  final String bookCode;
  final int chapter;

  /// Arrived here with "Go on to …" during a study: count this chapter in it.
  final bool continuingStudy;

  @override
  State<ChapterScreen> createState() => _ChapterScreenState();
}

enum _Panel { hidden, bar, editor }

class _ChapterScreenState extends State<ChapterScreen> {
  final _selection = SelectionListenerNotifier();
  final _editor = TextEditingController();
  final _editorFocus = FocusNode();
  final _recognizers = <int, TapGestureRecognizer>{};
  final _scroll = ScrollController();
  final _textKey = GlobalKey();
  double _lastInset = 0;

  StudyAnchor? _anchor;
  String? _noteId;
  Timer? _debounce;
  double? _panelHeight;
  List<PastStudyNote> _past = const [];

  /// Where each verse's number and text sit in the chapter's plain text
  /// (for mapping a selection back to verses).
  final _layout = <_VerseSpan>[];

  late AppController _app;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _app = AppScope.read(context);
  }
  String get _book => widget.bookCode;
  int get _chapter => widget.chapter;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (widget.continuingStudy) await _app.studyReadChapter(_book, _chapter);
      final past = await _app.pastStudyNotes();
      if (mounted) setState(() => _past = past.where((n) => n.anchor.isInChapter(_book, _chapter)).toList());
    });
  }

  @override
  void dispose() {
    _flush();
    _debounce?.cancel();
    _selection.dispose();
    _scroll.dispose();
    _editor.dispose();
    _editorFocus.dispose();
    for (final r in _recognizers.values) {
      r.dispose();
    }
    super.dispose();
  }

  // ---- Notes -----------------------------------------------------------------

  List<StudyNote> get _sessionNotes => [
        for (final n in _app.studyDraft?.notes ?? const <StudyNote>[])
          if (n.anchor.isInChapter(_book, _chapter) && n.text.trim().isNotEmpty) n
      ];

  StudyNote? _noteById(String? id) {
    for (final n in _app.studyDraft?.notes ?? const <StudyNote>[]) {
      if (n.id == id) return n;
    }
    return null;
  }

  void _onTyping(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _flush);
  }

  /// Saves what's in the editor to the study draft.
  void _flush() {
    _debounce?.cancel();
    final anchor = _anchor;
    if (anchor == null) return;
    final text = _editor.text;
    final existing = _noteById(_noteId);
    if (existing == null && text.trim().isEmpty) return;
    _noteId ??= _app.newId();
    unawaited(_app.saveStudyNote(existing?.copyWith(anchor: anchor, text: text) ??
        StudyNote(id: _noteId!, anchor: anchor, text: text, createdAt: _app.now())));
  }

  void _open(StudyAnchor anchor, {StudyNote? note, bool focus = false}) {
    _flush();
    _closeEmpty();
    setState(() {
      _anchor = note?.anchor ?? anchor;
      _noteId = note?.id;
      _editor.text = note?.text ?? '';
    });
    if (focus) {
      _editorFocus.requestFocus();
    } else {
      _editorFocus.unfocus();
    }
    _revealSoon();
  }

  /// Scrolls the chapter so the selected words sit in view above the panel.
  void _revealSoon() => WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());

  void _reveal() {
    final a = _anchor;
    if (!mounted || a == null || a.isChapter || !_scroll.hasClients) return;
    RenderParagraph? paragraph;
    void find(RenderObject o) {
      if (paragraph != null) return;
      if (o is RenderParagraph) {
        paragraph = o;
        return;
      }
      o.visitChildren(find);
    }

    final root = _textKey.currentContext?.findRenderObject();
    if (root == null) return;
    find(root);
    final p = paragraph;
    if (p == null) return;
    int? from;
    int? to;
    for (final s in _layout) {
      if (s.verse == a.startVerse) from = s.textStart + (a.isPhrase ? a.startChar! : 0);
      if (s.verse == a.endVerse) to = s.textStart + (a.isPhrase ? a.endChar! : s.text.length);
    }
    if (from == null || to == null || to <= from) return;
    final boxes = p.getBoxesForSelection(TextSelection(baseOffset: from, extentOffset: to));
    if (boxes.isEmpty) return;
    var rect = boxes.first.toRect();
    for (final b in boxes.skip(1)) {
      rect = rect.expandToInclude(b.toRect());
    }
    final viewport = RenderAbstractViewport.maybeOf(p);
    if (viewport == null) return;
    // Already fully in view? Leave the reader where they are.
    final top = viewport.getOffsetToReveal(p, 0.0, rect: rect).offset;
    final bottom = viewport.getOffsetToReveal(p, 1.0, rect: rect).offset;
    final now = _scroll.offset;
    if (now >= bottom && now <= top) return;
    final target = rect.height > _scroll.position.viewportDimension
        ? top
        : viewport.getOffsetToReveal(p, 0.15, rect: rect).offset;
    _scroll.animateTo(target.clamp(0.0, _scroll.position.maxScrollExtent),
        duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  /// A note left empty is dropped.
  void _closeEmpty() {
    final n = _noteById(_noteId);
    if (n != null && _editor.text.trim().isEmpty) unawaited(_app.removeStudyNote(n.id));
  }

  void _done() {
    _flush();
    _closeEmpty();
    _editorFocus.unfocus();
    setState(() {
      _anchor = null;
      _noteId = null;
      _editor.clear();
    });
  }

  Future<void> _delete() async {
    final id = _noteId;
    _debounce?.cancel();
    setState(() {
      _anchor = null;
      _noteId = null;
      _editor.clear();
    });
    _editorFocus.unfocus();
    if (id != null) await _app.removeStudyNote(id);
  }

  void _setAnchor(StudyAnchor? anchor) {
    if (anchor == null) {
      _done();
      return;
    }
    setState(() => _anchor = anchor);
    if (_noteById(_noteId) != null) _flush();
    _revealSoon();
  }

  /// Tap: open a verse's note, or select it — and while selecting, widen or
  /// narrow the selection.
  void _tapVerse(int v) {
    final current = _anchor;
    final notes = _sessionNotes.where((n) => !n.anchor.isChapter && n.anchor.covers(_chapter, v)).toList()
      ..sort((a, b) => (a.anchor.endVerse! - a.anchor.startVerse!) - (b.anchor.endVerse! - b.anchor.startVerse!));
    final other = notes.where((n) => n.id != _noteId).toList();
    final selecting = current != null && !current.isChapter;

    if (!selecting || (current.covers(_chapter, v) == false && other.isNotEmpty)) {
      if (other.isNotEmpty) {
        _open(other.first.anchor, note: other.first);
      } else {
        _open(StudyAnchor.verses(_book, _chapter, v));
      }
      return;
    }
    var start = current.startVerse!;
    var end = current.endVerse!;
    if (current.isPhrase) {
      // Tapping turns a phrase into whole verses.
      _setAnchor(StudyAnchor.verses(_book, _chapter, v < start ? v : start, v > end ? v : end));
      return;
    }
    if (v < start) {
      start = v;
    } else if (v > end) {
      end = v;
    } else if (start == end) {
      _setAnchor(null);
      return;
    } else if (v == start) {
      start++;
    } else if (v == end) {
      end--;
    } else {
      end = v;
    }
    _setAnchor(StudyAnchor.verses(_book, _chapter, start, end));
  }

  void _noteOnChapter() {
    final existing = _sessionNotes.where((n) => n.anchor.isChapter).toList();
    _open(StudyAnchor.chapters(_book, _chapter), note: existing.isEmpty ? null : existing.first, focus: true);
  }

  /// The long-pressed selection as a phrase anchor.
  StudyAnchor? _selectedPhrase() {
    final range = _selection.registered ? _selection.selection.range : null;
    if (range == null) return null;
    var a = range.startOffset;
    var b = range.endOffset;
    if (a > b) (a, b) = (b, a);
    if (a == b) return null;
    var start = _locate(a, atEnd: false);
    var end = _locate(b, atEnd: true);
    if (start == null || end == null) return null;
    // Snap to whole words, so a handle dropped mid-word doesn't clip it.
    final wordChar = RegExp(r"[\p{L}\p{N}'’]", unicode: true);
    final startText = _layout.firstWhere((s) => s.verse == start!.verse).text;
    var sc = start.char;
    while (sc > 0 && sc <= startText.length && wordChar.hasMatch(startText[sc - 1])) {
      sc--;
    }
    start = (verse: start.verse, char: sc);
    final endText = _layout.firstWhere((s) => s.verse == end!.verse).text;
    var ec = end.char;
    while (ec > 0 && ec < endText.length && wordChar.hasMatch(endText[ec]) && wordChar.hasMatch(endText[ec - 1])) {
      ec++;
    }
    end = (verse: end.verse, char: ec);
    if (end.verse < start.verse || (end.verse == start.verse && end.char <= start.char)) return null;
    final verses = {for (final s in _layout) s.verse: s};
    final parts = <String>[];
    for (var v = start.verse; v <= end.verse; v++) {
      final t = verses[v]?.text;
      if (t == null) continue;
      final from = v == start.verse ? start.char : 0;
      final to = v == end.verse ? end.char : t.length;
      if (to > from) parts.add(t.substring(from, to).trim());
    }
    final quote = parts.where((p) => p.isNotEmpty).join(' ');
    if (quote.isEmpty) return null;
    final whole = start.char == 0 && end.char >= (verses[end.verse]?.text.length ?? 0);
    if (whole) return StudyAnchor.verses(_book, _chapter, start.verse, end.verse);
    return StudyAnchor.phrase(_book, _chapter,
        startVerse: start.verse, startChar: start.char, endVerse: end.verse, endChar: end.char, quote: quote);
  }

  /// A plain-text offset → (verse, character in its text).
  ({int verse, int char})? _locate(int offset, {required bool atEnd}) {
    for (var i = 0; i < _layout.length; i++) {
      final s = _layout[i];
      if (offset < s.textStart) {
        // In the verse number (or marker): the verse's start, or the end of
        // the one before when this is where a selection ends.
        if (atEnd && i > 0) return (verse: _layout[i - 1].verse, char: _layout[i - 1].text.length);
        return (verse: s.verse, char: 0);
      }
      if (offset <= s.textStart + s.text.length) return (verse: s.verse, char: offset - s.textStart);
      if (offset < s.end) return (verse: s.verse, char: s.text.length); // the space after
    }
    if (_layout.isEmpty) return null;
    return (verse: _layout.last.verse, char: _layout.last.text.length);
  }

  // ---- Building ----------------------------------------------------------------

  TapGestureRecognizer _recognizer(int v) =>
      _recognizers.putIfAbsent(v, () => TapGestureRecognizer())..onTap = () => _tapVerse(v);

  /// How strongly each character of verse [v] is marked: 2 = the current
  /// selection, 1 = a note in this study, 0 = none.
  List<({int start, int end, int level})> _marks(int v, int length) {
    final levels = List<int>.filled(length, 0);
    void mark(StudyAnchor a, int level) {
      if (a.isChapter || !a.covers(_chapter, v)) return;
      final from = a.isPhrase && v == a.startVerse ? a.startChar!.clamp(0, length) : 0;
      final to = a.isPhrase && v == a.endVerse ? a.endChar!.clamp(0, length) : length;
      for (var i = from; i < to; i++) {
        if (levels[i] < level) levels[i] = level;
      }
    }

    for (final n in _sessionNotes) {
      mark(n.anchor, 1);
    }
    if (_anchor != null) mark(_anchor!, 2);
    final out = <({int start, int end, int level})>[];
    var i = 0;
    while (i < length) {
      var j = i;
      while (j < length && levels[j] == levels[i]) {
        j++;
      }
      out.add((start: i, end: j, level: levels[i]));
      i = j;
    }
    return out;
  }

  InlineSpan _chapterText(BuildContext context, List<Verse> verses) {
    final scheme = Theme.of(context).colorScheme;
    final base = scriptureStyle(context, size: 19);
    final numberStyle = base.copyWith(fontSize: 11, color: scheme.onSurfaceVariant);
    // Soft highlighter tints, so the words stay easy to read.
    final selected = scheme.primary.withValues(alpha: 0.22);
    final noted = scheme.primary.withValues(alpha: 0.10);
    final pastVerses = <int>{
      for (final n in _past)
        if (!n.anchor.isChapter)
          for (var v = n.anchor.startVerse!; v <= n.anchor.endVerse!; v++) v
    };

    _layout.clear();
    var offset = 0;
    final spans = <InlineSpan>[];
    for (final v in verses) {
      final start = offset;
      if (pastVerses.contains(v.number) && pastVerses.contains(v.number - 1) == false) {
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: _PastMark(onTap: () => _showPast(verse: v.number)),
        ));
        offset += 1;
      }
      final number = '${v.number} ';
      spans.add(TextSpan(text: number, style: numberStyle, recognizer: _recognizer(v.number)));
      offset += number.length;
      final textStart = offset;
      for (final m in _marks(v.number, v.text.length)) {
        spans.add(TextSpan(
          text: v.text.substring(m.start, m.end),
          style: m.level == 0 ? base : base.copyWith(backgroundColor: m.level == 2 ? selected : noted),
          recognizer: _recognizer(v.number),
        ));
      }
      offset += v.text.length;
      spans.add(TextSpan(text: ' ', style: base));
      offset += 1;
      _layout.add(_VerseSpan(verse: v.number, start: start, textStart: textStart, text: v.text, end: offset));
    }
    return TextSpan(children: spans);
  }

  String _quoteFor(StudyAnchor a) {
    if (a.isChapter) return 'The whole chapter';
    if (a.isPhrase) return '“${a.quote}”';
    return [
      for (var v = a.startVerse!; v <= a.endVerse!; v++)
        if (_app.verseText(_book, _chapter, v) case final t?) a.startVerse == a.endVerse ? t : '$v $t'
    ].join(' ');
  }

  void _showPast({int? verse}) {
    final notes = _past
        .where((n) => verse == null ? n.anchor.isChapter : (!n.anchor.isChapter && n.anchor.covers(_chapter, verse)))
        .toList()
      ..sort((a, b) => (b.date ?? DateTime(0)).compareTo(a.date ?? DateTime(0)));
    final vault = _app.state.vault;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              const SectionLabel('What you wrote before'),
              for (final n in notes)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [n.anchor.label, if (n.date != null) formatShortDate(n.date!), n.title].join(' · '),
                        style: Theme.of(c).textTheme.bodySmall?.copyWith(color: Theme.of(c).colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 4),
                      MarkdownLite(n.text, style: const TextStyle(fontSize: 16, height: 1.4)),
                      if (vault != null && n.path != null)
                        TextButton(
                          style: TextButton.styleFrom(padding: EdgeInsets.zero),
                          onPressed: () => _app.platform.openInObsidian(vault.name, n.path!),
                          child: const Text('Open in Obsidian'),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _finish() async {
    _flush();
    _closeEmpty();
    setState(() {
      _anchor = null;
      _noteId = null;
      _editor.clear();
    });
    _editorFocus.unfocus();
    final committed = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => const StudyReviewScreen()));
    if (committed == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final bible = app.bible;
    final book = BookInfo.byCode(_book)!;
    final verses = bible?.chapter(_book, _chapter) ?? const <Verse>[];
    final total = bible?.chapterCount(_book) ?? 0;
    final scheme = Theme.of(context).colorScheme;
    final title = _book == 'PSA' ? 'Psalm $_chapter' : '${book.name} $_chapter';
    final draft = app.studyDraft;
    final noteCount = draft?.sortedNotes.length ?? 0;
    final panel = _anchor != null ? _Panel.editor : (noteCount > 0 ? _Panel.bar : _Panel.hidden);
    final chapterNote = _sessionNotes.where((n) => n.anchor.isChapter).isNotEmpty;
    final pastChapter = _past.where((n) => n.anchor.isChapter).length;
    // Read above the Scaffold, which removes the keyboard from its body's insets.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (noteCount > 0) TextButton(onPressed: _finish, child: const Text('Finish')),
        ],
      ),
      body: LayoutBuilder(builder: (context, constraints) {
        final typing = keyboard > 0;
        if (keyboard != _lastInset) {
          _lastInset = keyboard;
          _revealSoon(); // the keyboard moved: keep the selection in view
        }
        final maxPanel = (constraints.maxHeight - 140).clamp(120.0, double.infinity);
        final preferred = _panelHeight ?? constraints.maxHeight * 0.42;
        final height = (typing ? (preferred > constraints.maxHeight * 0.55 ? preferred : constraints.maxHeight * 0.55) : preferred)
            .clamp(150.0, maxPanel);
        return Column(
          children: [
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
                children: [
                  Wrap(
                    spacing: 8,
                    children: [
                      ActionChip(
                        avatar: Icon(chapterNote ? Icons.edit_note : Icons.notes, size: 18),
                        label: Text(chapterNote ? 'Your note on $title' : 'Note on $title'),
                        onPressed: _noteOnChapter,
                      ),
                      if (pastChapter > 0)
                        ActionChip(
                          label: Text('Earlier notes ($pastChapter)'),
                          onPressed: () => _showPast(),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SelectionArea(
                    contextMenuBuilder: (context, state) => AdaptiveTextSelectionToolbar.buttonItems(
                      anchors: state.contextMenuAnchors,
                      buttonItems: [
                        ContextMenuButtonItem(
                          label: 'Add note',
                          onPressed: () {
                            final phrase = _selectedPhrase();
                            state.hideToolbar();
                            state.clearSelection();
                            if (phrase != null) _open(phrase, focus: true);
                          },
                        ),
                        ...state.contextMenuButtonItems,
                      ],
                    ),
                    child: SelectionListener(
                      selectionNotifier: _selection,
                      child: Text.rich(_chapterText(context, verses), key: _textKey),
                    ),
                  ),
                  const SizedBox(height: 40),
                  Center(child: Text('End of $title.', style: TextStyle(color: scheme.onSurfaceVariant))),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Close'),
                  ),
                  if (_chapter < total)
                    TextButton(
                      onPressed: () {
                        _flush();
                        _closeEmpty();
                        Navigator.of(context).pushReplacement(MaterialPageRoute(
                            builder: (_) => ChapterScreen(
                                bookCode: _book, chapter: _chapter + 1, continuingStudy: draft != null)));
                      },
                      child: Text('Go on to ${_book == 'PSA' ? 'Psalm' : book.name} ${_chapter + 1}'),
                    ),
                ],
              ),
            ),
            if (panel == _Panel.bar) _bar(context, draft!, noteCount),
            if (panel == _Panel.editor)
              SizedBox(
                height: height,
                child: _editorPanel(context, compact: typing, onDrag: (dy) {
                  setState(() => _panelHeight = (height - dy).clamp(150.0, maxPanel));
                }),
              ),
          ],
        );
      }),
    );
  }

  Widget _bar(BuildContext context, StudySession draft, int count) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Study · ${draft.title} · $count ${count == 1 ? 'note' : 'notes'}',
                  style: Theme.of(context).textTheme.bodyMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              FilledButton.tonal(
                style: FilledButton.styleFrom(minimumSize: const Size(88, 40)),
                onPressed: _finish,
                child: const Text('Finish'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _editorPanel(BuildContext context, {required bool compact, required void Function(double dy) onDrag}) {
    final scheme = Theme.of(context).colorScheme;
    final anchor = _anchor!;
    final hasNote = _noteById(_noteId) != null;
    return Material(
      color: scheme.surfaceContainerHigh,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      child: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: (d) => onDrag(d.delta.dy),
              child: Center(
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(color: scheme.outline, borderRadius: BorderRadius.circular(2)),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(anchor.label,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                  ),
                  if (hasNote)
                    IconButton(
                      tooltip: 'Delete note',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: _delete,
                    ),
                  TextButton(onPressed: _done, child: const Text('Done')),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: compact
                  ? Text(
                      _quoteFor(anchor),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: scriptureStyle(context, size: 14)
                          .copyWith(fontStyle: FontStyle.italic, color: scheme.onSurfaceVariant),
                    )
                  : ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 72),
                      child: SingleChildScrollView(
                        child: Text(
                          _quoteFor(anchor),
                          style: scriptureStyle(context, size: 15)
                              .copyWith(fontStyle: FontStyle.italic, color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ),
            ),
            if (!anchor.isChapter && !compact)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text('Tap verses to widen or narrow · long-press for a phrase',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              ),
            const Divider(height: 1),
            Expanded(
              child: TextField(
                controller: _editor,
                focusNode: _editorFocus,
                onChanged: _onTyping,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText: 'What is God showing you here?',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  contentPadding: EdgeInsets.fromLTRB(20, 12, 20, 12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VerseSpan {
  const _VerseSpan({required this.verse, required this.start, required this.textStart, required this.text, required this.end});
  final int verse;
  final int start;
  final int textStart;
  final String text;
  final int end;
}

/// A small mark before verses you wrote about in an earlier study.
class _PastMark extends StatelessWidget {
  const _PastMark({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Earlier note',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 6, 6, 6),
            child: Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary, shape: BoxShape.circle),
            ),
          ),
        ),
      );
}
