import 'dart:typed_data';

import 'package:abide_core/abide_core.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../backup.dart';
import '../controller.dart';
import '../platform/abide_platform.dart';
import '../widgets/common.dart';
import 'all_apps_screen.dart';
import 'inbox_screen.dart';
import 'people_screen.dart';
import 'obsidian_settings.dart';
import 'privacy_screen.dart';
import 'windows_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  void _push(BuildContext context, Widget w) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = app.state;
    final status = app.blockingStatus;
    final kind = app.platform.kind;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          const SectionLabel('Pausing'),
          TextRow('Quiet windows',
              subtitle: '${s.windows.where((w) => w.enabled).length} on',
              onTap: () => _push(context, const WindowsScreen())),
          TextRow('People & partner',
              subtitle: s.partner == null ? '${s.people.length} people' : 'Partner: ${s.partner!.person.name}',
              onTap: () => _push(context, const PeopleScreen())),
          if (kind == PlatformKind.android || kind == PlatformKind.other)
            TextRow('Apps', subtitle: 'Categories and exceptions',
                onTap: () => _push(context, const ManageAppsScreen())),
          if (kind == PlatformKind.android)
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              title: const Text('Quiet while praying and reading'),
              subtitle: const Text(
                  'Prayer, Scripture and the journal hold notifications while open. Calls, alarms and your People still reach you.'),
              value: s.quietWhileReading,
              onChanged: (v) => app.update((x) => x.copyWith(quietWhileReading: v)),
            ),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            title: const Text('Hide "Call" during Night Watch'),
            subtitle: const Text('Text is still offered.'),
            value: s.hideCallAtNight,
            onChanged: (v) => app.update((x) => x.copyWith(hideCallAtNight: v)),
          ),
          _DurationRow(
            label: 'Gentle pause',
            value: s.pauseSettings.gentlePause,
            options: const [Duration(seconds: 5), Duration(seconds: 10), Duration(seconds: 20), Duration(seconds: 30)],
            onChanged: (d) => app.update((x) => x.copyWith(
                pauseSettings: PauseSettings(
                    gentlePause: d,
                    firmPause: x.pauseSettings.firmPause,
                    passLength: x.pauseSettings.passLength))),
          ),
          _DurationRow(
            label: 'Firm pause',
            value: s.pauseSettings.firmPause,
            options: const [Duration(minutes: 1), Duration(minutes: 3), Duration(minutes: 5), Duration(minutes: 10), Duration(minutes: 15)],
            onChanged: (d) => app.update((x) => x.copyWith(
                pauseSettings: PauseSettings(
                    gentlePause: x.pauseSettings.gentlePause,
                    firmPause: d,
                    passLength: x.pauseSettings.passLength))),
          ),
          _DurationRow(
            label: 'After continuing, allow for',
            value: s.pauseSettings.passLength,
            options: const [Duration(minutes: 5), Duration(minutes: 10), Duration(minutes: 15), Duration(minutes: 30)],
            onChanged: (d) => app.update((x) => x.copyWith(
                pauseSettings: PauseSettings(
                    gentlePause: x.pauseSettings.gentlePause,
                    firmPause: x.pauseSettings.firmPause,
                    passLength: d))),
          ),
          const SectionLabel('Phone setup'),
          if (!status.supported)
            const TextRow('Preview mode',
                subtitle: 'Pausing other apps works on Android and iPhone.', dim: true)
          else ...[
            TextRow(
              kind == PlatformKind.ios ? 'Screen Time access' : 'Pause other apps',
              subtitle: status.authorized
                  ? 'On'
                  : kind == PlatformKind.ios
                      ? 'Needed so Abide can pause apps during quiet windows'
                      : 'Turn on Abide in Accessibility settings',
              onTap: status.authorized ? null : () => app.platform.requestBlocking(),
            ),
            if (kind == PlatformKind.android) ...[
              TextRow('Hold notifications',
                  subtitle: status.notificationAccess
                      ? 'On — paused apps wait quietly during windows'
                      : 'Let Abide hold notifications from paused apps',
                  onTap: status.notificationAccess ? null : () => app.platform.requestNotificationAccess()),
              TextRow('Quiet mode',
                  subtitle: status.quietModeAccess
                      ? 'On — silent during windows, except calls, alarms and what you allow'
                      : 'Let Abide turn on Do Not Disturb during windows',
                  onTap: status.quietModeAccess ? null : () => app.platform.requestQuietModeAccess()),
            ],
            if (kind == PlatformKind.android)
              TextRow('Home screen',
                  subtitle: status.isDefaultLauncher
                      ? 'Abide is your home screen'
                      : 'Make Abide your home screen',
                  onTap: () => app.platform.openLauncherSettings()),
          ],
          const SectionLabel('Reading'),
          TextRow('Your name',
              subtitle: s.userName.isEmpty ? 'Used only in texts you send' : s.userName,
              onTap: () async {
                final v = await promptText(context, title: 'Your name', initial: s.userName);
                if (v != null) await app.update((x) => x.copyWith(userName: v));
              }),
          RadioGroup<String>(
            groupValue: s.translationId,
            onChanged: (v) => app.update((x) => x.copyWith(translationId: v)),
            child: Column(children: [
              for (final t in translations.entries)
                RadioListTile<String>(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  value: t.key,
                  title: Text(t.value),
                ),
            ]),
          ),
          TextRow('Inbox review',
              subtitle: app.reviewSchedule.enabled
                  ? '${formatWeekdays(app.reviewSchedule.weekdays)}, ${formatMinuteOfDay(context, app.reviewSchedule.minute)}'
                  : 'Off',
              onTap: () => _push(context, const ReviewScheduleScreen())),
          const SectionLabel('Your data'),
          const ObsidianRow(),
          TextRow('Your privacy',
              subtitle: 'What stays on this phone, checked live',
              onTap: () => _push(context, const PrivacyScreen())),
          TextRow('Export a backup',
              subtitle: 'Encrypted with a password you choose',
              onTap: () => _export(context, app)),
          TextRow('Restore from a backup', onTap: () => _import(context, app)),
          const SectionLabel('About'),
          const TextRow('Abide',
              subtitle:
                  'No account, no ads, no tracking. Everything stays on this phone.\n'
                  'Scripture: World English Bible and King James Version (public domain).',
              dim: true),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Future<void> _export(BuildContext context, AppController app) async {
    final pw = await promptText(context,
        title: 'Choose a password', hint: 'You will need it to restore', obscure: true, action: 'Export');
    if (pw == null || pw.length < 6) {
      if (pw != null && context.mounted) toast(context, 'Use at least 6 characters.');
      return;
    }
    final bytes = await const Backup().encrypt(app.state, pw);
    final d = app.now();
    final name = 'abide-backup-${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}.json';
    await SharePlus.instance.share(ShareParams(
      files: [XFile.fromData(Uint8List.fromList(bytes), name: name, mimeType: 'application/json')],
      fileNameOverrides: [name],
    ));
  }

  Future<void> _import(BuildContext context, AppController app) async {
    final files = await FilePicker.pickFiles();
    if (files.isEmpty) return;
    final bytes = await files.single.readAsBytes();
    if (!context.mounted) return;
    final pw = await promptText(context, title: 'Backup password', obscure: true, action: 'Open');
    if (pw == null || !context.mounted) return;
    try {
      final restored = await const Backup().decrypt(bytes, pw);
      if (!context.mounted) return;
      if (await confirm(context,
          title: 'Replace everything?',
          message: 'Your current windows, people and journal on this phone will be replaced by the backup.',
          action: 'Replace')) {
        await app.update((_) => restored);
        if (context.mounted) toast(context, 'Restored.');
      }
    } on BackupException catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }
}

class _DurationRow extends StatelessWidget {
  const _DurationRow({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final Duration value;
  final List<Duration> options;
  final ValueChanged<Duration> onChanged;

  static String fmt(Duration d) => d.inSeconds < 60 ? '${d.inSeconds}s' : '${d.inMinutes} min';

  @override
  Widget build(BuildContext context) => TextRow(
        label,
        trailing: fmt(value),
        onTap: () async {
          final d = await showModalBottomSheet<Duration>(
            context: context,
            builder: (c) => SafeArea(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                SectionLabel(label),
                for (final o in options)
                  TextRow(fmt(o), trailing: o == value ? '✓' : null, onTap: () => Navigator.pop(c, o)),
              ]),
            ),
          );
          if (d != null) onChanged(d);
        },
      );
}
