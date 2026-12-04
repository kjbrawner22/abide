import 'package:material_ui/material_ui.dart';

/// Just enough Markdown for journal entries and prayers written in Obsidian:
/// paragraphs, headings, bullets, quotes, **bold**, *italic*, `code`,
/// [[wiki links]] and [links](…) (shown as their text). Never loads images or
/// anything from the network — embeds show as their name.
class MarkdownLite extends StatelessWidget {
  const MarkdownLite(this.source, {super.key, this.style});
  final String source;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final base = style ?? DefaultTextStyle.of(context).style;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final blocks = <Widget>[];
    for (final raw in source.replaceAll('\r', '').trim().split('\n')) {
      final line = raw.trimRight();
      if (line.isEmpty) {
        if (blocks.isNotEmpty) blocks.add(const SizedBox(height: 6));
        continue;
      }
      final heading = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(line);
      final bullet = RegExp(r'^\s*(?:[-*+]|\d+\.)\s+(?:\[( |x|X)\]\s+)?(.*)$').firstMatch(line);
      final quote = RegExp(r'^>\s?(.*)$').firstMatch(line);
      if (heading != null) {
        blocks.add(Text.rich(_inline(heading.group(2)!, base.copyWith(fontWeight: FontWeight.w600))));
      } else if (quote != null) {
        blocks.add(Container(
          padding: const EdgeInsets.only(left: 10),
          decoration: BoxDecoration(border: Border(left: BorderSide(color: muted, width: 2))),
          child: Text.rich(_inline(quote.group(1)!, base.copyWith(color: muted))),
        ));
      } else if (bullet != null) {
        final checked = bullet.group(1);
        final mark = checked == null ? '•' : (checked.trim().isEmpty ? '☐' : '☑');
        blocks.add(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 18, child: Text(mark, style: base)),
          Expanded(child: Text.rich(_inline(bullet.group(2)!, base))),
        ]));
      } else {
        blocks.add(Text.rich(_inline(line, base)));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: blocks);
  }

  static final _token = RegExp(
    r'!?\[\[([^\]|#]+)(?:#[^\]|]*)?(?:\|([^\]]+))?\]\]' // [[Note]] / [[Note|alias]] / ![[embed]]
    r'|!?\[([^\]]*)\]\([^)]*\)' // [text](url) / ![alt](img)
    r'|\*\*([^*]+)\*\*|__([^_]+)__' // bold
    r'|\*([^*]+)\*|_([^_]+)_' // italic
    r'|`([^`]+)`', // code
  );

  static TextSpan _inline(String text, TextStyle style) {
    final spans = <InlineSpan>[];
    var last = 0;
    for (final m in _token.allMatches(text)) {
      if (m.start > last) spans.add(TextSpan(text: text.substring(last, m.start)));
      if (m.group(1) != null) {
        spans.add(TextSpan(text: (m.group(2) ?? m.group(1))!.trim(), style: const TextStyle(fontWeight: FontWeight.w500)));
      } else if (m.group(3) != null) {
        spans.add(TextSpan(text: m.group(3), style: const TextStyle(decoration: TextDecoration.underline)));
      } else if (m.group(4) != null || m.group(5) != null) {
        spans.add(TextSpan(text: m.group(4) ?? m.group(5), style: const TextStyle(fontWeight: FontWeight.w600)));
      } else if (m.group(6) != null || m.group(7) != null) {
        spans.add(TextSpan(text: m.group(6) ?? m.group(7), style: const TextStyle(fontStyle: FontStyle.italic)));
      } else if (m.group(8) != null) {
        spans.add(TextSpan(text: m.group(8), style: const TextStyle(fontFamily: 'monospace')));
      }
      last = m.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return TextSpan(style: style, children: spans);
  }
}
