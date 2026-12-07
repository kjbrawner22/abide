# Abide

A quiet, faith-centered home for your phone. Abide keeps distracting apps
paused during the times you choose — Night Watch, Sabbath, morning prayer —
and when you reach for one anyway, offers a short **Pause**: a passage, a
minute to pray, or someone to call or text. You can always continue.

> "Abide in me, and I in you." — John 15:4, KJV

Design decisions and the reasoning behind them: [docs/design.md](docs/design.md).
Android device test log: [docs/android-device-test.md](docs/android-device-test.md).

![Abide on Android: home, the Pause, a texting draft, partner PIN, prayer, evening prayer, window editor, people](docs/screenshots/overview.png)

### Scripture study

![Study notes: verses selected with the note panel below, a phrase long-pressed, writing with the keyboard up, and the Finish screen](docs/screenshots/study.png)

In the reader, tap a verse to write about it; tap more to widen the range.
Long-press for just a phrase, or note the whole chapter. The text stays
readable above the panel. **Finish** gathers every note in Bible order, adds an
optional reflection, and saves them together.
[More](docs/study-plan.md).

### In your Obsidian vault

![The study as an Obsidian note, an earlier note shown in the reader, the prayer list in Abide, and the prayer list in Obsidian](docs/screenshots/obsidian.png)

A study becomes one Markdown note: verses and phrases quoted, whole chapters by
reference, linked from that day's daily note. A dot in the reader marks what you
wrote last time. The prayer list lives in the vault too, one note per prayer.
[More](docs/obsidian-plan.md).

### Held notifications

<img src="docs/screenshots/peek-clear.png" width="300" alt="Held notifications, one being swiped away to clear">

During a window, notifications from paused apps wait until it ends. A peek
shows what's waiting; swipe one away (or *Clear all*) and it won't come back.
[More](docs/notifications-plan.md).

### Inbox

![Jotting from the Pause, the review card on the home screen, sorting the inbox, and the review schedule](docs/screenshots/inbox.png)

When something comes to mind, jot it down from the home screen or the Pause
(that counts as stepping away). On the days and time you choose, a card on the
home screen invites a review: each jot becomes a todo, done, or dropped. It's
never a notification, and it waits until quiet windows end. With a vault, it's
`Abide/Inbox.md` in the Tasks plugin's format. [More](docs/inbox-plan.md).

## Layout

```
packages/abide_core/   Pure Dart: quiet windows, rule engine, the Pause flow,
                       people & drafts, PIN hashing, Scripture lookup, daily
                       offices, persisted state. No Flutter, no I/O.
  test/vectors/        Rule cases shared by the Dart and Kotlin tests.
app/                   Flutter app.
  lib/screens/         Home (launcher), Pause, Pray, Office, Reader,
                       Journal, People, Sabbath, Windows, Settings, Onboarding.
  lib/platform/        One Dart interface; method-channel impl for phones,
                       demo impl for web previews and tests.
  assets/bible/        World English Bible + KJV (public domain), offline.
  assets/fonts/        Literata (SIL OFL) for Scripture.
  android/             Kotlin: launcher, accessibility service, app catalog,
                       rule evaluator (mirrors the Dart engine).
  ios/                 Swift: Screen Time plugin + four extensions
                       (see docs/ios-setup.md).
tool/build_bible.py    Rebuilds the Bible assets from eBible.org VPL files.
tool/make_icons.py     Draws the app icon for Android, iOS and web.
```

## Hard rules

1. **Emergency apps, Phone, Messages, Maps, Camera and Settings are never
   paused.** Emergency is checked before anything that can throw; engine
   errors fail *open*.
2. **Scripture is offered, never required.** No "read this to unlock".
3. **No push noise.** No streaks, badges, counts, or engagement notifications.
   Abide's only notifications are (a) on iOS, when the person taps "Pause with
   Abide" on a shield, and (b) on Android during quiet mode, one short alert
   standing in for an allowed app or someone on the People list.
4. **Nothing leaves the phone.** No account, no analytics, no internet
   permission, no automatic backups. Calls and texts open the phone's own apps
   with an editable draft; Abide never sends anything. The only copy that
   leaves is an encrypted export you make yourself. Checked live in
   *Settings → Your privacy*, and enforced on every release build by
   [tool/privacy_check.py](tool/privacy_check.py) in CI.
5. **The core never reads the clock.** Time is passed in, so the rules are
   deterministic and testable.

## Develop

Flutter is installed at `~/flutter`.

```bash
cd packages/abide_core && ~/flutter/bin/dart test
```

```bash
cd app && ~/flutter/bin/flutter test
```

```bash
cd app/android && ./gradlew :app:testDebugUnitTest
```

```bash
cd app && ~/flutter/bin/flutter build apk --debug
```

```bash
cd app && ~/flutter/bin/flutter run -d chrome
```

The web build is a preview: it uses a demo platform with sample apps and has a
"Preview the Pause" link on the home screen.

### Android on a device

Install the APK, then in onboarding (or Settings → Phone setup):
1. Turn on **Abide** under Accessibility (it reads only which app is in front).
2. Make Abide your **home screen**.

On Android 13+, an APK installed outside the Play Store can't have its
accessibility service turned on until you open *Settings → Apps → Abide → ⋮ →
Allow restricted settings*. Play Store installs don't need this. Reinstalling
or updating a sideloaded build can also switch the service off again.

Optional: keep the prayer list and journal in your **Obsidian vault** as
Markdown (Settings → Connect Obsidian vault). See
[docs/obsidian-plan.md](docs/obsidian-plan.md).

Optional, for holding notifications during windows: *Hold notifications*
(notification access) and *Quiet mode* (Do Not Disturb access), in onboarding
or Settings → Phone setup. Both are sideload-restricted like accessibility.
See [docs/notifications-plan.md](docs/notifications-plan.md).

Google Play reviews apps that use the Accessibility API for non-accessibility
purposes; the in-app disclosure and `res/values/strings.xml` description are
written for that declaration.

### iOS

See [docs/ios-setup.md](docs/ios-setup.md). Requires a Mac, a real device, and
Apple's Family Controls entitlement for distribution.

## License

Abide's code is released under the [MIT License](LICENSE).

Bundled content keeps its own terms:
- **World English Bible** and **King James Version** text: public domain
  (via [eBible.org](https://ebible.org); "World English Bible" is a trademark of
  eBible.org). The KJV is under Crown patent in the United Kingdom.
- **Literata** typeface: SIL Open Font License 1.1
  ([app/assets/fonts/Literata-OFL.txt](app/assets/fonts/Literata-OFL.txt)).
