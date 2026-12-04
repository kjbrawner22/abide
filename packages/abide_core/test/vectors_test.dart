import 'dart:convert';
import 'dart:io';

import 'package:abide_core/abide_core.dart';
import 'package:test/test.dart';

/// The same file drives the Android PolicyEvaluatorTest, so the Dart engine
/// and the Kotlin enforcement service cannot drift apart silently.
void main() {
  final data = jsonDecode(File('test/vectors/policy_vectors.json').readAsStringSync())
      as Map<String, Object?>;
  final policy = Policy.fromJson((data['policy'] as Map).cast());
  const engine = RuleEngine();

  for (final raw in data['cases'] as List) {
    final c = (raw as Map).cast<String, Object?>();
    test(c['name'], () {
      final a = (c['app'] as Map).cast<String, Object?>();
      final app = AppRef(
        id: a['id'] as String,
        category: AppCategory.values.byName(a['category'] as String),
        isEmergency: a['emergency'] as bool? ?? false,
      );
      final passes = [
        for (final p in c['passes'] as List? ?? const [])
          AppPass.fromJson((p as Map).cast())
      ];
      final d = engine.decide(
          app: app, policy: policy, now: DateTime.parse(c['now'] as String), passes: passes);
      final e = (c['expect'] as Map).cast<String, Object?>();
      expect(d.allowed, e['allowed']);
      expect(d.reason.name, e['reason']);
      expect(d.window?.id, e['window']);
    });
  }

  final people = [
    for (final p in data['people'] as List) Person.fromJson((p as Map).cast())
  ];
  group('notifications', () {
    for (final raw in data['notificationCases'] as List) {
      final c = (raw as Map).cast<String, Object?>();
      test(c['name'], () {
        final a = (c['app'] as Map).cast<String, Object?>();
        final s = (c['sender'] as Map?)?.cast<String, Object?>();
        final v = engine.notificationDecision(
          app: AppRef(
            id: a['id'] as String,
            category: AppCategory.values.byName(a['category'] as String),
            isEmergency: a['emergency'] as bool? ?? false,
          ),
          policy: policy,
          now: DateTime.parse(c['now'] as String),
          passes: [for (final p in c['passes'] as List? ?? const []) AppPass.fromJson((p as Map).cast())],
          people: people,
          sender: s == null ? null : Sender(name: s['name'] as String? ?? '', phone: s['phone'] as String? ?? ''),
          focusUntil: c['focusUntil'] == null ? null : DateTime.parse(c['focusUntil'] as String),
        );
        final e = (c['expect'] as Map).cast<String, Object?>();
        expect(v.decision.name, e['decision']);
        expect(v.holdUntil?.toIso8601String().substring(0, 19), e['holdUntil']);
      });
    }
  });
}
