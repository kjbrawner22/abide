# Abide — Design Decisions

Goal: keep technology out of the way, and when the phone and the person meet,
point gently toward Jesus and toward real people — never nag, never shame.

Success is measured as **less total phone time, including time in Abide**, and
people *keeping it on* — not engagement with the app.

## 1. The Pause (replaces "friction-based override")

When someone opens a blocked app during a quiet window, they see a short pause,
not a lockout.

```
┌──────────────────────────────────┐
│  Night Watch · until 7:00        │
│                                  │
│  "In peace I will both lie down  │
│   and sleep…"  — Psalm 4:8       │
│                                  │
│  What are you hoping to find?    │
│                                  │
│  [ Pray for a minute ]           │
│  [ Call Mom ]   [ Text Mom ]     │
│  [ Close ]                       │
│                                  │
│  Continue anyway (in 10s)        │
└──────────────────────────────────┘
```

- **Default friction:** ~10-second pause, then "Continue anyway" becomes
  available. Backing out is always one tap and is the visually primary action.
  (Research: an easy back-out is the most effective element; hard lockouts get
  disabled — see review sources.)
- **Scripture is offered, never required.** No "read this verse to unlock."
- Passage fits the window and time of day (Night Watch → evening Psalms,
  Sabbath → rest passages, morning → morning prayer).
- The reflection question is shown, not typed. No minimum-length answer.

### Call someone / Text someone

- The user keeps a short **People** list (picked during onboarding or from the
  prayer list): family, close friends, accountability partner.
- The pause suggests **one person**, rotating through the list, so the good
  choice takes one tap instead of a decision. Tapping the name swaps to someone else.
- **Call** opens the native dialer with the number (`tel:`). The dialer is an
  essential app and is never blocked.
- **Message with** (per person): Messages, Signal or WhatsApp. The button
  reads "Text Mom", "Signal Mom" or "WhatsApp Mom". Signal and WhatsApp open
  the chat by full international number (converted offline from the phone's
  region), sent straight to the installed app — never a browser — falling
  back to Messages if it isn't installed. Signal can't take a pre-written
  message, so Abide copies the draft for the person to paste.
- **Text** opens native Messages with an editable draft, e.g.
  "Thinking of you — how can I pray for you today?" Abide **never sends on its own**.
- During Night Watch, **Call is hidden by default** (nobody wants a 11:40 PM
  call); Text remains. Configurable.
- Contacts are picked with the system contact picker (iOS
  `CNContactPickerViewController`, Android `ACTION_PICK`) so Abide does not need
  full Contacts permission. Names and numbers are stored locally only.

### Stronger tiers (opt-in, per window)

| Tier | Behaviour | Typical use |
|---|---|---|
| Gentle (default) | 10s pause, then continue | Night Watch, workday |
| Firm | Longer pause (user-chosen, e.g. 5 min) | Morning prayer block |
| With a friend | Pause, then the partner's PIN | Sabbath, hard seasons |

## 2. Accountability partner

- Framed as **asking for help**, not reporting a violation.
- What the partner receives — drafted in the person's own Messages for them
  to send: "It's Jordan. I'm having a hard moment with my phone — would you
  pray for me?" Never which app or for how long.
- The partner can be the person suggested in Call/Text.

## 3. Sabbath

- Opens with what to *do* — rest, family, a Psalm, a walk — not a list of what
  is locked.
- Day is configurable (Saturday or Sunday; sunset-to-sunset optional later).

## 4. Ambient surfaces (the non-annoying way to point to Jesus)

- Home/lock-screen widget shows **one passage per office** (morning, midday,
  evening), not a new one every unlock.
- Home screen shows status in words ("Night Watch until 7:00"), **no usage
  stats, scores, or streaks**.

## 5. Every flow ends

- Readings and prayers have a clear end and a closing line pointing away from
  the screen. Evening office ends with "Put the phone down. Goodnight."
- No infinite content, no "next chapter" autoplay.

## 6. Work profile (added 2026-12-03)

"Whatever you do, work heartily, as for the Lord" (Colossians 3:23).

- A **Work** window (kind `work`) every install has. Started by hand from the
  home screen with **Begin work**, or put on a schedule in its editor.
- **Begin work**: Colossians 3:23–24, "What will you work on?", how long
  (until a time — the usual end, or any time via *Other time…* — or 25 min,
  1/2/4 hours), a one-line dedication. The last choice is remembered and
  preselected next time; a time already past today means tomorrow.
- **Per-window lists** (any window, not only Work): *Always allowed here*
  (whitelist) and *Always paused here* (blacklist), plus **Only allow the apps
  I choose** (pause everything else). Essentials still always open.
  Defaults for Work pause social, news, games, video and shopping — not
  browsers, which most work needs.
- **The Pause during work** shows a work passage (rotating hourly), "You set
  out to: …", a work question ("What is the next small step?"), *Pray for a
  minute* and **Back to work**. No call/text suggestions: trading one
  distraction for another isn't the point here.
- **End work** closes with Psalm 90:17 and "Leave the rest with Him. Rest
  now." Ending early needs the partner PIN only for a with-a-friend window.
- iOS: a second Apple picker for "allowed here"; only-allow uses Screen Time's
  shield-everything-except.

## 7. Hard rules (unchanged)

- Emergency apps, dialer, Messages and Maps are never blocked; engine errors
  fail open.
- No push notifications, red badges, streaks, or leaderboards.
- Local-first; no account required.

## 8. Validate before building the native layer

Two-week test with iOS Shortcuts ("When app opened" automation → passage +
Pray / Call / Text / Continue) plus a Focus mode, with 3–5 people. Daily questions:
1. Did it help today?
2. Did it ever feel like being scolded?

## Implementation status (2026-12-02)

Built:
- `abide_core`: `PauseFlow` (pause → continue | step away; firm and
  with-a-friend tiers), `PeopleRotation` + `Drafts`, `PinHasher`, curated
  passages per office/window, `Bible` + `Reference`, `AbideState` (JSON).
- Flutter app: every screen in this doc, onboarding, encrypted backup.
- Android: launcher, accessibility service, app catalog, Kotlin evaluator
  checked against the shared rule vectors.
- iOS: Screen Time plugin, monitor / shield / shield-action / widget
  extensions (written, not yet compiled — see ios-setup.md).

Changes from the earlier sketch:
- Changing or deleting a with-a-friend window, or removing the partner, asks
  for the partner's PIN; removing the partner turns those windows to Firm.
- Settings and Camera are essential on Android (nobody can be locked out of
  Settings, including turning Abide off).
- "Ask {partner} to pray" opens a draft the person sends; Abide never sends.
- iOS can't open the paused app after Continue; the shield is lifted and the
  Pause says "You can open it now."
