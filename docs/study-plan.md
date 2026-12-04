# Scripture study notes

Read a chapter, write beside the text, and commit the whole study at once.

![Selecting verses, a phrase, writing, and finishing a study](screenshots/study.png)

## Decisions (2026-12-04)

| Question | Decision |
|---|---|
| Where a study goes | **One note per study** in the vault's `Abide/Study/` (e.g. `2026-12-04 John 3–4.md`), linked from that day's daily note. Without a vault, one entry in Abide's journal (Notes tab). |
| Editor | **A panel below the text.** The chapter stays scrollable above it; drag the handle to resize. |
| Past notes | **Shown quietly.** A small dot before verses written about in earlier studies (tap to read), and "Earlier notes" for chapter notes. |
| Quoting | **A chapter or more: reference only.** Verses and phrases: the quoted text under its reference. |

## Using it

- **Tap a verse** to select it. Tap more verses to widen; tap an end to
  narrow; tap the only selected verse to let go.
- **Long-press** for an exact phrase (drag the handles; it snaps to whole
  words), then **Add note** in the selection menu. Phrases may cross verses.
- **Note on John 3** (above the text) for the whole chapter.
- Tapping a verse that already has a note in this study reopens it.
- **Go on to John 4** keeps the same study; the reader's book list shows
  "Study in progress" with Continue and Finish.
- **Finish** shows every note in Bible order with its passage, a closing
  reflection, then **Save to Obsidian** / **Save to journal**, or discard.

Drafts are saved on the phone as you type (a study survives closing the app)
and never leave it until committed.

## Format

```markdown
---
type: study
date: 2026-12-04
passages: ["John 3"]
translation: WEB
tags: [study]
---
## John 3
Nicodemus comes at night — and leaves with John 3:16.

## John 3:3–4
> **3** Jesus answered him, “Most certainly I tell you, …”
> **4** Nicodemus said to him, “How can a man be born …”

Born anew — not by trying harder, but from above.

## John 3:8
> wind blows where it wants

The Spirit is not mine to control.

## Reflection
Lord, breathe new life in me.
```

Each note is a `## Reference` section, so Abide reads studies back (for the
dots beside the text) from the same files Obsidian shows. Other headings in a
note stay part of it. Phrase positions aren't stored in the file: an earlier
phrase note marks its whole verse.

Core: `packages/abide_core/lib/src/study/study.dart` (anchors, session,
Markdown). UI: `app/lib/screens/chapter_screen.dart`, `study_review_screen.dart`.

## Fixed along the way

Opening Obsidian from Abide (a study's "Open", or the prayer list) during a
window that pauses Obsidian could still show the Pause: Abide's own
accessibility events — fired from the background as a route or message
closed — were taken as "back in Abide" and ended Obsidian's pass. The pass
now ends when Abide's screen actually resumes (`MainActivity.onResume`), and
Abide's own accessibility events are ignored.
