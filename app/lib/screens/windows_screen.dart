import 'package:abide_core/abide_core.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../platform/abide_platform.dart';
import '../widgets/common.dart';
import 'app_picker_screen.dart';
import 'focus_guide_screen.dart';
import 'people_screen.dart';

class WindowsScreen extends StatelessWidget {
  const WindowsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Quiet windows')),
      body: ListView(
        children: [
          for (final w in app.state.windows)
            TextRow(
              w.name,
              subtitle: '${w.scheduled ? describeWindow(context, w) : 'Started by hand'} · ${tierLabel(w.tier)}',
              trailing: w.enabled ? 'On' : 'Off',
              dim: !w.enabled,
              onTap: () => _open(context, w),
            ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: OutlinedButton(
              onPressed: () => _open(
                context,
                QuietWindow(
                  id: app.newId(),
                  name: 'Quiet time',
                  weekdays: {1, 2, 3, 4, 5, 6, 7},
                  startMinute: 12 * 60,
                  endMinute: 13 * 60,
                  blockedCategories: distractingCategories,
                ),
                isNew: true,
              ),
              child: const Text('Add a window'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _open(BuildContext context, QuietWindow w, {bool isNew = false}) async {
    final app = AppScope.read(context);
    if (!isNew && app.needsPinToEdit(w)) {
      final ok = await askPartnerPin(context, reason: 'This window is held with a friend.');
      if (!ok || !context.mounted) return;
    }
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => WindowEditor(initial: w, isNew: isNew),
    ));
  }
}

class WindowEditor extends StatefulWidget {
  const WindowEditor({super.key, required this.initial, this.isNew = false});
  final QuietWindow initial;
  final bool isNew;

  @override
  State<WindowEditor> createState() => _WindowEditorState();
}

class _WindowEditorState extends State<WindowEditor> {
  late QuietWindow _w = widget.initial;
  late final _name = TextEditingController(text: widget.initial.name);
  int? _iosSelectionCount;
  int? _iosAllowedCount;

  String _appNames(AppController app, Set<String> ids) {
    if (ids.isEmpty) return 'None';
    final names = [for (final id in ids) app.appById(id)?.label ?? id]..sort();
    return names.length <= 3 ? names.join(', ') : '${names.take(3).join(', ')} +${names.length - 3}';
  }

  Future<void> _pickApps({required bool allowed}) async {
    final picked = await Navigator.of(context).push<Set<String>>(MaterialPageRoute(
      builder: (_) => AppPickerScreen(
        title: allowed ? 'Always allowed here' : 'Always paused here',
        explanation: allowed
            ? 'These open without a pause during "${_w.name}", even if their category is paused.'
            : 'These pause during "${_w.name}", even if their category isn\'t paused.',
        selected: allowed ? _w.allowedAppIds : _w.blockedAppIds,
      ),
    ));
    if (picked == null) return;
    setState(() => _w = allowed
        ? _w.copyWith(allowedAppIds: picked, blockedAppIds: _w.blockedAppIds.difference(picked))
        : _w.copyWith(blockedAppIds: picked, allowedAppIds: _w.allowedAppIds.difference(picked)));
  }

  bool get _allDay => _w.startMinute == _w.endMinute;

  Future<void> _pickTime(bool start) async {
    final m = start ? _w.startMinute : _w.endMinute;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
    );
    if (t == null) return;
    final v = t.hour * 60 + t.minute;
    setState(() => _w = start ? _w.copyWith(startMinute: v) : _w.copyWith(endMinute: v));
  }

  Future<void> _save() async {
    final app = AppScope.read(context);
    final name = _name.text.trim().isEmpty ? 'Quiet time' : _name.text.trim();
    final w = _w.copyWith(name: name);
    await app.update((s) => s.upsertWindow(w));
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final app = AppScope.read(context);
    if (await confirm(context,
        title: 'Delete "${_w.name}"?', message: 'This window will stop.', action: 'Delete')) {
      await app.update((s) => s.removeWindow(_w.id));
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final isIos = app.platform.kind == PlatformKind.ios;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isNew ? 'New window' : _w.name),
        actions: [TextButton(onPressed: _save, child: const Text('Save'))],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('On'),
            value: _w.enabled,
            onChanged: (v) => setState(() => _w = _w.copyWith(enabled: v)),
          ),
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name')),
          const SectionLabel('Kind', padding: EdgeInsets.fromLTRB(0, 24, 0, 8)),
          Wrap(spacing: 8, children: [
            for (final k in WindowKind.values)
              ChoiceChip(
                label: Text(switch (k) {
                  WindowKind.sabbath => 'Sabbath',
                  WindowKind.night => 'Night',
                  WindowKind.prayer => 'Prayer',
                  WindowKind.work => 'Work',
                  WindowKind.custom => 'Other',
                }),
                selected: _w.kind == k,
                onSelected: (_) => setState(() => _w = _w.copyWith(kind: k)),
              ),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('On a schedule'),
            subtitle: Text(_w.scheduled
                ? 'Runs on the days and times below.'
                : _w.kind == WindowKind.work
                    ? 'Start it from the home screen with "Begin work".'
                    : 'Only runs when started by hand.'),
            value: _w.scheduled,
            onChanged: (v) => setState(() => _w = _w.copyWith(scheduled: v)),
          ),
          if (_w.scheduled) ...[
            const SectionLabel('Days', padding: EdgeInsets.fromLTRB(0, 24, 0, 8)),
            Wrap(spacing: 6, children: [
              for (var d = 1; d <= 7; d++)
                FilterChip(
                  label: Text(weekdayShort(d)),
                  selected: _w.weekdays.contains(d),
                  onSelected: (on) {
                    final days = {..._w.weekdays};
                    on ? days.add(d) : days.remove(d);
                    if (days.isEmpty) return;
                    setState(() => _w = _w.copyWith(weekdays: days));
                  },
                ),
            ]),
            const SectionLabel('Time', padding: EdgeInsets.fromLTRB(0, 24, 0, 8)),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('All day'),
              value: _allDay,
              onChanged: (v) => setState(() => _w = v
                  ? _w.copyWith(startMinute: 0, endMinute: 0)
                  : _w.copyWith(startMinute: 9 * 60, endMinute: 17 * 60)),
            ),
            if (!_allDay)
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _pickTime(true),
                    child: Text('From ${formatMinuteOfDay(context, _w.startMinute)}'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _pickTime(false),
                    child: Text('To ${formatMinuteOfDay(context, _w.endMinute)}'),
                  ),
                ),
              ]),
            if (!_allDay && _w.crossesMidnight)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Runs overnight into the next morning.',
                    style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              ),
          ],
          const SectionLabel('What pauses', padding: EdgeInsets.fromLTRB(0, 24, 0, 8)),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Only allow the apps I choose'),
            subtitle: const Text('Everything else pauses. Phone, Messages and Maps always work.'),
            value: _w.allowOnly,
            onChanged: (v) => setState(() => _w = _w.copyWith(allowOnly: v)),
          ),
          if (isIos) ...[
            if (!_w.allowOnly) ...[
              Text(
                'On iPhone you choose apps and categories with Apple\'s picker.',
                style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () async {
                  final n = await app.platform.chooseAppsForWindow(_w.id);
                  if (n != null) setState(() => _iosSelectionCount = n);
                },
                child: Text(_iosSelectionCount == null
                    ? 'Choose apps to pause'
                    : '$_iosSelectionCount selected · change'),
              ),
              const SizedBox(height: 8),
            ],
            OutlinedButton(
              onPressed: () async {
                final n = await app.platform.chooseAppsForWindow(_w.id, allowedList: true);
                if (n != null) setState(() => _iosAllowedCount = n);
              },
              child: Text(_iosAllowedCount == null
                  ? 'Choose apps always allowed here'
                  : '$_iosAllowedCount allowed · change'),
            ),
          ] else ...[
            if (!_w.allowOnly)
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final c in AppCategory.values.where((c) => c != AppCategory.essential))
                  FilterChip(
                    label: Text(categoryLabel(c)),
                    selected: _w.blockedCategories.contains(c),
                    onSelected: (on) {
                      final cats = {..._w.blockedCategories};
                      on ? cats.add(c) : cats.remove(c);
                      setState(() => _w = _w.copyWith(blockedCategories: cats));
                    },
                  ),
              ]),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Always allowed here'),
              subtitle: Text(_appNames(app, _w.allowedAppIds)),
              trailing: const Text('Choose'),
              onTap: () => _pickApps(allowed: true),
            ),
            if (!_w.allowOnly)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Always paused here'),
                subtitle: Text(_appNames(app, _w.blockedAppIds)),
                trailing: const Text('Choose'),
                onTap: () => _pickApps(allowed: false),
              ),
          ],
          const SectionLabel('Notifications', padding: EdgeInsets.fromLTRB(0, 24, 0, 8)),
          if (isIos)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Set up a Focus for this window'),
              subtitle: const Text('iPhone holds notifications with Focus. Abide shows you how.'),
              trailing: const Text('Show me'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => FocusGuideScreen(window: _w),
              )),
            )
          else ...[
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Hold notifications from paused apps'),
              subtitle: const Text('They wait quietly until the window ends. People always reach you.'),
              value: _w.holdNotifications,
              onChanged: (v) => setState(() => _w = _w.copyWith(holdNotifications: v)),
            ),
            if (_w.holdNotifications)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Messaging apps: only People notify'),
                subtitle: Text(_w.peopleOnlyMessaging
                    ? 'Signal, WhatsApp and other chats stay open; messages from others wait quietly until the window ends.'
                    : 'Every message from chat apps reaches you.'),
                value: _w.peopleOnlyMessaging,
                onChanged: (v) => setState(() => _w = _w.copyWith(peopleOnlyMessaging: v)),
              ),
            if (_w.holdNotifications)
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Peeks', style: textTheme.titleMedium),
                    Text(
                      _w.peeks == 0
                          ? 'No looking until the window ends.'
                          : 'Times you can look at what\'s held.',
                      style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ]),
                ),
                IconButton(
                  tooltip: 'Fewer peeks',
                  onPressed: _w.peeks > 0 ? () => setState(() => _w = _w.copyWith(peeks: _w.peeks - 1)) : null,
                  icon: const Icon(Icons.remove),
                ),
                SizedBox(
                  width: 24,
                  child: Text('${_w.peeks}', textAlign: TextAlign.center, style: textTheme.titleMedium),
                ),
                IconButton(
                  tooltip: 'More peeks',
                  onPressed: _w.peeks < QuietWindow.maxPeeks
                      ? () => setState(() => _w = _w.copyWith(peeks: _w.peeks + 1))
                      : null,
                  icon: const Icon(Icons.add),
                ),
              ]),
          ],
          const SectionLabel('When you reach for a paused app',
              padding: EdgeInsets.fromLTRB(0, 24, 0, 8)),
          RadioGroup<PauseTier>(
            groupValue: _w.tier,
            onChanged: (v) => setState(() => _w = _w.copyWith(tier: v)),
            child: Column(children: [
          for (final t in PauseTier.values)
            RadioListTile<PauseTier>(
              contentPadding: EdgeInsets.zero,
              value: t,
              enabled: !(t == PauseTier.withFriend && !app.canUseFriendTier),
              title: Text(tierLabel(t)),
              subtitle: Text(t == PauseTier.withFriend && !app.canUseFriendTier
                  ? 'Set up a partner with a PIN in People first.'
                  : tierDescription(t, app.state.pauseSettings)),
            ),
            ]),
          ),
          const SizedBox(height: 24),
          FilledButton(onPressed: _save, child: const Text('Save')),
          if (!widget.isNew)
            TextButton(onPressed: _delete, child: const Text('Delete this window')),
        ],
      ),
    );
  }
}
