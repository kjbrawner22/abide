# Android device test — 2026-12-02 (overnight)

Run on a dedicated emulator (`abide-test` AVD: Pixel 7 profile, Android 16 /
API 36, Google APIs image) during a real Night Watch window (~1:40–2:30 AM).
Accessibility and the home role were switched on with adb, as a person would
in Settings.

Screens: [screenshots/overview.png](screenshots/overview.png).

## Worked

| Flow | Result |
|---|---|
| Onboarding → home | Home shows "Night Watch · until 7:00 AM", night passage, Phone / Messages / Maps / Camera resolved to the right apps. |
| Open YouTube during Night Watch | Accessibility service brought Abide forward with the Pause within ~1s. |
| Continue (after 10s) | YouTube opened; stayed open through a 30-second recheck (pass honoured). |
| Close | Back to home. |
| Phone, Messages during Night Watch | Never paused; stayed open through rechecks. |
| Add someone (system contact picker) | Picked contact saved with name and number, no Contacts permission. |
| Pause with people at night | "Text Mom" shown, Call hidden. "Someone else" rotates. |
| Text Mom | Messages opened to Mom with the editable draft; nothing sent. |
| Pray for a minute | Quiet minute, progress line, then "Amen". |
| Partner + PIN | Partner chosen, PIN set twice; "With a friend" tier became selectable. |
| With-a-friend Pause | Continue → PIN pad; wrong PIN "2 tries left"; right PIN opened Chrome; stayed open. |
| Abide as home app | Android's role dialog; Home key and Close land on Abide's home. |
| Pass runs out mid-session | Chrome left open after a PIN-approved pass (2:05). At 2:20:54 the Pause appeared over Chrome by itself — the 30-second recheck caught the expiry. |
| Release APK (R8) | Pause still works after shrinking. 56 MB universal APK. |
| Dark mode, 150% font | Layouts reflow; no overflow. |

## Bugs found and fixed

1. **"Home screen set ✓" when it wasn't.** Package visibility hid other
   launchers, so Abide thought it was the only home app. Now uses
   `RoleManager.isRoleHeld(ROLE_HOME)` and declares a HOME `<queries>` entry.
2. **Home button left you deep in a screen** (e.g. Scripture). Home presses
   now pop to the home screen, and closing a Pause that way is recorded.
3. **Flutter logo icon and white splash.** Replaced with Abide's cross icon
   (adaptive + monochrome) and a plain paper/night launch background.
4. **Onboarding never showed permission changes** after returning from
   Settings. Now refreshes on resume.
5. **Lower-case passage starts** ("when I remember…"). Capitalised for display.
6. **Solid-black selected chips.** Now a light olive tint.

## Notes for real devices

- **Restricted settings (Android 13+).** A sideloaded APK's accessibility
  service is greyed out until *App info → ⋮ → Allow restricted settings*.
  Onboarding now says so and links to App info. Reinstalling a sideloaded build
  switched the service off again.
- The first contact pick after install returned nothing once (picker result
  arrived empty); two later attempts worked. Not reproduced; watch for it.
- Low-memory devices may kill Abide's process; Android restarted the
  accessibility service by itself and the Pause kept working.

## Not tested here

- Sabbath (it was Wednesday) — covered by unit and widget tests.
- iOS — needs a Mac (docs/ios-setup.md).

## Notifications — 2026-12-03

Work session with "Only allow the apps I choose", Abide's quiet mode and
notification listener granted. Test notifications posted with
`cmd notification post`.

| Flow | Result |
|---|---|
| Begin work | Quiet mode on at once (`zen_mode=1`), DND icon in the status bar. |
| Notification from a paused app | Snoozed ~10 ms after posting; never reached the shade. |
| Message from Mom (on People) | Stayed in the shade, silenced by quiet mode; Abide's relay alert played (`not_intercepted … priorityApp`, beep). |
| Home line | "Notifications held until 3:41 PM · 3 peeks left" — no count. |
| Peek | Confirm "Use 1 of 3 peeks?", then the held "Flash sale" listed. |
| End work early (15:18:54) | Held notification returned at 15:28:06, silently (`intercepted`); quiet mode off at 15:30:03. |

Bug found and fixed: snoozing an auto-group summary snoozed the whole group,
including a message that should have broken through. Summaries are no longer
snoozed.
