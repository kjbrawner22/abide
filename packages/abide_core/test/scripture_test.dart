import 'dart:convert';
import 'dart:io';

import 'package:abide_core/abide_core.dart';
import 'package:test/test.dart';

void main() {
  group('Reference', () {
    test('parses single verses, ranges and numbered books', () {
      final a = Reference.parse('Psalm 4:8');
      expect([a.book.code, a.chapter, a.startVerse, a.endVerse], ['PSA', 4, 8, 8]);
      final b = Reference.parse('Matthew 11:28-30');
      expect([b.book.code, b.startVerse, b.endVerse], ['MAT', 28, 30]);
      expect(Reference.parse('1 John 1:9').book.code, '1JO');
      expect(Reference.parse('song of songs 2:4').book.code, 'SOL');
      expect(b.label, 'Matthew 11:28–30');
      expect(Reference.parse('Psalms 23:1').label, 'Psalm 23:1');
    });

    test('rejects nonsense', () {
      expect(() => Reference.parse('Hezekiah 1:1'), throwsFormatException);
      expect(() => Reference.parse('John 3'), throwsFormatException);
      expect(() => Reference.parse('John 3:16-10'), throwsFormatException);
    });

    test('66 books with unique codes', () {
      expect(bibleBooks, hasLength(66));
      expect(bibleBooks.map((b) => b.code).toSet(), hasLength(66));
      expect(BookInfo.byCode('MAT')!.isNewTestament, isTrue);
      expect(BookInfo.byCode('MAL')!.isNewTestament, isFalse);
    });
  });

  // Integration: the bundled assets resolve every curated passage.
  for (final id in ['web', 'kjv']) {
    group('bundled $id', () {
      late Bible bible;
      setUpAll(() {
        final f = File('../../app/assets/bible/$id.json');
        bible = Bible.fromJson(jsonDecode(f.readAsStringSync()) as Map<String, Object?>);
      });

      test('has every book', () {
        for (final b in bibleBooks) {
          expect(bible.hasBook(b.code), isTrue, reason: b.code);
        }
        expect(bible.chapterCount('PSA'), 150);
      });

      test('every curated passage resolves to all its verses', () {
        for (final ref in Passages.all) {
          final verses = bible.passage(ref);
          expect(verses.length, ref.endVerse - ref.startVerse + 1, reason: ref.label);
        }
      });

      test('John 3:16 reads as expected', () {
        expect(bible.text(Reference.parse('John 3:16')), startsWith('For God so loved the world'));
      });
    });
  }
}
