# Plan: journal and prayers in an Obsidian vault

Goal: Abide's prayer list and journal live in the person's Obsidian vault as
plain Markdown, edited in Obsidian's own editor, without Abide ever touching
the network.

![A study and the prayer list in Abide and in Obsidian](screenshots/obsidian.png)

## Decisions (2026-12-03)

| Question | Decision |
|---|---|
| Journal notes | Appended to the **daily note** (Daily notes settings, default `YYYY-MM-DD.md`) under an `## Abide` heading. |
| Prayers | **One note per prayer** in `Abide/Prayers/`, with properties; a Bases view lists them. |
| Editing | **Write in Obsidian.** Abide does quick capture and shows notes formatted; "Open in Obsidian" hands off to Obsidian's editor. |
| Storage | **The vault replaces Abide's own journal** once connected — one copy, edits in either app show in both. Disconnecting leaves the files where they are. |
| Quiet | **Only for an Obsidian session opened from Abide**: notifications stay held while Obsidian is in front, ending when you leave it. |

## Privacy

- Still **no internet permission**. Abide reads and writes files in a folder
  the person picks; syncing is Obsidian Sync's / git's job.
- Privacy page and README say: "Your journal is stored in your Obsidian vault.
  It leaves the phone only if that vault syncs."
- `tool/privacy_check.py` is unchanged and must keep passing.

## Folder access

- **Android:** Storage Access Framework — `ACTION_OPEN_DOCUMENT_TREE` on the
  vault folder, persisted permission. The vault must be in device storage
  (where Obsidian Sync keeps it on Android), not Obsidian's private app
  storage. Abide confirms it's a vault by finding `.obsidian/`.
- **iOS:** `UIDocumentPickerViewController` for a folder ("On My iPhone ›
  Obsidian" or iCloud Drive › Obsidian), kept as a security-scoped bookmark.
- Vault name for links = the vault folder's name. Reads the vault's
  `.obsidian/daily-notes.json` for the daily-note folder and date format
  (defaults: vault root, `YYYY-MM-DD`).
- All file work off the Android main thread (see the ANR fix).

## Formats

**Prayer** — `Abide/Prayers/<title>.md`:

```markdown
---
type: prayer
created: 2026-12-03
answered:
person: "[[Mom]]"
tags: [prayer]
---
Mom's surgery on Friday — peace for her and wisdom for the doctors.
```

- File name from the first line, made filesystem-safe; a suffix if taken.
- Marking answered sets `answered: 2026-12-10` — Abide changes only that
  property, never the body.
- `Abide/Prayer list.base`: a Bases view with "Still praying" (no `answered`)
  and "Answered" tabs, created once and never overwritten.

**Journal** — today's daily note, e.g. `2026-12-03.md`:

```markdown
## Abide

- 09:15 — Grateful for a quiet morning. [[Mom]] seemed brighter.
- 21:40 — Hard day at work; gave it back to Him.
```

- Abide appends a bullet to the `## Abide` section (creating the note or the
  section if missing) and never edits other parts of the note.
- People become `[[Name]]` links (only for people on the People list).

## Keeping both apps in step

- The vault is the source of truth: Abide re-reads the files when the prayer
  list or journal opens and on returning from Obsidian.
- Writes are minimal and re-read first: read → change one property or append
  one line → write; if the file changed in between, retry once, else show
  "Couldn't save — open in Obsidian".
- Prayers Abide can't parse (no `type: prayer`) are ignored, not touched.

## Editing and quiet

- Journal screen: quick-add field, entries rendered as Markdown (local
  rendering only, remote images never loaded), "Open in Obsidian" on each
  prayer and on today's daily note (`obsidian://open?vault=…&file=…`).
- Quiet while in Obsidian: opening Obsidian from Abide starts a focus tied to
  Obsidian (`md.obsidian`); the accessibility service renews it while
  Obsidian is in front and ends it the moment another app comes forward.
  Held notifications then return within seconds (existing release path).

## Moving to the vault

On connecting: "Move your N prayers and journal entries into the vault?"
Prayers → prayer notes; journal entries → appended to the daily note of the
day they were written. Once written and read back, they're removed from
Abide's own storage. Settings and People stay in Abide.

## Build phases

1. **Core (pure Dart, tested):** prayer note read/write (frontmatter), daily
   note append, file naming, Bases file, daily-notes config parsing; golden
   tests against sample notes.
2. **Android vault bridge:** pick folder, list/read/write/create via
   `DocumentFile`, off the main thread; vault check and name.
3. **JournalStore:** `LocalJournalStore` (today) and `VaultJournalStore`;
   journal screen uses whichever is active.
4. **Journal screen:** Markdown rendering, quick capture, Open in Obsidian.
5. **Settings + migration:** connect/disconnect, subfolder, move entries.
6. **Quiet in Obsidian** (accessibility-renewed focus).
7. **Privacy page, README, iOS folder bookmark** (uncompiled).
8. **Verify:** emulator with a vault folder; copy the generated files into a
   scratch vault to open in desktop Obsidian and check the format.

## Status (2026-12-03): built and tested on the emulator with Obsidian 1.15.1

Verified on Android 16 with the real Obsidian app and a test vault
(`Documents/TestVault`, daily notes in `Daily/`):

- Connected via the system folder picker; an existing Abide prayer moved into
  `Abide/Prayers/` with the right properties; `Abide/Prayer list.base` created.
- A journal note from Abide landed in `Daily/2026-12-03.md` under `## Abide`,
  with `[[Mom]]` linked.
- Obsidian showed the prayer's properties (created as a date, tags) and the
  Bases view rendered: "Still praying" listed both prayers with the person;
  after "Mark answered" in Abide, the prayer moved to "Answered".
- An edit typed in Obsidian's editor appeared in Abide's journal.
- "Open in Obsidian" / "Today in Obsidian" opened the right notes. Once, on
  Obsidian's first load, it opened a blank tab instead of a just-created
  note; every later attempt (including a brand-new prayer) opened correctly.
- Quiet followed Obsidian: on while it was in front, off ~27 s after switching
  to another app.

Fixed after first testing: during a window that pauses Obsidian (e.g. Night
Watch), opening it from the prayer list could still show the Pause. Abide's own
window settling after the hand-off counted as "back in Abide" and ended the
lease before Obsidian appeared. Now the lease ends only after Obsidian has been
seen, an expired lease is never renewed, and the app opened from Abide is
never paused while its lease lasts. Opening Obsidian any other way is still
paused as usual.

Not done: the iOS folder bookmark is written but not compiled.
