import '../rules/quiet_window.dart';
import '../scripture/bible.dart';

/// The three daily offices the app is built around.
enum RhythmPart { morning, midday, evening }

class RhythmBoundaries {
  const RhythmBoundaries({
    this.morningStartMinute = 4 * 60,
    this.middayStartMinute = 11 * 60,
    this.eveningStartMinute = 17 * 60,
  });

  final int morningStartMinute;
  final int middayStartMinute;
  final int eveningStartMinute;
}

/// One office: a short passage, a stretch of silence, and a closing line that
/// points away from the screen.
class Office {
  const Office({
    required this.part,
    required this.reference,
    required this.silenceMinutes,
    required this.opening,
    required this.closing,
  });

  final RhythmPart part;
  final Reference reference;
  final int silenceMinutes;
  final String opening;
  final String closing;

  String get title => switch (part) {
        RhythmPart.morning => 'Morning',
        RhythmPart.midday => 'Midday',
        RhythmPart.evening => 'Evening',
      };
}

/// Curated passages. Each list rotates by day of year, so a passage holds for
/// a whole office (not every unlock) and the next day brings a new one.
class Passages {
  const Passages._();

  static final morning = _refs([
    'Psalm 5:3', 'Lamentations 3:22-23', 'Psalm 143:8', 'Mark 1:35', 'Psalm 90:14',
    'Psalm 59:16', 'Isaiah 50:4',
  ]);
  static final midday = _refs([
    'Matthew 11:28-30', 'Psalm 46:10', 'John 15:4-5', 'Psalm 55:17', 'Isaiah 26:3',
    'Psalm 62:1-2', 'Colossians 3:2',
  ]);
  static final evening = _refs([
    'Psalm 4:8', 'Psalm 141:2', 'Philippians 4:6-7', 'Psalm 139:23-24', 'Psalm 91:1-2',
    'Psalm 121:3-4', 'Psalm 63:6-7',
  ]);
  static final sabbath = _refs([
    'Mark 2:27', 'Hebrews 4:9-10', 'Psalm 92:1-2', 'Exodus 20:8-10', 'Isaiah 58:13-14',
    'Psalm 23:1-3', 'Matthew 11:28',
  ]);
  static final night = _refs([
    'Psalm 4:8', 'Psalm 127:2', 'Psalm 121:3-4', 'Psalm 63:6-7', 'Psalm 91:1-2',
    'Psalm 3:5', 'Proverbs 3:24',
  ]);

  /// For work: doing ordinary work heartily, as for the Lord.
  static final work = _refs([
    'Colossians 3:23-24', 'Proverbs 16:3', 'Ecclesiastes 9:10', '1 Corinthians 10:31',
    'Colossians 3:17', 'Psalm 90:17', 'Proverbs 12:24', 'Galatians 6:9', 'Ephesians 6:7',
    '1 Corinthians 15:58', 'Proverbs 14:23',
  ]);

  /// Shown when a work session begins and ends.
  static final beginWork = Reference.parse('Colossians 3:23-24');
  static final endWork = Reference.parse('Psalm 90:17');

  /// For the Pause outside night/Sabbath: passages about what we are really
  /// looking for when we reach for the phone.
  static final pause = _refs([
    'John 4:13-14', 'John 6:68', 'Psalm 16:11', 'Isaiah 55:2', 'Psalm 62:1',
    'Matthew 6:33', 'Psalm 27:4', 'Colossians 3:2', 'Psalm 46:10',
  ]);

  static List<Reference> get all => [
        ...morning, ...midday, ...evening, ...sabbath, ...night, ...work, ...pause,
        beginWork, endWork,
      ];

  static List<Reference> _refs(List<String> s) => [for (final r in s) Reference.parse(r)];
}

class DailyRhythm {
  const DailyRhythm({this.boundaries = const RhythmBoundaries()});
  final RhythmBoundaries boundaries;

  RhythmPart partAt(DateTime now) {
    final m = now.hour * 60 + now.minute;
    if (m >= boundaries.morningStartMinute && m < boundaries.middayStartMinute) {
      return RhythmPart.morning;
    }
    if (m >= boundaries.middayStartMinute && m < boundaries.eveningStartMinute) {
      return RhythmPart.midday;
    }
    return RhythmPart.evening; // includes late night / small hours
  }

  static int dayOfYear(DateTime now) =>
      DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(now.year)).inDays;

  static Reference rotate(List<Reference> list, DateTime now) =>
      list[dayOfYear(now) % list.length];

  /// The office for the current part of the day.
  Office officeAt(DateTime now) {
    final part = partAt(now);
    return switch (part) {
      RhythmPart.morning => Office(
          part: part,
          reference: rotate(Passages.morning, now),
          silenceMinutes: 3,
          opening: 'Before the day begins, be still.',
          closing: 'Go into the day. He goes with you.',
        ),
      RhythmPart.midday => Office(
          part: part,
          reference: rotate(Passages.midday, now),
          silenceMinutes: 2,
          opening: 'Stop for a moment in the middle of things.',
          closing: 'Back to the work in front of you.',
        ),
      RhythmPart.evening => Office(
          part: part,
          reference: rotate(Passages.evening, now),
          silenceMinutes: 5,
          opening: 'The day is done. Hand it back to Him.',
          closing: 'Put the phone down. Goodnight.',
        ),
    };
  }

  /// The passage for the home widget / ambient surfaces: the window's theme
  /// when one is active, otherwise the current office. Stable for the whole
  /// office (or window) on a given day.
  Reference ambientPassage(DateTime now, {QuietWindow? window}) => switch (window?.kind) {
        WindowKind.sabbath => rotate(Passages.sabbath, now),
        WindowKind.night => rotate(Passages.night, now),
        WindowKind.work => rotate(Passages.work, now),
        _ => officeAt(now).reference,
      };

  /// The passage shown on the Pause screen.
  Reference pausePassage(DateTime now, QuietWindow window) => switch (window.kind) {
        WindowKind.sabbath => rotate(Passages.sabbath, now),
        WindowKind.night => rotate(Passages.night, now),
        WindowKind.prayer => officeAt(now).reference,
        // Work changes more often than once a day: rotate by the hour so a
        // long session doesn't show the same verse at every pause.
        WindowKind.work => Passages.work[(dayOfYear(now) * 24 + now.hour) % Passages.work.length],
        WindowKind.custom => rotate(Passages.pause, now),
      };
}

/// What to do instead, shown when Sabbath begins and on the Sabbath screen.
const sabbathInvitations = [
  'Rest. Take a nap without setting an alarm.',
  'Share a long meal with people you love.',
  'Walk outside and notice what God has made.',
  'Read a Psalm slowly, out loud.',
  'Call someone you have not talked to in a while.',
  'Worship with your church.',
  'Play — a game, music, something with your hands.',
];
