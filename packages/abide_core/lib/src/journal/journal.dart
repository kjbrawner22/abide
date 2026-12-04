/// A prayer request, a free note, or a committed Scripture study (Markdown).
enum EntryKind { prayer, note, study }

/// A prayer request or a reflection. Plain text, stored on-device.
class JournalEntry {
  const JournalEntry({
    required this.id,
    required this.kind,
    required this.text,
    required this.createdAt,
    this.answeredAt,
    this.personId,
  });

  final String id;
  final EntryKind kind;
  final String text;
  final DateTime createdAt;

  /// For prayers: when the person marked it answered.
  final DateTime? answeredAt;

  /// Optional link to someone in People, so "Text Mom" can sit next to
  /// "Pray for Mom's surgery".
  final String? personId;

  bool get isAnswered => answeredAt != null;

  JournalEntry copyWith({String? text, DateTime? answeredAt, bool clearAnswered = false}) =>
      JournalEntry(
        id: id,
        kind: kind,
        text: text ?? this.text,
        createdAt: createdAt,
        answeredAt: clearAnswered ? null : (answeredAt ?? this.answeredAt),
        personId: personId,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'kind': kind.name,
        'text': text,
        'createdAt': createdAt.toIso8601String(),
        'answeredAt': answeredAt?.toIso8601String(),
        'personId': personId,
      };

  factory JournalEntry.fromJson(Map<String, Object?> j) => JournalEntry(
        id: j['id'] as String,
        kind: EntryKind.values.byName(j['kind'] as String),
        text: j['text'] as String,
        createdAt: DateTime.parse(j['createdAt'] as String),
        answeredAt: j['answeredAt'] == null ? null : DateTime.parse(j['answeredAt'] as String),
        personId: j['personId'] as String?,
      );
}
