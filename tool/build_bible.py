#!/usr/bin/env python3
"""Convert an eBible.org verse-per-line (VPL) text file into Abide's compact
Bible asset.

Usage:
    python3 -I tool/build_bible.py <vpl.txt> <translation-id> <display-name> <out.json>

Output shape (kept small so the whole Bible ships offline):
    {"id": "web", "name": "World English Bible",
     "books": [{"code": "GEN", "chapters": [["v1 text", "v2 text", ...], ...]}, ...]}

Verse N of a chapter is chapters[c-1][N-1]. Missing verses become "".
"""
import json
import re
import sys

LINE = re.compile(r"^([1-3A-Z][A-Z0-9]{2}) (\d+):(\d+) ?(.*)$")


def clean(text: str) -> str:
    text = text.replace("¶", "")          # KJV paragraph marks
    text = re.sub(r"\[([^\]]*)\]", r"\1", text)  # KJV italics brackets
    return re.sub(r"\s+", " ", text).strip()


def main(src, tid, name, out):
    books = {}
    order = []
    with open(src, encoding="utf-8") as f:
        for raw in f:
            raw = raw.rstrip("\n")
            if not raw.strip():
                continue
            m = LINE.match(raw)
            if not m:
                raise SystemExit(f"unrecognised line: {raw[:80]!r}")
            code, ch, vs, text = m.group(1), int(m.group(2)), int(m.group(3)), m.group(4)
            if code not in books:
                books[code] = {}
                order.append(code)
            books[code].setdefault(ch, {})[vs] = clean(text)

    result = {"id": tid, "name": name, "books": []}
    for code in order:
        chapters = []
        for ch in range(1, max(books[code]) + 1):
            verses = books[code].get(ch, {})
            chapters.append([verses.get(v, "") for v in range(1, max(verses or {0: 0}) + 1)])
        result["books"].append({"code": code, "chapters": chapters})

    with open(out, "w", encoding="utf-8") as f:
        json.dump(result, f, ensure_ascii=False, separators=(",", ":"))
    total = sum(len(c) for b in result["books"] for c in b["chapters"])
    print(f"{tid}: {len(order)} books, {total} verses -> {out}")


if __name__ == "__main__":
    if len(sys.argv) != 5:
        raise SystemExit(__doc__)
    main(*sys.argv[1:])
