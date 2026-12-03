import 'package:abide_core/abide_core.dart';
import 'package:test/test.dart';

void main() {
  const rhythm = DailyRhythm();
  DateTime at(int h, [int m = 0]) => DateTime(2026, 12, 2, h, m);

  test('splits the day into morning, midday and evening', () {
    expect(rhythm.partAt(at(3, 59)), RhythmPart.evening);
    expect(rhythm.partAt(at(4)), RhythmPart.morning);
    expect(rhythm.partAt(at(11)), RhythmPart.midday);
    expect(rhythm.partAt(at(17)), RhythmPart.evening);
  });

  test('office passage is stable within the office and changes the next day', () {
    expect(rhythm.officeAt(at(7)).reference, rhythm.officeAt(at(10, 59)).reference);
    expect(rhythm.officeAt(at(7)).reference,
        isNot(rhythm.officeAt(DateTime(2026, 12, 3, 7)).reference));
  });

  test('evening office ends by pointing away from the screen', () {
    expect(rhythm.officeAt(at(21)).closing, 'Put the phone down. Goodnight.');
  });

  test('ambient and pause passages follow the window', () {
    QuietWindow w(WindowKind k) => QuietWindow(
        id: k.name, name: k.name, kind: k, weekdays: {3}, startMinute: 0, endMinute: 0,
        blockedCategories: distractingCategories);
    expect(Passages.sabbath, contains(rhythm.ambientPassage(at(9), window: w(WindowKind.sabbath))));
    expect(Passages.night, contains(rhythm.pausePassage(at(23), w(WindowKind.night))));
    expect(Passages.pause, contains(rhythm.pausePassage(at(14), w(WindowKind.custom))));
    expect(rhythm.ambientPassage(at(9)), rhythm.officeAt(at(9)).reference);
  });
}
