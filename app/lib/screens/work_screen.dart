import 'package:abide_core/abide_core.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'people_screen.dart';

/// "Whatever you do, work heartily, as for the Lord." The moment before work:
/// say what you'll do, choose how long, offer it up, begin.
class BeginWorkScreen extends StatefulWidget {
  const BeginWorkScreen({super.key, required this.window});
  final QuietWindow window;

  @override
  State<BeginWorkScreen> createState() => _BeginWorkScreenState();
}

class _BeginWorkScreenState extends State<BeginWorkScreen> {
  final _intention = TextEditingController();

  static const _fixed = [
    WorkLength.lasting(25),
    WorkLength.lasting(60),
    WorkLength.lasting(120),
    WorkLength.lasting(240),
  ];

  late WorkLength _length = AppScope.read(context).defaultWorkLength(widget.window);

  /// The "Until …" chip: the remembered or picked time, else the window's
  /// usual end. Fixed lengths don't replace it.
  late int _untilMinute = _length.untilMinute ?? widget.window.endMinute;

  String _label(WorkLength l, DateTime now) {
    if (l.isUntil) {
      final t = formatMinuteOfDay(context, l.untilMinute!);
      return l.endsTomorrow(now) ? 'Until $t tomorrow' : 'Until $t';
    }
    final m = l.forMinutes!;
    if (m < 60) return '$m minutes';
    final h = m / 60;
    return h == h.roundToDouble() ? '${h.round()} hour${h == 1 ? '' : 's'}' : '$m minutes';
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _untilMinute ~/ 60, minute: _untilMinute % 60),
      helpText: 'Work until',
    );
    if (t == null) return;
    setState(() {
      _untilMinute = t.hour * 60 + t.minute;
      _length = WorkLength.until(_untilMinute);
    });
  }

  @override
  void dispose() {
    _intention.dispose();
    super.dispose();
  }

  Future<void> _begin() async {
    final app = AppScope.read(context);
    await app.beginWork(widget.window, _length, _intention.text);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final ref = Passages.beginWork;

    return Scaffold(
      appBar: AppBar(),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        children: [
          Text('Work as for the Lord', style: textTheme.headlineSmall),
          const SizedBox(height: 24),
          PassageView(reference: ref, text: app.passageText(ref), size: 20),
          const SizedBox(height: 32),
          TextField(
            controller: _intention,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'What will you work on?',
              hintText: 'e.g. Finish the lesson plan',
            ),
          ),
          const SectionLabel('For how long?', padding: EdgeInsets.fromLTRB(0, 24, 0, 8)),
          Wrap(spacing: 8, runSpacing: 8, children: [
            ChoiceChip(
              label: Text(_label(WorkLength.until(_untilMinute), app.now())),
              selected: _length.isUntil,
              onSelected: (_) => setState(() => _length = WorkLength.until(_untilMinute)),
            ),
            ActionChip(
              avatar: const Icon(Icons.schedule, size: 18),
              label: const Text('Other time…'),
              onPressed: _pickTime,
            ),
            for (final l in _fixed)
              ChoiceChip(
                label: Text(_label(l, app.now())),
                selected: _length == l,
                onSelected: (_) => setState(() => _length = l),
              ),
          ]),
          const SizedBox(height: 8),
          Text(
            'Ends at ${formatTime(context, _length.endFrom(app.now()))}. Abide will remember this choice.',
            style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 32),
          Text(
            'Lord, I give You this work. Help me do it heartily, for You.',
            style: scriptureStyle(context, size: 18).copyWith(fontStyle: FontStyle.italic),
          ),
          const SizedBox(height: 24),
          FilledButton(onPressed: _begin, child: const Text('Begin')),
          const SizedBox(height: 8),
          Text(
            widget.window.allowOnly
                ? 'Only the apps you allowed for work will open without a pause.'
                : 'Distracting apps will pause until you finish.',
            textAlign: TextAlign.center,
            style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Ends a hand-started work session (with the partner's PIN if the window is
/// held with a friend), then a short close that points away from the screen.
Future<void> endWork(BuildContext context, QuietWindow window) async {
  final app = AppScope.read(context);
  if (app.needsPinToEdit(window)) {
    final ok = await askPartnerPin(context, reason: 'Work is held with a friend.');
    if (!ok || !context.mounted) return;
  }
  await app.endWork(window);
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WorkDoneScreen()));
}

class WorkDoneScreen extends StatelessWidget {
  const WorkDoneScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final ref = Passages.endWork;
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              PassageView(reference: ref, text: app.passageText(ref), size: 21, align: TextAlign.center),
              const SizedBox(height: 32),
              Text('Leave the rest with Him. Rest now.',
                  textAlign: TextAlign.center, style: textTheme.titleMedium),
              const Spacer(),
              FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Amen')),
            ],
          ),
        ),
      ),
    );
  }
}
