import 'package:abide_core/abide_core.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../journal_store.dart';
import '../widgets/common.dart';

/// Opens the one-line jot sheet. Enter saves and keeps it open for the next
/// thought. Returns how many were jotted.
Future<int> showJotSheet(BuildContext context) async {
  final saved = <String>[];
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _JotSheet(saved: saved),
  );
  return saved.length;
}

/// The first time: when should the review card show?
Future<void> offerReviewSchedule(BuildContext context) async {
  final app = AppScope.read(context);
  if (app.state.reviewSchedule != null) return;
  final choice = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('When should you go through your inbox?'),
      content: const Text('A card on your home screen invites you. It\'s never a notification, '
          'and it waits until quiet windows end.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, 'off'), child: const Text('No card')),
        TextButton(onPressed: () => Navigator.pop(c, 'choose'), child: const Text('Choose…')),
        TextButton(onPressed: () => Navigator.pop(c, 'daily'), child: const Text('Every day, 7:30 AM')),
      ],
    ),
  );
  switch (choice) {
    case 'daily':
      await app.setReviewSchedule(ReviewSchedule.suggested);
    case 'off':
      await app.setReviewSchedule(ReviewSchedule.suggested.copyWith(enabled: false));
    case 'choose':
      await app.setReviewSchedule(ReviewSchedule.suggested);
      if (context.mounted) {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ReviewScheduleScreen()));
      }
  }
}

class _JotSheet extends StatefulWidget {
  const _JotSheet({required this.saved});
  final List<String> saved;

  @override
  State<_JotSheet> createState() => _JotSheetState();
}

class _JotSheetState extends State<_JotSheet> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    // Clear first, so whatever is typed while saving isn't lost.
    setState(() {
      widget.saved.add(t);
      _error = null;
      _text.clear();
    });
    _focus.requestFocus();
    try {
      await AppScope.read(context).jot(t);
    } on VaultWriteException {
      if (!mounted) return;
      setState(() {
        widget.saved.remove(t);
        _error = 'Couldn\'t save to the vault. Try again.';
        if (_text.text.isEmpty) _text.text = t;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final dim = textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 12, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text('Jot it down', style: textTheme.titleLarge)),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
          ]),
          // In their own column, so the field below keeps its place (and its
          // focus and keyboard) as lines are added.
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final s in widget.saved)
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 8),
                child: Row(children: [
                  Icon(Icons.check, size: 16, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(child: Text(s, style: dim)),
                ]),
              ),
          ]),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextField(
              controller: _text,
              focusNode: _focus,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onEditingComplete: _save, // keeps the keyboard up for the next one
              decoration: InputDecoration(
                hintText: widget.saved.isEmpty ? 'What\'s on your mind?' : 'Anything else?',
                errorText: _error,
                suffixIcon: IconButton(tooltip: 'Save', icon: const Icon(Icons.arrow_upward), onPressed: _save),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('It waits in your inbox until you review it.', style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          ),
        ],
      ),
    );
  }
}

String _weekdayDate(DateTime d) => '${weekdayShort(d.weekday)}, ${formatShortDate(d)}';

/// "Today", "Tomorrow", "Overdue · Dec 4", "Tue, Dec 8".
String dueLabel(DateTime due, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final days = DateTime(due.year, due.month, due.day).difference(today).inDays;
  if (days < 0) return 'Overdue · ${formatShortDate(due)}';
  if (days == 0) return 'Today';
  if (days == 1) return 'Tomorrow';
  return _weekdayDate(due);
}

/// "Wednesday, 7:30 AM", plus when it will really show if a window is in force.
String describeNextReview(BuildContext context, AppController app) {
  final next = app.nextReview();
  if (next == null) return 'No review card is scheduled.';
  String when(DateTime t) {
    final now = app.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(t.year, t.month, t.day).difference(today).inDays;
    final day = d == 0 ? 'Today' : (d == 1 ? 'Tomorrow' : formatDate(t).split(',').first);
    return '$day, ${formatTime(context, t)}';
  }

  final shows = next.shows;
  final base = 'Next: ${when(next.at)}.';
  if (shows == null) return '$base That\'s during a quiet window with no end, so it will show once it ends.';
  if (shows != next.at) return '$base That\'s during a quiet window, so it will show ${when(shows).replaceFirst(',', ' at')}.';
  return base;
}

/// Inbox and todos: sort what was jotted, tick off what's done.
class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key});

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  late final AppController _app;
  int _todo = 0, _done = 0, _dropped = 0;

  @override
  void initState() {
    super.initState();
    _app = AppScope.read(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _app.loadJots();
      _app.markReviewed();
      if (mounted) offerReviewSchedule(context);
    });
  }

  @override
  void dispose() {
    final parts = [
      if (_todo > 0) '$_todo to do',
      if (_done > 0) '$_done done',
      if (_dropped > 0) '$_dropped dropped',
    ];
    if (parts.isNotEmpty) {
      _app.journalStore.logReview('Inbox review: ${parts.join(', ')}').catchError((Object _) {});
    }
    super.dispose();
  }

  Future<void> _run(Future<bool> Function() change) async {
    try {
      if (!await change() && mounted) toast(context, 'It changed in Obsidian, so the list was refreshed.');
    } on VaultWriteException {
      if (mounted) toast(context, 'Couldn\'t save to the vault. Try again.');
    }
  }

  Future<void> _jot() async {
    await showJotSheet(context);
    if (mounted) await offerReviewSchedule(context);
  }

  Future<void> _edit(Jot j) async {
    final text = await promptText(context, title: 'Edit', initial: j.text);
    if (text == null || text.isEmpty || text == j.text) return;
    await _run(() => _app.updateJot(j, j.copyWith(text: text)));
  }

  Future<void> _toTodo(Jot j) async {
    final day = await _pickDay(context, _app, current: j.due);
    if (day == null) return;
    await _run(() async {
      final ok = await _app.makeTodo(j, day.$1);
      if (ok) _todo++;
      return ok;
    });
  }

  Future<void> _setDone(Jot j, bool done) => _run(() async {
        final ok = await _app.setJotDone(j, done);
        if (ok && done) _done++;
        return ok;
      });

  Future<void> _drop(Jot j) => _run(() async {
        final ok = await _app.updateJot(j, null);
        if (ok) _dropped++;
        return ok;
      });

  Future<void> _todoActions(Jot j) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextRow('Edit', onTap: () => Navigator.pop(c, 'edit')),
          TextRow('Change the day', onTap: () => Navigator.pop(c, 'day')),
          TextRow('Back to the inbox', onTap: () => Navigator.pop(c, 'inbox')),
          TextRow('Drop', onTap: () => Navigator.pop(c, 'drop')),
        ]),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'edit':
        await _edit(j);
      case 'day':
        final day = await _pickDay(context, _app, current: j.due);
        if (day != null) {
          await _run(() => _app.updateJot(j, day.$1 == null ? j.copyWith(clearDue: true) : j.copyWith(due: day.$1)));
        }
      case 'inbox':
        await _run(() => _app.updateJot(j, j.copyWith(inInbox: true, clearDue: true)));
      case 'drop':
        await _drop(j);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final now = app.now();
    final weekAgo = DateTime(now.year, now.month, now.day - 7);
    final inbox = [for (final j in app.jots) if (j.inInbox && !j.done) j];
    final todos = [for (final j in app.jots) if (!j.inInbox && !j.done) j]..sort(_byDue);
    final done = [for (final j in app.jots) if (j.done && !j.doneAt!.isBefore(weekAgo)) j];
    Widget empty(String s) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: Text(s, style: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Inbox')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          TextRow('Jot something down', onTap: _jot),
          const SectionLabel('Inbox'),
          if (inbox.isEmpty) empty('Nothing waiting.'),
          for (final j in inbox)
            _Swipe(
              key: ValueKey('i:${j.line}'),
              label: 'Drop',
              onSwiped: () => _drop(j),
              child: _InboxTile(
                jot: j,
                onEdit: () => _edit(j),
                onTodo: () => _toTodo(j),
                onDone: () => _setDone(j, true),
                onDrop: () => _drop(j),
              ),
            ),
          const SectionLabel('To do'),
          if (todos.isEmpty) empty('Nothing on the list.'),
          for (final j in todos)
            _Swipe(
              key: ValueKey('t:${j.line}'),
              label: 'Drop',
              onSwiped: () => _drop(j),
              child: _TodoTile(
                jot: j,
                now: now,
                onChanged: (v) => _setDone(j, v),
                onTap: () => _todoActions(j),
              ),
            ),
          if (done.isNotEmpty) ...[
            const SectionLabel('Done this week'),
            for (final j in done)
              _TodoTile(jot: j, now: now, onChanged: (v) => _setDone(j, v), onTap: () => _edit(j)),
          ],
          const SizedBox(height: 12),
          TextRow(
            'Review schedule',
            subtitle: app.reviewSchedule.enabled
                ? '${formatWeekdays(app.reviewSchedule.weekdays)}, ${formatMinuteOfDay(context, app.reviewSchedule.minute)}'
                : 'Off',
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const ReviewScheduleScreen())),
          ),
        ],
      ),
    );
  }

  /// Overdue and today first, then by day, then undated.
  static int _byDue(Jot a, Jot b) {
    if (a.due == null && b.due == null) return 0;
    if (a.due == null) return 1;
    if (b.due == null) return -1;
    return a.due!.compareTo(b.due!);
  }
}

/// No date · Today · Tomorrow · Next review · Pick…  Returns null if
/// cancelled, `(null,)` for no date.
Future<(DateTime?,)?> _pickDay(BuildContext context, AppController app, {DateTime? current}) async {
  final now = app.now();
  final today = DateTime(now.year, now.month, now.day);
  final tomorrow = DateTime(now.year, now.month, now.day + 1);
  final review = app.nextReview();
  final reviewDay = review == null
      ? null
      : DateTime((review.shows ?? review.at).year, (review.shows ?? review.at).month, (review.shows ?? review.at).day);
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SectionLabel('When?', padding: EdgeInsets.fromLTRB(20, 0, 20, 8)),
        TextRow('No date', onTap: () => Navigator.pop(c, 'none')),
        TextRow('Today', onTap: () => Navigator.pop(c, 'today')),
        TextRow('Tomorrow', onTap: () => Navigator.pop(c, 'tomorrow')),
        if (reviewDay != null && reviewDay.isAfter(tomorrow))
          TextRow('Next review', trailing: _weekdayDate(reviewDay), onTap: () => Navigator.pop(c, 'review')),
        TextRow('Pick a day…', onTap: () => Navigator.pop(c, 'pick')),
      ]),
    ),
  );
  switch (choice) {
    case 'none':
      return (null,);
    case 'today':
      return (today,);
    case 'tomorrow':
      return (tomorrow,);
    case 'review':
      return (reviewDay,);
    case 'pick':
      if (!context.mounted) return null;
      final d = await showDatePicker(
        context: context,
        initialDate: current ?? tomorrow,
        firstDate: today,
        lastDate: DateTime(now.year + 5),
      );
      return d == null ? null : (d,);
  }
  return null;
}

class _InboxTile extends StatelessWidget {
  const _InboxTile({
    required this.jot,
    required this.onEdit,
    required this.onTodo,
    required this.onDone,
    required this.onDrop,
  });
  final Jot jot;
  final VoidCallback onEdit, onTodo, onDone, onDrop;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final created = jot.created;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        InkWell(
          onTap: onEdit,
          child: Row(children: [
            Expanded(child: Text(jot.text, style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w400))),
            if (created != null)
              Text(formatShortDate(created), style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          ]),
        ),
        Row(children: [
          _Action('To do', onTodo),
          _Action('Done', onDone),
          _Action('Drop', onDrop),
        ]),
      ]),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TextButton(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: onTap,
        child: Text(label),
      );
}

class _TodoTile extends StatelessWidget {
  const _TodoTile({required this.jot, required this.now, required this.onChanged, required this.onTap});
  final Jot jot;
  final DateTime now;
  final ValueChanged<bool> onChanged;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final due = jot.due;
    final late = jot.dueBy(now);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 2, 20, 2),
        child: Row(children: [
          Checkbox(value: jot.done, onChanged: (v) => onChanged(v ?? false)),
          const SizedBox(width: 4),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(jot.text,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w400,
                    color: jot.done ? scheme.onSurfaceVariant : scheme.onSurface,
                    decoration: jot.done ? TextDecoration.lineThrough : null,
                  )),
              if (due != null && !jot.done)
                Text(dueLabel(due, now),
                    style: textTheme.bodySmall?.copyWith(color: late ? scheme.primary : scheme.onSurfaceVariant)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Swipe extends StatelessWidget {
  const _Swipe({super.key, required this.label, required this.onSwiped, required this.child});
  final String label;
  final VoidCallback onSwiped;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget hint(Alignment a) => Container(
          color: scheme.surfaceContainerHighest,
          alignment: a,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(label,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant)),
        );
    return Dismissible(
      key: key!,
      onDismissed: (_) => onSwiped(),
      background: hint(Alignment.centerLeft),
      secondaryBackground: hint(Alignment.centerRight),
      child: child,
    );
  }
}

/// Settings → Inbox review: which days, what time, or off.
class ReviewScheduleScreen extends StatelessWidget {
  const ReviewScheduleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = app.reviewSchedule;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    void set(ReviewSchedule n) => app.setReviewSchedule(n);
    bool isPreset(Set<int> days) => s.weekdays.length == days.length && s.weekdays.containsAll(days);

    return Scaffold(
      appBar: AppBar(title: const Text('Inbox review')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: [
          Text(
            'At this time a card on your home screen invites you to go through your inbox. '
            'It\'s never a notification, and it waits until quiet windows end.',
            style: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show the review card'),
            value: s.enabled,
            onChanged: (v) => set(s.copyWith(enabled: v)),
          ),
          if (s.enabled) ...[
            const SectionLabel('Days', padding: EdgeInsets.fromLTRB(0, 16, 0, 8)),
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final (label, days) in [
                ('Every day', {1, 2, 3, 4, 5, 6, 7}),
                ('Weekdays', {1, 2, 3, 4, 5}),
                ('Once a week', {DateTime.saturday}),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: label == 'Once a week' ? s.weekdays.length == 1 : isPreset(days),
                  onSelected: (_) => set(s.copyWith(weekdays: days)),
                ),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [
              for (var d = 1; d <= 7; d++)
                FilterChip(
                  label: Text(weekdayShort(d)),
                  selected: s.weekdays.contains(d),
                  onSelected: (on) {
                    final days = {...s.weekdays};
                    on ? days.add(d) : days.remove(d);
                    if (days.isNotEmpty) set(s.copyWith(weekdays: days));
                  },
                ),
            ]),
            const SectionLabel('Time', padding: EdgeInsets.fromLTRB(0, 16, 0, 0)),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(formatMinuteOfDay(context, s.minute)),
              trailing: const Text('Change'),
              onTap: () async {
                final t = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay(hour: s.minute ~/ 60, minute: s.minute % 60),
                );
                if (t != null) set(s.copyWith(minute: t.hour * 60 + t.minute));
              },
            ),
            const SizedBox(height: 8),
            Text(describeNextReview(context, app),
                style: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
          ],
        ],
      ),
    );
  }
}
