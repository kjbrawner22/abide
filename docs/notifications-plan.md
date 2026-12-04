# Plan: holding notifications during quiet windows

Goal: during a window, only allowed apps (and the people you love) can reach
you. Everything else waits quietly until the window ends, with a few
deliberate "peeks" in between.

## Decisions (2026-12-03)

| Question | Decision |
|---|---|
| What a peek reveals | **Everything held** at that moment — like checking the mail. |
| Peeks per window | **3** by default, per window occurrence, adjustable 0–5. Firm windows default to 1; with-a-friend windows need the partner PIN per peek. Unused peeks don't carry over. |
| Held count on home | **No count.** "Notifications held until 7:00 AM · 2 peeks left." |
| Sound | **Fully silent** via Do Not Disturb; allowed apps and People get one gentle Abide alert instead of their own. |
| People | **Always break through**, even from paused apps (e.g. Mom on WhatsApp). |
| Prayer & reading | **Quiet while praying and reading** (Android, on by default): while Morning/Midday/Evening prayer, Pray, Scripture or the journal is open and Abide is in front, quiet mode is on and everything is held except calls, alarms, emergency apps and People. Renewed every minute (2-minute lease, so it lapses if Abide dies); held items return within seconds of leaving, silently. |
| Messaging apps | **A "Messaging" category** (Signal, WhatsApp, Telegram, Messenger, Slack…) that windows don't pause. During every holding window **only People notify** from them; other chats wait quietly until the window ends. Per-window opt-out: *Messaging apps: only People notify*. The default Messages app is unchanged (essential, always delivered). |

## What "allowed" means

No new list. A notification is **delivered** if its app would open without a
Pause right now: essentials, the window's *Always allowed here* list,
categories the window doesn't pause, the global exceptions, or an active
Continue pass. Otherwise it is **held** — unless it's from someone on the
People list, which **breaks through**. Calls always ring; alarms always sound.

## Android design

Three pieces, all switched on together by a per-window setting
**Notifications: Hold from paused apps / Let all through** (default: hold for
Night Watch, Sabbath, Work).

1. **An Abide mode (Do Not Disturb).** An `AutomaticZenRule` per window
   ("Abide · Night Watch"), turned on and off by Abide with
   `setAutomaticZenRuleState`. Policy: calls from anyone and repeat callers
   ring; alarms sound; everything else silent, no heads-up. On Android 15+ it
   shows up as a named Mode in Quick Settings, so the person can see why their
   phone is quiet. Needs **Do Not Disturb access**.

2. **A notification listener** (`NotificationListenerService`). For each
   notification posted during a window it asks the shared rule:
   - **Hold** → `snoozeNotification(key, untilWindowEnd)`. It vanishes from
     the shade and returns by itself when the window ends; tapping it still
     opens the app. Abide stores nothing about its content.
   - **Deliver / break through** → it's already in the shade, silently (DND).
     Abide posts one short **relay alert** on its own channel (allowed to
     bypass DND because Abide holds DND access): "Mom · WhatsApp". It times
     out after a few seconds so the shade isn't doubled; tapping it fires the
     original notification's intent.
   Needs **Notification access**.

3. **Peeks.** A quiet line on the home screen opens the peek screen:
   "Use 1 of 3 peeks?" → a plain list of everything held, read live from
   `getSnoozedNotifications()`. Opening one goes through the Pause if its
   app is paused. The list closes when you leave it; nothing is released early.
   **Clearing:** swipe one away (or "Clear all", after a confirm) and it won't
   come back when the hold ends. Android keeps a snoozed notification even
   when a listener cancels it, so Abide re-snoozes it for a second (quiet mode
   still on) and cancels it as it arrives. A notification that returns within
   a minute of clearing, or whose `when` is no later than the clear, is taken
   away; a newer one under the same key still comes through.

   <img src="screenshots/peek-clear.png" width="300" alt="A held notification being swiped away">

Both permissions are sideload-restricted on Android 13+ (same "Allow
restricted settings" step as accessibility), and both are optional: without
them Abide works exactly as today.

## iOS design

iOS gives apps no way to read, hide or count other apps' notifications, so
there are no peeks on iPhone. Instead:

- **Guided Focus setup**: "Set up a Focus for Night Watch" walks through
  creating a Focus with the window's schedule, allowed apps matching the
  window's allowlist, and People matching Abide's People list. iOS then
  silences and collects everything else itself.
- A **Focus filter** (`SetFocusFilterIntent`) lets Abide know when that Focus
  is on, so the home screen can say "Notifications held by Focus until 7:00".
- Honest copy: iPhone holds notifications, but can't limit peeking at them.

## Shared core (abide_core)

- `NotificationPolicy` on `QuietWindow`: `hold` (bool), `peeks` (int).
- `notificationDecision(app, sender, policy, now)` → `deliver | hold |
  breakThrough`, reusing `RuleEngine.decide` plus People matching (name or
  normalised phone number).
- `PeekLedger`: peeks used per window occurrence (keyed by window id + start
  time), persisted, reset each occurrence.
- New shared vectors so the Kotlin listener can't drift from the Dart rules.

## Spike results (2026-12-03, emulator, Android 16)

- **Snooze end re-alerts.** A snoozed notification is re-posted and alerts
  again when its snooze ends. → Abide's quiet mode stays on until every held
  notification has come back (+90 s), so they return silently.
- **Relay alert gets through.** Under the Abide mode, a message from Mom was
  silenced (`intercepted … !allowMessages`) but kept in the shade; Abide's
  relay was `not_intercepted … priorityApp` and played its sound.
- **Senders are readable.** MessagingStyle notifications carry
  `android.messages[].sender` / `sender_person`, and titles like
  "Family: Sam Rivera".
- **Found while testing:** snoozing an (auto-)group *summary* snoozes the whole
  group — including messages that should break through. Summaries are never
  snoozed.
- **Ending early:** re-snoozing an already-snoozed notification for a second
  brings it straight back (verified on Android 16). So whenever the rules or
  the prayer/reading focus change — ending work early, leaving Scripture,
  turning a window off — Abide re-checks everything it holds and releases
  what's no longer held within seconds (measured: 2–4 s), silently. Snoozes
  are still capped at 10 minutes and re-checked on return, as a backstop for
  phones that ignore the re-snooze. Quiet mode stays on only until the last
  held notification is back.

## Status

Built: core rules + vectors (Dart and Kotlin), Android quiet mode + listener +
relay, peek screen, home line, per-window settings, Settings/onboarding rows,
iOS Focus guide. Not built: the iOS Focus *filter* (Abide noticing the Focus
is on) — iPhone just shows the guide for now.

## Build order

1. **Spike (½–1 day, emulator):** does a snoozed notification re-alert when
   its snooze ends? Does the relay alert reliably bypass the Abide mode? How do
   messaging apps expose the sender (MessagingStyle `Person`, `EXTRA_TITLE`)?
2. Core model + tests + vectors.
3. Android: zen rule + listener (hold / deliver / relay).
4. Peek screen and home line; tier rules for peeks.
5. People break-through.
6. Onboarding step "Keep notifications quiet" (optional) and Settings rows.
7. iOS: guided Focus setup + Focus filter.

## Risks to watch

- Some apps re-post notifications every time they update (progress, media);
  the listener must snooze repeats without a storm of work.
- Ongoing notifications (music, navigation, calls) can't be snoozed and
  shouldn't be: always deliver `FLAG_ONGOING_EVENT`.
- The phone's own notices (`android`, System UI: security, storage, setup)
  are never held either. Found when an emulator keyboard notice was held.
- Work-profile / multi-user notifications appear under another user handle.
- Google Play: notification-listener use must be disclosed in the listing,
  like the accessibility service.
