import '../rules/quiet_window.dart';

/// Which app "Text" opens for a person.
enum Messenger {
  sms('Messages'),
  signal('Signal'),
  whatsapp('WhatsApp');

  const Messenger(this.label);
  final String label;

  /// Signal and WhatsApp open a chat by full international number.
  bool get needsInternationalNumber => this != Messenger.sms;

  /// Whether the app can be handed a pre-written message. Signal can't, so
  /// Abide copies the draft for the person to paste.
  bool get acceptsDraft => this != Messenger.signal;
}

/// Someone the person might call or text instead of scrolling.
class Person {
  const Person({
    required this.id,
    required this.name,
    required this.phone,
    this.messenger = Messenger.sms,
  });

  final String id;
  final String name;

  /// As picked from the system contact picker. Stored on-device only.
  final String phone;

  /// The app this person is usually messaged in.
  final Messenger messenger;

  String get firstName => name.trim().split(RegExp(r'\s+')).first;

  Person copyWith({String? name, String? phone, Messenger? messenger}) => Person(
        id: id,
        name: name ?? this.name,
        phone: phone ?? this.phone,
        messenger: messenger ?? this.messenger,
      );

  Map<String, Object?> toJson() =>
      {'id': id, 'name': name, 'phone': phone, 'messenger': messenger.name};

  factory Person.fromJson(Map<String, Object?> j) => Person(
        id: j['id'] as String,
        name: j['name'] as String,
        phone: j['phone'] as String,
        messenger: Messenger.values.asNameMap()[j['messenger']] ?? Messenger.sms,
      );
}

/// The accountability partner: a [Person] who may also hold a PIN.
class Partner {
  const Partner({required this.person, this.pinHash, this.pinSalt});

  final Person person;
  final String? pinHash;
  final String? pinSalt;

  bool get hasPin => pinHash != null && pinSalt != null;

  Partner withPin(String hash, String salt) =>
      Partner(person: person, pinHash: hash, pinSalt: salt);

  Map<String, Object?> toJson() =>
      {'person': person.toJson(), 'pinHash': pinHash, 'pinSalt': pinSalt};
  factory Partner.fromJson(Map<String, Object?> j) => Partner(
        person: Person.fromJson((j['person'] as Map).cast<String, Object?>()),
        pinHash: j['pinHash'] as String?,
        pinSalt: j['pinSalt'] as String?,
      );
}

/// Picks the one person the Pause suggests, so the good choice is one tap.
class PeopleRotation {
  const PeopleRotation();

  /// [cursor] advances each time a Pause is shown; [swap] advances when the
  /// person taps the name to see someone else.
  Person? suggest(List<Person> people, {required int cursor, int swap = 0}) {
    if (people.isEmpty) return null;
    return people[(cursor + swap) % people.length];
  }

  /// Calling late at night is rarely kind. Hidden during night windows unless
  /// the person has turned that off.
  bool showCall({required QuietWindow? window, required bool hideCallAtNight}) =>
      !(hideCallAtNight && window?.kind == WindowKind.night);
}

/// Wording for drafts Abide opens in the native Messages app. Abide never
/// sends anything on its own; the person edits and sends.
class Drafts {
  const Drafts._();

  static String checkIn(Person to) =>
      'Hi ${to.firstName}, thinking of you — how can I pray for you today?';

  /// Sent *by* the person *to* their partner: asking for help, not reporting
  /// a violation. Never says which app or for how long.
  static String askPartnerToPray({required String fromName}) {
    final who = fromName.trim().isEmpty ? 'I' : fromName.trim().split(RegExp(r'\s+')).first;
    return who == 'I'
        ? "I'm having a hard moment with my phone — would you pray for me?"
        : "It's $who. I'm having a hard moment with my phone — would you pray for me?";
  }
}
