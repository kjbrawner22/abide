import 'dart:async';
import 'dart:convert';

import 'package:abide_core/abide_core.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'journal_store.dart';
import 'platform/abide_platform.dart';

/// Persists [AbideState] on-device.
abstract class StateStore {
  Future<AbideState?> load();
  Future<void> save(AbideState state);
}

class PrefsStateStore implements StateStore {
  static const _key = 'abide.state.v1';

  @override
  Future<AbideState?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return null;
    try {
      return AbideState.fromJson(jsonDecode(raw) as Map<String, Object?>);
    } catch (e) {
      // A corrupt store must never brick the phone's home screen. Keep a copy
      // for recovery and start fresh.
      await prefs.setString('$_key.corrupt', raw);
      debugPrint('Abide: could not read saved state: $e');
      return null;
    }
  }

  @override
  Future<void> save(AbideState state) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(state.toJson()));
  }
}

class MemoryStateStore implements StateStore {
  MemoryStateStore([this.saved]);
  AbideState? saved;
  @override
  Future<AbideState?> load() async => saved;
  @override
  Future<void> save(AbideState state) async => saved = state;
}

typedef BibleLoader = Future<Bible> Function(String translationId);

Future<Bible> loadBundledBible(String id) async {
  final raw = await rootBundle.loadString('assets/bible/$id.json');
  return compute(_decodeBible, raw);
}

Bible _decodeBible(String raw) => Bible.fromJson(jsonDecode(raw) as Map<String, Object?>);

const translations = {'web': 'World English Bible', 'kjv': 'King James Version'};

/// App-wide state holder. Screens read [state] and call [update]; every
/// update is saved and pushed to the native enforcement layer.
class AppController extends ChangeNotifier {
  AppController({
    required this.platform,
    StateStore? store,
    BibleLoader? bibleLoader,
    this.pinHasher = const PinHasher(),
    DateTime Function()? now,
  })  : _now = now, // ignore: prefer_initializing_formals
        store = store ?? PrefsStateStore(),
        _loadBible = bibleLoader ?? loadBundledBible;

  final AbidePlatform platform;
  final StateStore store;
  final BibleLoader _loadBible;
  final PinHasher pinHasher;

  static const engine = RuleEngine();
  static const rhythm = DailyRhythm();
  static const rotation = PeopleRotation();

  AbideState _state = AbideState.initial();
  AbideState get state => _state;

  bool _loaded = false;
  bool get loaded => _loaded;

  Bible? _bible;
  Bible? get bible => _bible;

  List<InstalledApp> _apps = const [];
  List<InstalledApp> get apps => _apps;

  Map<Essential, String> _essentials = const {};
  Map<Essential, String> get essentials => _essentials;

  BlockingStatus _status = const BlockingStatus(supported: false, authorized: false);
  BlockingStatus get blockingStatus => _status;

  final DateTime Function()? _now;

  /// Injected in tests; otherwise the `clock` package (real time).
  DateTime now() => _now?.call() ?? clock.now();

  Future<void> load() async {
    _state = await store.load() ?? AbideState.initial();
    _bible = await _loadBible(_state.translationId);
    _loaded = true;
    notifyListeners();
    await refreshPlatform();
    await _sync();
    await loadJots();
  }

  Future<void> refreshPlatform() async {
    try {
      _status = await platform.status();
      _apps = await platform.installedApps();
      _essentials = await platform.essentialApps();
    } catch (e) {
      debugPrint('Abide: platform refresh failed: $e');
    }
    notifyListeners();
  }

  Future<void> update(AbideState Function(AbideState s) change) async {
    final before = _state.translationId;
    _state = change(_state);
    _syncFocus(); // the setting may have changed
    notifyListeners();
    await store.save(_state);
    if (_state.translationId != before) {
      _bible = await _loadBible(_state.translationId);
      notifyListeners();
    }
    await _sync();
  }

  /// Saves without re-syncing the rules to the phone (for things that change
  /// often and don't affect them: the inbox, the last review).
  Future<void> updateQuietly(AbideState Function(AbideState s) change) async {
    _state = change(_state);
    notifyListeners();
    await store.save(_state);
  }

  Future<void> _sync() async {
    final ref = ambientReference();
    try {
      await platform.sync(
        state: _state,
        ambientReference: ref.label,
        ambientText: passageText(ref),
        timeline: widgetTimeline(),
      );
    } catch (e) {
      debugPrint('Abide: sync failed: $e');
    }
  }

  // ---- Derived values ------------------------------------------------------

  /// The next 24 hours of ambient passages, one entry per change, sampled on
  /// the quarter hour (offices and windows start on minute boundaries the
  /// person chose; 15 minutes is close enough for a widget).
  List<WidgetEntry> widgetTimeline() {
    final start = now();
    final out = <WidgetEntry>[];
    String? last;
    for (var i = 0; i <= 24 * 4; i++) {
      final t = i == 0
          ? start
          : DateTime(start.year, start.month, start.day, start.hour, (start.minute ~/ 15) * 15)
              .add(Duration(minutes: 15 * i));
      final window = engine.primaryWindow(_state.policy, t);
      final ref = rhythm.ambientPassage(t, window: window);
      if (ref.label == last) continue;
      last = ref.label;
      out.add(WidgetEntry(at: t, reference: ref.label, text: passageText(ref)));
    }
    return out;
  }

  QuietWindow? primaryWindow() => engine.primaryWindow(_state.policy, now());

  /// When [w] stops being in force: its schedule or a hand-started session.
  DateTime? activeUntil(QuietWindow w) => engine.activeUntil(_state.policy, w, now());

  bool isActive(QuietWindow w) => engine.activeWindows(_state.policy, now()).any((x) => x.id == w.id);

  // ---- Scripture study -------------------------------------------------------

  /// A verse's text in the current translation, for quoting in study notes.
  String? verseText(String book, int chapter, int verse) {
    for (final v in _bible?.chapter(book, chapter) ?? const <Verse>[]) {
      if (v.number == verse) return v.text;
    }
    return null;
  }

  StudySession? get studyDraft => _state.studyDraft;

  /// Saves the study draft without re-syncing the rules to the phone (it
  /// changes as you type).
  Future<void> _updateDraft(StudySession? Function(StudySession? s) change) async {
    final next = change(_state.studyDraft);
    _state = next == null ? _state.copyWith(clearStudyDraft: true) : _state.copyWith(studyDraft: next);
    notifyListeners();
    await store.save(_state);
  }

  StudySession _newSession() => StudySession(id: newId(), startedAt: now());

  /// Adds or updates a note, starting a study if none is open.
  Future<void> saveStudyNote(StudyNote note) =>
      _updateDraft((s) => (s ?? _newSession()).upsertNote(note));

  Future<void> removeStudyNote(String id) => _updateDraft((s) => s?.removeNote(id));

  /// Records a chapter read while a study is open.
  Future<void> studyReadChapter(String book, int chapter) async {
    final s = _state.studyDraft;
    if (s == null || s.chapters.any((c) => c.book == book && c.chapter == chapter)) return;
    await _updateDraft((s) => s!.withChapter(book, chapter));
  }

  Future<void> setStudyReflection(String text) =>
      _updateDraft((s) => (s ?? _newSession()).withReflection(text));

  Future<void> discardStudy() => _updateDraft((_) => null);

  /// Commits every note of the open study together, then clears it. Returns
  /// the vault path when it went to Obsidian.
  Future<String?> commitStudy() async {
    final s = _state.studyDraft;
    if (s == null || s.isEmpty) return null;
    final path = await journalStore.addStudy(s);
    await _updateDraft((_) => null);
    _pastStudy = null; // re-read with the new notes
    return path;
  }

  Future<List<PastStudyNote>>? _pastStudy;

  /// Notes from committed studies, read once per run (and after a commit).
  Future<List<PastStudyNote>> pastStudyNotes() => _pastStudy ??= journalStore.loadStudies().catchError((Object e) {
        _pastStudy = null;
        return <PastStudyNote>[];
      });

  // ---- Journal: Abide's storage or an Obsidian vault ------------------------

  JournalStore get journalStore {
    final v = _state.vault;
    return v == null ? LocalJournalStore(this) : VaultJournalStore(this, v);
  }

  /// Connects a picked folder as the journal's home.
  Future<void> connectVault(VaultInfo info) async {
    final config = VaultConfig(
      uri: info.uri,
      name: info.name,
      layout: VaultLayout.fromDailyNotesJson(info.dailyNotesJson),
    );
    await update((s) => s.copyWith(vault: config));
    _pastStudy = null;
    await VaultJournalStore(this, config).ensurePrayerList();
    await loadJots();
  }

  /// Moves Abide's own prayers and notes into the vault. Each entry is removed
  /// from Abide only after it's written. Returns how many moved.
  Future<int> moveJournalToVault() async {
    final v = _state.vault;
    if (v == null) return 0;
    final store = VaultJournalStore(this, v);
    final entries = [..._state.journal]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    var moved = 0;
    for (final e in entries) {
      try {
        await store.add(e.kind, e.text, personId: e.personId, at: e.createdAt, answeredAt: e.answeredAt);
      } on VaultWriteException {
        continue; // stays in Abide; try again later
      }
      moved++;
      await update((s) => s.removeEntry(e.id));
    }
    final local = _state.inbox;
    if (local.isNotEmpty) {
      try {
        await store.writeInbox(InboxFormat.merge(await store.readInbox(), local));
        moved += InboxFormat.parse(local).length;
        await updateQuietly((s) => s.copyWith(inbox: ''));
      } on VaultWriteException {
        // stays in Abide; try again later
      }
      await loadJots();
    }
    return moved;
  }

  /// Stops using the vault. Its files stay where they are.
  Future<void> disconnectVault() async {
    final v = _state.vault;
    if (v == null) return;
    await update((s) => s.copyWith(clearVault: true));
    _pastStudy = null;
    await loadJots();
    await platform.releaseVault(v.uri).catchError((Object _) {});
  }

  // ---- Inbox ---------------------------------------------------------------

  List<Jot> _jots = const [];

  /// Jots and todos as last read (re-read on resume and after each change).
  List<Jot> get jots => _jots;

  ReviewSchedule get reviewSchedule => _state.reviewSchedule ?? ReviewSchedule.suggested;

  DateTime get _today {
    final n = now();
    return DateTime(n.year, n.month, n.day);
  }

  Future<void> loadJots() async {
    try {
      _jots = InboxFormat.parse(await journalStore.readInbox());
    } catch (e) {
      debugPrint('Abide: could not read the inbox: $e');
    }
    notifyListeners();
  }

  /// Inbox changes run one at a time: each reads the file, changes it and
  /// writes it, so two quick jots must not overlap.
  Future<void> _inboxQueue = Future.value();

  Future<T> _serially<T>(Future<T> Function() change) {
    final run = _inboxQueue.then((_) => change());
    _inboxQueue = run.then((_) {}, onError: (Object _) {});
    return run;
  }

  /// Adds [text] to the inbox. Throws [VaultWriteException] if the vault
  /// can't be written.
  Future<void> jot(String text) => _serially(() async {
        if (text.trim().isEmpty) return;
        final store = journalStore;
        final md = InboxFormat.add(await store.readInbox(), Jot(text: text, created: _today));
        await store.writeInbox(md);
        _jots = InboxFormat.parse(md);
        // The first jot starts the clock: no review card for it until the
        // next scheduled time.
        if (_state.lastReviewAt == null) await markReviewed();
        notifyListeners();
      });

  /// Replaces [old] with [updated] (or removes it). Returns false, and
  /// re-reads the inbox, if [old] was changed elsewhere (in Obsidian).
  Future<bool> updateJot(Jot old, Jot? updated) => _serially(() async {
        final store = journalStore;
        final md = await store.readInbox();
        final next = md == null ? null : InboxFormat.replace(md, old, updated);
        if (next == null) {
          await loadJots();
          return false;
        }
        await store.writeInbox(next);
        _jots = InboxFormat.parse(next);
        notifyListeners();
        return true;
      });

  Future<bool> setJotDone(Jot j, bool done) =>
      updateJot(j, done ? j.copyWith(doneAt: _today) : j.copyWith(clearDone: true));

  /// Moves a jot from the inbox to the todo list, with an optional day.
  Future<bool> makeTodo(Jot j, DateTime? due) =>
      updateJot(j, due == null ? j.copyWith(inInbox: false, clearDue: true) : j.copyWith(inInbox: false, due: due));

  /// Whether the review card shows on the home screen now.
  bool get reviewDue => engine.reviewDue(
        policy: _state.policy,
        schedule: reviewSchedule,
        now: now(),
        lastReviewAt: _state.lastReviewAt,
        jots: _jots,
      );

  /// Open todos due today or earlier, soonest first.
  List<Jot> dueTodos() => [
        for (final j in _jots)
          if (!j.inInbox && j.dueBy(now())) j
      ]..sort((a, b) => a.due!.compareTo(b.due!));

  /// The next scheduled review, and when it will actually show (later, if a
  /// quiet window is in force then).
  ({DateTime at, DateTime? shows})? nextReview() {
    final at = reviewSchedule.next(now());
    if (at == null) return null;
    return (at: at, shows: engine.reviewShowsAt(_state.policy, at));
  }

  /// Opening the inbox, or "Not now" on the card.
  Future<void> markReviewed() => updateQuietly((s) => s.copyWith(lastReviewAt: now()));

  /// Choosing a schedule the first time counts as a review, so the card
  /// doesn't appear right after the first jot.
  Future<void> setReviewSchedule(ReviewSchedule s) => updateQuietly(
      (st) => st.copyWith(reviewSchedule: s, lastReviewAt: st.lastReviewAt ?? now()));

  // ---- Quiet while praying and reading ---------------------------------------

  int _focusDepth = 0;
  bool _foreground = true;
  bool _focusSent = false;
  Timer? _focusHeartbeat;

  /// How long a focus lasts unless renewed — so it lapses by itself if Abide
  /// is killed while a prayer screen is open.
  static const focusLease = Duration(minutes: 2);

  bool get isFocusing =>
      _focusDepth > 0 && _foreground && _state.quietWhileReading && platform.kind == PlatformKind.android;

  void enterFocus() {
    _focusDepth++;
    _syncFocus();
  }

  void exitFocus() {
    _focusDepth = (_focusDepth - 1).clamp(0, 1 << 20);
    _syncFocus();
  }

  /// Called when Abide comes to the front or goes to the background.
  void setForeground(bool foreground) {
    if (_foreground == foreground) return;
    _foreground = foreground;
    _syncFocus();
  }

  void _syncFocus() {
    if (isFocusing) {
      if (!_focusSent) {
        _focusSent = true;
        _sendFocus();
        _focusHeartbeat = Timer.periodic(const Duration(minutes: 1), (_) => _sendFocus());
      }
    } else if (_focusSent) {
      _focusSent = false;
      _focusHeartbeat?.cancel();
      _focusHeartbeat = null;
      platform.setFocus(null).catchError((Object _) {});
    }
  }

  void _sendFocus() => platform.setFocus(now().add(focusLease)).catchError((Object _) {});

  @override
  void dispose() {
    _focusHeartbeat?.cancel();
    super.dispose();
  }

  // ---- Notifications ---------------------------------------------------------

  /// Whether held notifications can work on this phone right now.
  bool get canHoldNotifications =>
      platform.kind == PlatformKind.android && _status.notificationAccess;

  /// The window holding notifications now (strictest of those in force).
  QuietWindow? holdingWindow() {
    final holding = engine.holdingWindows(_state.policy, now());
    if (holding.isEmpty) return null;
    holding.sort((a, b) => b.tier.index.compareTo(a.tier.index));
    return holding.first;
  }

  int peeksLeft(QuietWindow w) {
    final key = engine.occurrenceKey(_state.policy, w, now());
    if (key == null) return 0;
    return (w.peeks - _state.peeksUsedFor(key)).clamp(0, QuietWindow.maxPeeks);
  }

  Future<void> usePeek(QuietWindow w) async {
    final key = engine.occurrenceKey(_state.policy, w, now());
    if (key != null) await update((s) => s.usePeek(key));
  }

  /// The work window (there is one per install; see AbideState migration).
  QuietWindow? get workWindow {
    for (final w in _state.windows) {
      if (w.kind == WindowKind.work && w.enabled) return w;
    }
    return null;
  }

  /// The session that is running for [w], if it was started by hand.
  Session? sessionFor(QuietWindow w) => _state.policy.sessionAt(w.id, now());

  /// Starts work and remembers [length] for next time.
  Future<void> beginWork(QuietWindow w, WorkLength length, String intention) {
    final start = now();
    return update((s) => s
        .startSession(Session(
            windowId: w.id,
            startedAt: start,
            endsAt: length.endFrom(start),
            intention: intention.trim()))
        .copyWith(lastWorkLength: length));
  }

  /// What "Begin work" preselects: last time's choice, else the window's
  /// usual end time.
  WorkLength defaultWorkLength(QuietWindow w) =>
      _state.lastWorkLength ?? WorkLength.until(w.endMinute);

  Future<void> endWork(QuietWindow w) => update((s) => s.endSession(w.id));

  Reference ambientReference() => rhythm.ambientPassage(now(), window: primaryWindow());

  /// Passage text for display. Verses that start mid-sentence ("when I
  /// remember you…") get a capital so they read as a quotation.
  String passageText(Reference ref) {
    final t = _bible?.text(ref) ?? '';
    if (t.isEmpty) return t;
    return t[0].toUpperCase() + t.substring(1);
  }

  Decision decide(AppRef app) =>
      engine.decide(app: app, policy: _state.policy, now: now(), passes: _state.passes);

  InstalledApp? appById(String id) {
    for (final a in _apps) {
      if (a.id == id) return a;
    }
    return null;
  }

  PinVerifier? get pinVerifier {
    final p = _state.partner;
    if (p == null || !p.hasPin) return null;
    return (pin) => pinHasher.verify(pin, hash: p.pinHash!, salt: p.pinSalt!);
  }

  bool get canUseFriendTier => _state.partner?.hasPin ?? false;

  /// Editing a with-a-friend window (loosening it) requires the partner's PIN,
  /// otherwise the tier would be one tap from meaningless.
  bool needsPinToEdit(QuietWindow w) => w.tier == PauseTier.withFriend && canUseFriendTier;

  Future<void> setPartnerPin(String pin) async {
    final salt = PinHasher.newSalt();
    final hash = pinHasher.hash(pin, salt);
    await update((s) => s.copyWith(partner: s.partner!.withPin(hash, salt)));
  }

  // ---- Pause outcomes ------------------------------------------------------

  Future<void> recordPause(PauseRecord record, {AppPass? pass}) async {
    await update((s) {
      var next = s.logPause(record);
      if (pass != null) next = next.addPass(pass, now());
      return next;
    });
  }

  String newId() => '${now().microsecondsSinceEpoch.toRadixString(36)}'
      '${identityHashCode(Object()).toRadixString(36)}';
}

/// Makes the controller available to every screen.
class AppScope extends InheritedNotifier<AppController> {
  const AppScope({super.key, required AppController controller, required super.child})
      : super(notifier: controller);

  static AppController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// For callbacks: no rebuild dependency.
  static AppController read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
