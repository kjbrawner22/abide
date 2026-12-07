# Plan: an inbox for quiet windows

Goal: when something comes to mind during a quiet window ("email the elders",
"buy filters"), get it out of your head in a few seconds without opening
another app. Then deal with everything at an inbox review you schedule.

![Jotting from the Pause, the review card, sorting the inbox, the schedule](screenshots/inbox.png)

**Status (2026-12-06): built** as described below. Found while testing on the
emulator:
- The first jot starts the clock (it counts as a review), so the card doesn't
  appear behind the jot sheet.
- Inbox changes are queued, so quick jots can't overwrite each other.
- The jot sheet keeps the same text field as lines are added, so the keyboard
  stays up between jots.

## Decisions (2026-12-06)

| Question | Decision |
|---|---|
| Reminders | **A scheduled inbox review you configure, shown on the home screen and never pushed.** You pick the days of the week and a time: daily, weekly, or anything in between (e.g. Mon/Wed/Fri). At that time a review card appears on Abide's home screen, which is your launcher, so you see it the next time you pick up the phone. No notifications; hard rule 3 is unchanged. |
| Storage | **Obsidian, in the Tasks plugin's format.** With a vault: `Abide/Inbox.md`, checkboxes you can tick in either app. Without a vault: kept in Abide, and moved into the vault when one is connected (as journal entries are). |
| Capture | **The Pause and the home screen.** |
| Triage | **Inbox → todo, done, or drop.** Jots land in an Inbox. The review sorts each one. |

## How it works

1. **Jot.** A one-line sheet opens with the keyboard already up. Enter saves
   it, and the sheet stays open for the next thought. "Done" closes it.
   Nothing else to fill in: no date, no list, no tags.
   - **Home screen:** a "Jot something down" row in the Abide section.
   - **The Pause:** "Jot it down instead" next to *Pray for a minute*. Saving
     counts as stepping away (back home), because reaching for an app is
     often the thought itself trying to get out. On the work Pause it sits
     under "What is the next small step?".
2. **Out of sight.** The home screen shows no inbox count, only the row to
   jot. Counts work like badges, which Abide avoids.
3. **Review schedule** (Settings → Inbox review, also offered the first time
   you jot):
   - **Days:** chips for Mon–Sun, with presets *Every day*, *Weekdays*,
     *Weekly*, plus any mix in between.
   - **Time:** a time picker. Suggested default: every day at 7:30 AM.
   - **Off:** an option that turns the card off. The review can still be
     opened from the home screen's Inbox row.
   - The settings show the next review: "Next: Wednesday, 7:30 AM".
4. **The reminder is a card, not a notification.** From the scheduled time
   until the review is done, if the inbox has anything in it or a todo is due
   or overdue, a card sits under the time on the home screen: *"Inbox review ·
   whenever you're ready"*. Tapping it opens the review. If nothing is
   waiting, no card appears.
   - **During a quiet window**, the card waits until the window ends
     (followed through back-to-back windows, like held notifications). The
     schedule editor says so: "Wednesday's falls in Night Watch and will show
     at 7:00 AM."
   - **Missed reviews don't pile up.** The card stays until you open the
     review, and the next scheduled time doesn't add a second card.
   - **"Not now"** on the card hides it until the next scheduled review.
5. **Review.** Tapping the card, or the home screen's Inbox row (any time),
   opens:
   - **Inbox:** each jot shows three actions. **Todo** (with a day picker:
     *No date · Today · Tomorrow · Next review · Pick…*), **Done**, and
     **Drop**. Tapping the text edits it.
   - **Todo:** open todos, with overdue and due-today items first. Tick a
     checkbox to complete one.
   Opening the review clears the card.
6. **Due between reviews.** With a weekly review, a todo can fall due before
   the next one. On its day it appears on the home screen under the time
   ("Today: Call the plumber").

## Format (`Abide/Inbox.md`)

```markdown
## Inbox
- [ ] Email the elders about Sunday ➕ 2026-12-06
- [ ] Furnace filters ➕ 2026-12-06

## Todo
- [ ] Call the plumber 📅 2026-12-08 ➕ 2026-12-05
- [x] Return library books ➕ 2026-12-04 ✅ 2026-12-06
```

- These are the Tasks plugin's emoji fields: ➕ created, 📅 due, ✅ done. They
  are plain text, so the file reads fine without the plugin.
- **Abide owns the two headings and leaves the rest of the file alone.** Lines
  you add or edit in Obsidian are read back. A `- [ ]` anywhere under
  `## Todo` is a todo.
- **Every change is read, changed, then written:** Abide reads the file just
  before writing and edits only its own lines. A jot appends one line, so an
  open Obsidian editor can't lose it.
- **Done items stay checked in place.** Abide hides them after 7 days. Dropped
  items are deleted.
- **Daily note:** each review adds one line to that day's daily note, e.g.
  `- 07:32 — Inbox review: 2 to do, 1 done`. Each item is not copied there.

## Build

1. **Core (`abide_core`):**
   - A `Jot` model: id, text, created, due, done, and whether it is still in
     the inbox.
   - `InboxFormat` to parse and serialize the format above, round-tripping
     lines it doesn't recognise.
   - `ReviewSchedule` (days of the week, a time, on/off) with
     `nextReview(after, policy)`. It moves a time that lands inside a holding
     window to that window's end, and is pure and tested across DST changes.
   - `AbideState.jots` for when there is no vault, and
     `AbideState.reviewSchedule`.
2. **Capture:** `JotSheet` (a bottom sheet with an autofocused one-line field;
   Enter saves and keeps it open), opened from the home row and the Pause.
3. **Review screen:** Inbox and Todo sections, the day picker, edit, and
   swipe to drop (the same pattern as the peek list). Also the schedule
   editor in Settings.
4. **Storage:** `JournalStore` gains `loadJots`, `addJot` and `updateJot` for
   the local store and the vault, plus moving local jots in when a vault is
   connected.
5. **No native work.** The home screen already re-renders every minute
   (`_minuteTicker`), so the card shows from `ReviewSchedule` and the review's
   "last done" time. No alarm, no boot receiver, no notification channel, and
   no new permissions.
6. **Docs:** a README section and screenshots. Hard rule 3 is unchanged.

iOS later: Abide isn't the launcher on iOS, so the card shows when you open
Abide. A home-screen widget (WidgetKit) could show the card there instead,
still without notifications.
