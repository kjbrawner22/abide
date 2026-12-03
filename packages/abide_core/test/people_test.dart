import 'package:abide_core/abide_core.dart';
import 'package:test/test.dart';

void main() {
  const mom = Person(id: '1', name: 'Mom', phone: '555-0101');
  const sam = Person(id: '2', name: 'Sam Rivera', phone: '555-0102');
  const jo = Person(id: '3', name: 'Jo', phone: '555-0103');
  const rotation = PeopleRotation();

  test('suggests one person, rotating by cursor, and swap moves on', () {
    final people = [mom, sam, jo];
    expect(rotation.suggest(people, cursor: 0), mom);
    expect(rotation.suggest(people, cursor: 1), sam);
    expect(rotation.suggest(people, cursor: 1, swap: 1), jo);
    expect(rotation.suggest(people, cursor: 5, swap: 2), sam);
    expect(rotation.suggest(const [], cursor: 3), isNull);
  });

  test('call hidden during night windows by default', () {
    QuietWindow w(WindowKind k) => QuietWindow(
        id: k.name, name: k.name, kind: k, weekdays: {1}, startMinute: 0, endMinute: 0,
        blockedCategories: distractingCategories);
    expect(rotation.showCall(window: w(WindowKind.night), hideCallAtNight: true), isFalse);
    expect(rotation.showCall(window: w(WindowKind.night), hideCallAtNight: false), isTrue);
    expect(rotation.showCall(window: w(WindowKind.sabbath), hideCallAtNight: true), isTrue);
    expect(rotation.showCall(window: null, hideCallAtNight: true), isTrue);
  });

  test('drafts use first names and never mention apps', () {
    expect(Drafts.checkIn(sam), contains('Hi Sam,'));
    final ask = Drafts.askPartnerToPray(fromName: 'Jordan Lee');
    expect(ask, startsWith("It's Jordan."));
    expect(ask, contains('pray for me'));
    expect(Drafts.askPartnerToPray(fromName: ''), startsWith("I'm having"));
  });

  group('messenger', () {
    test('defaults to Messages and survives JSON', () {
      const p = Person(id: '1', name: 'Mom', phone: '555');
      expect(p.messenger, Messenger.sms);
      final back = Person.fromJson(p.copyWith(messenger: Messenger.signal).toJson());
      expect(back.messenger, Messenger.signal);
      expect(Person.fromJson({'id': '1', 'name': 'Mom', 'phone': '555'}).messenger, Messenger.sms);
      expect(Person.fromJson({'id': '1', 'name': 'Mom', 'phone': '555', 'messenger': 'pager'}).messenger,
          Messenger.sms);
    });

    test('Signal takes no draft; WhatsApp does', () {
      expect(Messenger.signal.acceptsDraft, isFalse);
      expect(Messenger.whatsapp.acceptsDraft, isTrue);
      expect(Messenger.sms.needsInternationalNumber, isFalse);
    });
  });

  group('PhoneNumbers.toE164', () {
    test('already international', () {
      expect(PhoneNumbers.toE164('+1 (555) 010-1234'), '+15550101234');
      expect(PhoneNumbers.toE164('0044 7700 900123'), '+447700900123');
    });
    test('North America from the region', () {
      expect(PhoneNumbers.toE164('(555) 010-1234', region: 'US'), '+15550101234');
      expect(PhoneNumbers.toE164('1-555-010-1234', region: 'ca'), '+15550101234');
      expect(PhoneNumbers.toE164('010-1234', region: 'US'), isNull, reason: 'too short to know');
    });
    test('trunk prefix dropped elsewhere', () {
      expect(PhoneNumbers.toE164('07700 900123', region: 'GB'), '+447700900123');
      expect(PhoneNumbers.toE164('030 1234567', region: 'DE'), '+49301234567');
    });
    test('unknown region or garbage is null', () {
      expect(PhoneNumbers.toE164('5550101234'), isNull);
      expect(PhoneNumbers.toE164('5550101234', region: 'ZZ'), isNull);
      expect(PhoneNumbers.toE164('call me'), isNull);
    });
  });
}
