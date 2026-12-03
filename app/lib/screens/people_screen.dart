import 'package:abide_core/abide_core.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../platform/abide_platform.dart';
import '../reach_out.dart';
import '../widgets/common.dart';
import '../widgets/pin_pad.dart';

/// The short list of people the Pause suggests calling or texting, and the
/// optional accountability partner.
class PeopleScreen extends StatelessWidget {
  const PeopleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final partner = app.state.partner;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('People')),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              'When you reach for a paused app, Abide suggests one of these people to call or text instead.',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ),
          const SectionLabel('Your people'),
          if (app.state.people.isEmpty)
            const TextRow('No one yet', dim: true),
          for (final p in app.state.people)
            TextRow(
              p.name,
              subtitle: p.messenger == Messenger.sms ? p.phone : '${p.phone} · ${p.messenger.label}',
              trailing: partner?.person.id == p.id ? 'Partner' : null,
              onTap: () => _personActions(context, app, p),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: OutlinedButton(
              onPressed: () => addPerson(context),
              child: const Text('Add someone'),
            ),
          ),
          const SectionLabel('Accountability partner'),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              partner == null
                  ? 'Optional. A trusted friend or spouse who can hold a PIN for your strictest windows. '
                      'If you ask, Abide drafts a text asking them to pray for you — never a report.'
                  : partner.hasPin
                      ? '${partner.person.name} holds the PIN for "with a friend" windows.'
                      : '${partner.person.name} is your partner. Hand them the phone to set a PIN.',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ),
          if (partner == null && app.state.people.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: OutlinedButton(
                onPressed: () => _choosePartner(context, app),
                child: const Text('Choose a partner'),
              ),
            ),
          if (partner != null && !partner.hasPin)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: FilledButton(
                onPressed: () => setPartnerPin(context),
                child: Text('${partner.person.firstName} sets a PIN'),
              ),
            ),
          if (partner != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => _removePartner(context, app),
                  child: const Text('Remove partner'),
                ),
              ),
            ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Future<void> _personActions(BuildContext context, AppController app, Person p) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextRow('Edit', onTap: () => Navigator.pop(c, 'edit')),
          TextRow('Remove', dim: true, onTap: () => Navigator.pop(c, 'remove')),
        ]),
      ),
    );
    if (!context.mounted) return;
    if (choice == 'edit') {
      final edited = await _personForm(context, initial: p);
      if (edited != null) await app.update((s) => s.upsertPerson(edited));
    } else if (choice == 'remove') {
      if (app.state.partner?.person.id == p.id) {
        toast(context, 'Remove them as partner first.');
        return;
      }
      await app.update((s) => s.removePerson(p.id));
    }
  }

  Future<void> _choosePartner(BuildContext context, AppController app) async {
    final id = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const SectionLabel('Who will be your partner?'),
          for (final p in app.state.people) TextRow(p.name, onTap: () => Navigator.pop(c, p.id)),
        ]),
      ),
    );
    if (id == null) return;
    final person = app.state.people.firstWhere((p) => p.id == id);
    await app.update((s) => s.copyWith(partner: Partner(person: person)));
  }

  Future<void> _removePartner(BuildContext context, AppController app) async {
    final partner = app.state.partner!;
    if (partner.hasPin) {
      final ok = await askPartnerPin(context,
          reason: 'Removing your partner turns off "with a friend" windows.');
      if (!ok) return;
    }
    await app.update((s) {
      final loosened = [
        for (final w in s.windows)
          w.tier == PauseTier.withFriend ? w.copyWith(tier: PauseTier.firm) : w
      ];
      return s.withWindows(loosened).copyWith(clearPartner: true);
    });
  }
}

/// Adds a person via the system contact picker when available (no Contacts
/// permission needed), or by typing.
Future<void> addPerson(BuildContext context) async {
  final app = AppScope.read(context);
  Person? person;
  if (app.platform.kind != PlatformKind.other) {
    final picked = await app.platform.pickContact();
    if (picked != null) {
      person = Person(id: app.newId(), name: picked.name, phone: picked.phone);
    }
  }
  if (person == null && context.mounted) {
    person = await _personForm(context);
  }
  if (person != null) {
    final p = person;
    await app.update((s) => s.upsertPerson(p));
  }
}

Future<Person?> _personForm(BuildContext context, {Person? initial}) {
  final app = AppScope.read(context);
  final name = TextEditingController(text: initial?.name);
  final phone = TextEditingController(text: initial?.phone);
  var messenger = initial?.messenger ?? Messenger.sms;
  String? phoneError;

  return showDialog<Person>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: Text(initial == null ? 'Add someone' : 'Edit'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: name, autofocus: initial == null, decoration: const InputDecoration(labelText: 'Name')),
            const SizedBox(height: 12),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(labelText: 'Phone number', errorText: phoneError, errorMaxLines: 3),
              onChanged: (_) => setState(() => phoneError = null),
            ),
            const SizedBox(height: 16),
            Text('Message with', style: Theme.of(c).textTheme.labelLarge),
            const SizedBox(height: 8),
            SegmentedButton<Messenger>(
              showSelectedIcon: false,
              segments: [
                for (final m in Messenger.values) ButtonSegment(value: m, label: Text(m.label)),
              ],
              selected: {messenger},
              onSelectionChanged: (v) => setState(() {
                messenger = v.first;
                phoneError = null;
              }),
            ),
            if (!messenger.acceptsDraft)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${messenger.label} can\'t take a pre-written message, so Abide copies it for you to paste.',
                  style: Theme.of(c).textTheme.bodySmall,
                ),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              if (name.text.trim().isEmpty || phone.text.trim().isEmpty) return;
              if (messenger.needsInternationalNumber &&
                  PhoneNumbers.toE164(phone.text, region: ReachOut.region) == null) {
                setState(() => phoneError =
                    '${messenger.label} needs the full number with country code, like +1 555 010 1234.');
                return;
              }
              Navigator.pop(
                  c,
                  Person(
                      id: initial?.id ?? app.newId(),
                      name: name.text.trim(),
                      phone: phone.text.trim(),
                      messenger: messenger));
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
}

/// The partner types a new PIN twice.
Future<void> setPartnerPin(BuildContext context) async {
  final app = AppScope.read(context);
  final name = app.state.partner!.person.firstName;
  String? first;
  await Navigator.of(context).push(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (c) => Scaffold(
      appBar: AppBar(),
      body: StatefulBuilder(
        builder: (c, setState) => ListView(
          padding: const EdgeInsets.all(24),
          children: [
            PinPad(
              key: ValueKey(first == null),
              title: first == null ? '$name, choose a PIN' : 'Enter it again',
              subtitle: first == null
                  ? 'Only $name should know this. 4–8 digits.'
                  : null,
              onSubmit: (pin) async {
                if (first == null) {
                  setState(() => first = pin);
                  return null;
                }
                if (pin != first) {
                  setState(() => first = null);
                  return "Those didn't match. Start again.";
                }
                await app.setPartnerPin(pin);
                if (c.mounted) Navigator.of(c).pop();
                return null;
              },
            ),
          ],
        ),
      ),
    ),
  ));
}

/// Returns true if the partner entered the right PIN (or none is set).
Future<bool> askPartnerPin(BuildContext context, {required String reason}) async {
  final app = AppScope.read(context);
  final verify = app.pinVerifier;
  if (verify == null) return true;
  final name = app.state.partner!.person.firstName;
  final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (c) => Scaffold(
      appBar: AppBar(),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        PinPad(
          title: 'Ask $name for the PIN',
          subtitle: reason,
          onSubmit: (pin) async {
            if (verify(pin)) {
              Navigator.of(c).pop(true);
              return null;
            }
            return 'That PIN is not right.';
          },
        ),
      ]),
    ),
  ));
  return ok ?? false;
}
