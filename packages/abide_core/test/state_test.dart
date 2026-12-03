import 'dart:convert';

import 'package:abide_core/abide_core.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime(2026, 12, 6, 14);

  test('full state survives a JSON round trip', () {
    var s = AbideState.initial().copyWith(
      userName: 'Jordan',
      translationId: 'kjv',
      people: const [Person(id: '1', name: 'Mom', phone: '555')],
      partner: const Partner(person: Person(id: '2', name: 'Sam', phone: '556'))
          .withPin('h', 's'),
      onboarded: true,
    );
    s = s
        .setAlwaysAllowed('bank', true)
        .setCategoryOverride('reddit', AppCategory.social)
        .addPass(AppPass(appId: 'ig', expiresAt: now.add(const Duration(minutes: 15))), now)
        .logPause(PauseRecord(at: now, appId: 'ig', windowId: 'sabbath', outcome: PauseOutcome.called))
        .upsertEntry(JournalEntry(
            id: 'j1', kind: EntryKind.prayer, text: "Mom's surgery", createdAt: now, personId: '1'));

    final text = jsonEncode(s.toJson());
    final back = AbideState.fromJson(jsonDecode(text) as Map<String, Object?>);
    expect(jsonEncode(back.toJson()), text);
    expect(back.partner!.hasPin, isTrue);
    expect(back.personCursor, 1);
  });

  test('addPass replaces an existing pass for the same app and drops expired ones', () {
    final s = AbideState.initial()
        .addPass(AppPass(appId: 'old', expiresAt: now.subtract(const Duration(minutes: 1))), now.subtract(const Duration(hours: 1)))
        .addPass(AppPass(appId: 'ig', expiresAt: now.add(const Duration(minutes: 5))), now)
        .addPass(AppPass(appId: 'ig', expiresAt: now.add(const Duration(minutes: 15))), now);
    expect(s.passes.map((p) => p.appId), ['ig']);
    expect(s.passes.single.expiresAt, now.add(const Duration(minutes: 15)));
  });

  test('pause log is capped', () {
    var s = AbideState.initial();
    for (var i = 0; i < AbideState.maxPauseLog + 10; i++) {
      s = s.logPause(PauseRecord(at: now, appId: '$i', windowId: 'w', outcome: PauseOutcome.closed));
    }
    expect(s.pauseLog, hasLength(AbideState.maxPauseLog));
    expect(s.pauseLog.last.appId, '${AbideState.maxPauseLog + 9}');
  });

  test('window upsert and removal', () {
    var s = AbideState.initial();
    final night = s.windows.firstWhere((w) => w.id == 'night-watch');
    s = s.upsertWindow(night.copyWith(startMinute: 22 * 60));
    expect(s.windows.firstWhere((w) => w.id == 'night-watch').startMinute, 22 * 60);
    expect(s.removeWindow('night-watch').windows.any((w) => w.id == 'night-watch'), isFalse);
  });

  test('editing a person updates the partner copy, keeping the PIN', () {
    const sam = Person(id: '2', name: 'Sam', phone: '556');
    var s = AbideState.initial()
        .upsertPerson(sam)
        .copyWith(partner: const Partner(person: sam).withPin('h', 's'));
    s = s.upsertPerson(sam.copyWith(messenger: Messenger.signal));
    expect(s.partner!.person.messenger, Messenger.signal);
    expect(s.partner!.hasPin, isTrue);
  });
}
