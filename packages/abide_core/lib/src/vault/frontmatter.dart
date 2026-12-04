/// Minimal Obsidian properties (YAML frontmatter) support: enough to read
/// and change single `key: value` lines without disturbing anything else in
/// the note — other properties, comments, and the body are left byte-for-byte.
class Frontmatter {
  const Frontmatter._();

  static final _open = RegExp(r'^---\r?\n');

  /// The properties block's lines (without the `---` fences), or null.
  static List<String>? _block(String md) {
    if (!_open.hasMatch(md)) return null;
    final lines = md.split('\n');
    for (var i = 1; i < lines.length; i++) {
      if (lines[i].trimRight() == '---') return lines.sublist(1, i);
    }
    return null;
  }

  /// Simple scalar properties (`key: value`), unquoted. Lists and nested
  /// values are returned as their raw text.
  static Map<String, String> read(String md) {
    final block = _block(md);
    if (block == null) return const {};
    final out = <String, String>{};
    for (final line in block) {
      final m = RegExp(r'^([A-Za-z0-9_\-]+):\s*(.*)$').firstMatch(line.trimRight());
      if (m == null) continue;
      out[m.group(1)!] = unquote(m.group(2)!.trim());
    }
    return out;
  }

  /// The note's text after the properties block.
  static String body(String md) {
    final block = _block(md);
    if (block == null) return md;
    final lines = md.split('\n');
    return lines.sublist(block.length + 2).join('\n').replaceFirst(RegExp(r'^\n+'), '');
  }

  /// Set one property, changing only that line (or adding it at the end of
  /// the block, or adding a block if there is none). [value] null clears it
  /// to `key:`.
  static String set(String md, String key, String? value) {
    final line = value == null || value.isEmpty ? '$key:' : '$key: $value';
    final block = _block(md);
    if (block == null) return '---\n$line\n---\n$md';
    final lines = md.split('\n');
    for (var i = 1; i <= block.length; i++) {
      if (RegExp('^${RegExp.escape(key)}:').hasMatch(lines[i])) {
        lines[i] = lines[i].endsWith('\r') ? '$line\r' : line; // keep CRLF notes CRLF
        return lines.join('\n');
      }
    }
    lines.insert(block.length + 1, lines[0].endsWith('\r') ? '$line\r' : line);
    return lines.join('\n');
  }

  static String unquote(String v) {
    if (v.length >= 2 &&
        ((v.startsWith('"') && v.endsWith('"')) || (v.startsWith("'") && v.endsWith("'")))) {
      return v.substring(1, v.length - 1).replaceAll(r'\"', '"');
    }
    return v;
  }

  static String quote(String v) => '"${v.replaceAll('"', r'\"')}"';
}
