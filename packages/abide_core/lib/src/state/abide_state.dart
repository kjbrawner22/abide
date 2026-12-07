import '../inbox/inbox.dart';
import '../journal/journal.dart';
import '../pause/pause_flow.dart';
import '../people/people.dart';
import '../rules/app_ref.dart';
import '../rules/quiet_window.dart';
import '../rules/rule_engine.dart';
import '../rules/work_length.dart';
import '../study/study.dart';
import '../vault/vault_formats.dart';

/// Everything Abide persists, as one immutable value. The app layer saves it
/// as JSON on-device; nothing here ever leaves the phone unless the person
/// exports it.
class AbideState {
  AbideState({
    required this.policy,
    this.pauseSettings = const PauseSettings(),
    this.userName = '',
    this.translationId = 'web',
    this.people = const [],
    this.partner,
    this.hideCallAtNight = true,
    this.personCursor = 0,
    this.passes = const [],
    this.pauseLog = const [],
    this.journal = const [],
    this.onboarded = false,
    this.lastWorkLength,
    this.peeksUsed = const {},
    this.quietWhileReading = true,
    this.vault,
    this.studyDraft,
    this.inbox = '',
    this.reviewSchedule,
    this.lastReviewAt,
  });

  factory AbideState.initial() => AbideState(policy: Policy(windows: defaultWindows()));

  static const schemaVersion = 2;
  static const maxPauseLog = 500;

  final Policy policy;
  final PauseSettings pauseSettings;
  final String userName;
  final String translationId;
  final List<Person> people;
  final Partner? partner;
  final bool hideCallAtNight;
  final int personCursor;
  final List<AppPass> passes;
  final List<PauseRecord> pauseLog;
  final List<JournalEntry> journal;
  final bool onboarded;

  /// The length chosen at the last "Begin work"; preselected next time.
  final WorkLength? lastWorkLength;

  /// When set, prayers and journal notes live in this Obsidian vault instead
  /// of [journal].
  final VaultConfig? vault;

  /// A Scripture study in progress, kept until its notes are committed.
  final StudySession? studyDraft;

  /// Jots and todos as Markdown (see InboxFormat), when there is no vault.
  final String inbox;

  /// When the inbox review shows. Null until chosen (then the suggested one
  /// applies).
  final ReviewSchedule? reviewSchedule;

  /// The last time the inbox was reviewed (or the review card dismissed).
  final DateTime? lastReviewAt;

  /// Hold notifications while praying, reading Scripture or journaling.
  final bool quietWhileReading;

  /// Peeks used, by window occurrence (see RuleEngine.occurrenceKey).
  final Map<String, int> peeksUsed;

  static const _maxPeekRecords = 30;

  int peeksUsedFor(String occurrenceKey) => peeksUsed[occurrenceKey] ?? 0;

  /// Record one peek for [occurrenceKey], keeping only recent occurrences.
  AbideState usePeek(String occurrenceKey) {
    final map = {...peeksUsed, occurrenceKey: peeksUsedFor(occurrenceKey) + 1};
    while (map.length > _maxPeekRecords) {
      map.remove(map.keys.first);
    }
    return copyWith(peeksUsed: map);
  }

  List<QuietWindow> get windows => policy.windows;

  AbideState copyWith({
    Policy? policy,
    PauseSettings? pauseSettings,
    String? userName,
    String? translationId,
    List<Person>? people,
    Partner? partner,
    bool clearPartner = false,
    bool? hideCallAtNight,
    int? personCursor,
    List<AppPass>? passes,
    List<PauseRecord>? pauseLog,
    List<JournalEntry>? journal,
    bool? onboarded,
    WorkLength? lastWorkLength,
    Map<String, int>? peeksUsed,
    bool? quietWhileReading,
    VaultConfig? vault,
    bool clearVault = false,
    StudySession? studyDraft,
    bool clearStudyDraft = false,
    String? inbox,
    ReviewSchedule? reviewSchedule,
    DateTime? lastReviewAt,
  }) =>
      AbideState(
        policy: policy ?? this.policy,
        pauseSettings: pauseSettings ?? this.pauseSettings,
        userName: userName ?? this.userName,
        translationId: translationId ?? this.translationId,
        people: people ?? this.people,
        partner: clearPartner ? null : (partner ?? this.partner),
        hideCallAtNight: hideCallAtNight ?? this.hideCallAtNight,
        personCursor: personCursor ?? this.personCursor,
        passes: passes ?? this.passes,
        pauseLog: pauseLog ?? this.pauseLog,
        journal: journal ?? this.journal,
        onboarded: onboarded ?? this.onboarded,
        lastWorkLength: lastWorkLength ?? this.lastWorkLength,
        peeksUsed: peeksUsed ?? this.peeksUsed,
        quietWhileReading: quietWhileReading ?? this.quietWhileReading,
        vault: clearVault ? null : (vault ?? this.vault),
        studyDraft: clearStudyDraft ? null : (studyDraft ?? this.studyDraft),
        inbox: inbox ?? this.inbox,
        reviewSchedule: reviewSchedule ?? this.reviewSchedule,
        lastReviewAt: lastReviewAt ?? this.lastReviewAt,
      );

  // ---- Convenience updates -------------------------------------------------

  AbideState withWindows(List<QuietWindow> windows) =>
      copyWith(policy: policy.copyWith(windows: windows));

  AbideState upsertWindow(QuietWindow w) {
    final list = [...windows];
    final i = list.indexWhere((x) => x.id == w.id);
    i < 0 ? list.add(w) : list[i] = w;
    return withWindows(list);
  }

  AbideState removeWindow(String id) => copyWith(
      policy: policy.copyWith(
          windows: windows.where((w) => w.id != id).toList(),
          sessions: policy.sessions.where((s) => s.windowId != id).toList()));

  /// Start a window by hand ("Begin work"), replacing any session for it and
  /// dropping expired ones.
  AbideState startSession(Session session) => copyWith(
      policy: policy.copyWith(sessions: [
        ...policy.sessions.where(
            (s) => s.windowId != session.windowId && s.endsAt.isAfter(session.startedAt)),
        session,
      ]));

  /// End a hand-started window now. Its schedule (if any) is unaffected.
  AbideState endSession(String windowId) => copyWith(
      policy: policy.copyWith(
          sessions: policy.sessions.where((s) => s.windowId != windowId).toList()));

  AbideState setAlwaysAllowed(String appId, bool allowed) => copyWith(
      policy: policy.copyWith(
          alwaysAllowedAppIds: {...policy.alwaysAllowedAppIds}
            ..removeWhere((a) => a == appId)
            ..addAll(allowed ? [appId] : const [])));

  AbideState setCategoryOverride(String appId, AppCategory? category) {
    final map = {...policy.categoryOverrides};
    category == null ? map.remove(appId) : map[appId] = category;
    return copyWith(policy: policy.copyWith(categoryOverrides: map));
  }

  /// Adds a pass and drops expired ones.
  AbideState addPass(AppPass pass, DateTime now) => copyWith(passes: [
        ...passes.where((p) => p.expiresAt.isAfter(now) && p.appId != pass.appId),
        pass,
      ]);

  AbideState logPause(PauseRecord r) {
    final log = [...pauseLog, r];
    return copyWith(
      pauseLog: log.length > maxPauseLog ? log.sublist(log.length - maxPauseLog) : log,
      personCursor: personCursor + 1,
    );
  }

  AbideState upsertEntry(JournalEntry e) {
    final list = [...journal];
    final i = list.indexWhere((x) => x.id == e.id);
    i < 0 ? list.add(e) : list[i] = e;
    return copyWith(journal: list);
  }

  AbideState removeEntry(String id) =>
      copyWith(journal: journal.where((e) => e.id != id).toList());

  AbideState upsertPerson(Person p) {
    final list = [...people];
    final i = list.indexWhere((x) => x.id == p.id);
    i < 0 ? list.add(p) : list[i] = p;
    // The partner keeps its own copy: keep it in step (name, number, app).
    final pt = partner;
    final updatedPartner = pt != null && pt.person.id == p.id
        ? Partner(person: p, pinHash: pt.pinHash, pinSalt: pt.pinSalt)
        : null;
    return copyWith(people: list, partner: updatedPartner);
  }

  AbideState removePerson(String id) =>
      copyWith(people: people.where((p) => p.id != id).toList());

  // ---- JSON ----------------------------------------------------------------

  Map<String, Object?> toJson() => {
        'schema': schemaVersion,
        'policy': policy.toJson(),
        'pauseSettings': pauseSettings.toJson(),
        'userName': userName,
        'translationId': translationId,
        'people': [for (final p in people) p.toJson()],
        'partner': partner?.toJson(),
        'hideCallAtNight': hideCallAtNight,
        'personCursor': personCursor,
        'passes': [for (final p in passes) p.toJson()],
        'pauseLog': [for (final r in pauseLog) r.toJson()],
        'journal': [for (final e in journal) e.toJson()],
        'onboarded': onboarded,
        'lastWorkLength': lastWorkLength?.toJson(),
        'peeksUsed': peeksUsed,
        'quietWhileReading': quietWhileReading,
        'vault': vault?.toJson(),
        'studyDraft': studyDraft?.toJson(),
        'inbox': inbox,
        'reviewSchedule': reviewSchedule?.toJson(),
        'lastReviewAt': lastReviewAt?.toIso8601String(),
      };

  factory AbideState.fromJson(Map<String, Object?> j) {
    List<Map<String, Object?>> list(String k) =>
        [for (final x in j[k] as List? ?? const []) (x as Map).cast<String, Object?>()];
    var policy = Policy.fromJson((j['policy'] as Map).cast<String, Object?>());
    // Schema 1 → 2: every install gets a Work window to start by hand.
    if (!policy.windows.any((w) => w.kind == WindowKind.work)) {
      policy = policy.copyWith(windows: [...policy.windows, defaultWorkWindow()]);
    }
    return AbideState(
      policy: policy,
      pauseSettings: j['pauseSettings'] == null
          ? const PauseSettings()
          : PauseSettings.fromJson((j['pauseSettings'] as Map).cast<String, Object?>()),
      userName: j['userName'] as String? ?? '',
      translationId: j['translationId'] as String? ?? 'web',
      people: [for (final p in list('people')) Person.fromJson(p)],
      partner: j['partner'] == null
          ? null
          : Partner.fromJson((j['partner'] as Map).cast<String, Object?>()),
      hideCallAtNight: j['hideCallAtNight'] as bool? ?? true,
      personCursor: j['personCursor'] as int? ?? 0,
      passes: [for (final p in list('passes')) AppPass.fromJson(p)],
      pauseLog: [for (final r in list('pauseLog')) PauseRecord.fromJson(r)],
      journal: [for (final e in list('journal')) JournalEntry.fromJson(e)],
      onboarded: j['onboarded'] as bool? ?? false,
      lastWorkLength: WorkLength.fromJson(j['lastWorkLength']),
      quietWhileReading: j['quietWhileReading'] as bool? ?? true,
      vault: VaultConfig.fromJson(j['vault']),
      studyDraft: StudySession.fromJson(j['studyDraft']),
      inbox: j['inbox'] as String? ?? '',
      reviewSchedule: ReviewSchedule.fromJson(j['reviewSchedule']),
      lastReviewAt: DateTime.tryParse(j['lastReviewAt'] as String? ?? ''),
      peeksUsed: {
        for (final e in ((j['peeksUsed'] as Map?) ?? const {}).entries)
          if (e.value is int) e.key as String: e.value as int
      },
    );
  }
}
