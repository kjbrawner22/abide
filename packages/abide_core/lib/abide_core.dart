/// Platform-independent core of Abide: quiet-window rules, the Pause, people,
/// Scripture lookup, daily rhythm and persisted state. No Flutter, no I/O.
library abide_core;

export 'src/inbox/inbox.dart';
export 'src/journal/journal.dart';
export 'src/pause/pause_flow.dart';
export 'src/pause/pin_hasher.dart';
export 'src/people/people.dart';
export 'src/people/phone_numbers.dart';
export 'src/rhythm/daily_rhythm.dart';
export 'src/rules/app_ref.dart';
export 'src/rules/quiet_window.dart';
export 'src/rules/notifications.dart';
export 'src/rules/rule_engine.dart';
export 'src/rules/work_length.dart';
export 'src/scripture/bible.dart';
export 'src/state/abide_state.dart';
export 'src/study/study.dart';
export 'src/vault/frontmatter.dart';
export 'src/vault/vault_formats.dart';
