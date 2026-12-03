/// How long a hand-started work session runs: until a time of day, or for a
/// fixed length. Remembered between sessions so "Begin work" opens on the
/// person's usual choice.
class WorkLength {
  const WorkLength.until(int minuteOfDay)
      : untilMinute = minuteOfDay,
        forMinutes = null,
        assert(minuteOfDay >= 0 && minuteOfDay < 24 * 60);

  const WorkLength.lasting(int minutes)
      : forMinutes = minutes,
        untilMinute = null,
        assert(minutes > 0);

  /// Minutes after local midnight, when set.
  final int? untilMinute;

  /// A fixed length in minutes, when set.
  final int? forMinutes;

  bool get isUntil => untilMinute != null;

  /// When a session begun at [now] ends. A time of day that has already
  /// passed today means tomorrow (e.g. "until 2:00 AM" begun at 10 PM).
  DateTime endFrom(DateTime now) {
    if (forMinutes != null) return now.add(Duration(minutes: forMinutes!));
    var end = DateTime(now.year, now.month, now.day, untilMinute! ~/ 60, untilMinute! % 60);
    if (!end.isAfter(now)) end = DateTime(now.year, now.month, now.day + 1, end.hour, end.minute);
    return end;
  }

  /// True when [endFrom] lands on the next calendar day.
  bool endsTomorrow(DateTime now) {
    final end = endFrom(now);
    return end.day != now.day || end.month != now.month || end.year != now.year;
  }

  @override
  bool operator ==(Object other) =>
      other is WorkLength && other.untilMinute == untilMinute && other.forMinutes == forMinutes;

  @override
  int get hashCode => Object.hash(untilMinute, forMinutes);

  Map<String, Object?> toJson() =>
      isUntil ? {'until': untilMinute} : {'for': forMinutes};

  static WorkLength? fromJson(Object? j) {
    if (j is! Map) return null;
    final until = j['until'];
    final forM = j['for'];
    if (until is int && until >= 0 && until < 24 * 60) return WorkLength.until(until);
    if (forM is int && forM > 0) return WorkLength.lasting(forM);
    return null;
  }
}
