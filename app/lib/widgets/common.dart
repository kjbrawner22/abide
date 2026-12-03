import 'package:abide_core/abide_core.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

const _weekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _weekdayLong = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
  'September', 'October', 'November', 'December'
];

String formatClock(BuildContext context, int hour, int minute) {
  if (MediaQuery.maybeAlwaysUse24HourFormatOf(context) ?? false) {
    return '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
  }
  final h = hour % 12 == 0 ? 12 : hour % 12;
  final m = minute.toString().padLeft(2, '0');
  return '$h:$m ${hour < 12 ? 'AM' : 'PM'}';
}

String formatTime(BuildContext context, DateTime t) => formatClock(context, t.hour, t.minute);

String formatMinuteOfDay(BuildContext context, int m) => formatClock(context, m ~/ 60, m % 60);

String formatDate(DateTime d) =>
    '${_weekdayLong[d.weekday - 1]}, ${_months[d.month - 1]} ${d.day}';

String formatShortDate(DateTime d) => '${_months[d.month - 1].substring(0, 3)} ${d.day}';

String formatWeekdays(Set<int> days) {
  if (days.length == 7) return 'Every day';
  if (days.length == 5 && days.containsAll({1, 2, 3, 4, 5})) return 'Weekdays';
  if (days.length == 2 && days.containsAll({6, 7})) return 'Weekends';
  if (days.length == 1) return '${_weekdayLong[days.first - 1]}s';
  return (days.toList()..sort()).map((d) => _weekdayShort[d - 1]).join(', ');
}

String weekdayShort(int d) => _weekdayShort[d - 1];

String describeWindow(BuildContext context, QuietWindow w) {
  final days = formatWeekdays(w.weekdays);
  if (w.durationMinutes == QuietWindow.minutesPerDay && w.startMinute == 0) {
    return '$days, all day';
  }
  return '$days, ${formatMinuteOfDay(context, w.startMinute)} – ${formatMinuteOfDay(context, w.endMinute)}';
}

String tierLabel(PauseTier t) => switch (t) {
      PauseTier.gentle => 'Gentle',
      PauseTier.firm => 'Firm',
      PauseTier.withFriend => 'With a friend',
    };

String tierDescription(PauseTier t, PauseSettings s) => switch (t) {
      PauseTier.gentle => 'A ${s.gentlePause.inSeconds}-second pause, then continue if you choose.',
      PauseTier.firm => 'A ${_minutes(s.firmPause)} pause before you can continue.',
      PauseTier.withFriend => 'A short pause, then your partner\'s PIN to continue.',
    };

String _minutes(Duration d) =>
    d.inMinutes == 1 ? '1-minute' : (d.inSeconds < 60 ? '${d.inSeconds}-second' : '${d.inMinutes}-minute');

String categoryLabel(AppCategory c) => switch (c) {
      AppCategory.essential => 'Essential',
      AppCategory.messaging => 'Messaging',
      AppCategory.social => 'Social',
      AppCategory.browser => 'Web browsers',
      AppCategory.news => 'News',
      AppCategory.games => 'Games',
      AppCategory.video => 'Video',
      AppCategory.shopping => 'Shopping',
      AppCategory.other => 'Other',
    };

/// Small uppercase label above a group.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.padding});
  final String text;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding ?? const EdgeInsets.fromLTRB(20, 24, 20, 8),
        child: Text(
          text.toUpperCase(),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                letterSpacing: 1.4,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      );
}

/// A passage in serif with its reference beneath.
class PassageView extends StatelessWidget {
  const PassageView({
    super.key,
    required this.reference,
    required this.text,
    this.size = 20,
    this.align = TextAlign.start,
  });

  final Reference reference;
  final String text;
  final double size;
  final TextAlign align;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final cross = align == TextAlign.center ? CrossAxisAlignment.center : CrossAxisAlignment.start;
    return Column(
      crossAxisAlignment: cross,
      children: [
        // No added quote marks: the Bible text carries its own (e.g. Jesus'
        // words), and wrapping it again doubles them.
        Text(text.isEmpty ? '…' : text,
            textAlign: align, style: scriptureStyle(context, size: size)),
        const SizedBox(height: 10),
        Text('— ${reference.label}',
            textAlign: align,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: muted)),
      ],
    );
  }
}

/// A plain text row used for the launcher lists: no icons, no badges.
class TextRow extends StatelessWidget {
  const TextRow(this.label, {super.key, this.onTap, this.trailing, this.subtitle, this.dim = false});

  final String label;
  final String? subtitle;
  final String? trailing;
  final VoidCallback? onTap;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w400,
                            color: dim ? scheme.onSurfaceVariant : scheme.onSurface,
                          )),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(subtitle!,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant)),
                    ),
                ],
              ),
            ),
            if (trailing != null)
              Text(trailing!,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(c, true), child: Text(action)),
      ],
    ),
  );
  return ok ?? false;
}

Future<String?> promptText(
  BuildContext context, {
  required String title,
  String initial = '',
  String hint = '',
  String action = 'Save',
  bool multiline = false,
  bool obscure = false,
  TextInputType? keyboard,
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        obscureText: obscure,
        keyboardType: keyboard ?? (multiline ? TextInputType.multiline : TextInputType.text),
        minLines: multiline ? 3 : 1,
        maxLines: multiline ? 8 : 1,
        decoration: InputDecoration(hintText: hint),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(c, controller.text.trim()),
          child: Text(action),
        ),
      ],
    ),
  );
}

void toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
}
