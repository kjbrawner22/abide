import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../platform/abide_platform.dart';
import '../widgets/common.dart';

/// What Abide does with your data, checked live where the phone allows it,
/// with how to verify it yourself.
class PrivacyScreen extends StatefulWidget {
  const PrivacyScreen({super.key});

  @override
  State<PrivacyScreen> createState() => _PrivacyScreenState();
}

class _PrivacyScreenState extends State<PrivacyScreen> {
  late final Future<PrivacyCheck> _check = AppScope.read(context).platform.privacyCheck();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final kind = app.platform.kind;
    final textTheme = Theme.of(context).textTheme;
    Widget para(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Text(t, style: textTheme.bodyMedium),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Your privacy')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          para('No account, no ads, no analytics, no tracking. Everything you put in Abide stays on this phone.'),
          const SectionLabel('Checked just now'),
          FutureBuilder<PrivacyCheck>(
            future: _check,
            builder: (context, snap) {
              final c = snap.data;
              if (c == null) return const SizedBox(height: 48);
              return Column(children: _checks(context, kind, c));
            },
          ),
          const SectionLabel('What leaves the phone — only when you act'),
          const _Fact('Calls and texts', 'Open your phone\'s own Phone and Messages apps. Abide never dials or sends.'),
          const _Fact('Backups', 'An encrypted file, made only when you tap Export, sent wherever you choose.'),
          if (kind == PlatformKind.ios)
            const _Fact('Screen Time', 'Apple keeps the apps you choose as private tokens on this phone. Abide never learns which apps you use.'),
          const SectionLabel('What Abide keeps on this phone'),
          const _Fact('Your settings', 'Quiet windows, pause choices, and the apps you allowed or paused.'),
          const _Fact('People', 'Names and numbers you picked, for Call / Text and messages that reach you.'),
          if (app.state.vault == null)
            const _Fact('Journal and prayers', 'Plain text, only on this phone.')
          else
            _Fact('Journal and prayers',
                'Markdown files in your Obsidian vault "${app.state.vault!.name}". They leave this phone only if that vault syncs (Obsidian Sync, iCloud, git…) — Abide itself never sends them.'),
          const _Fact('Pause history', 'What you chose at each pause, for your eyes only. Never shown as stats.'),
          const _Fact('Held notifications', 'Never stored. A peek reads them live from the phone.'),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: OutlinedButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const _StoredData())),
              child: const Text('See everything Abide stores'),
            ),
          ),
          const SectionLabel('Check it yourself'),
          if (kind != PlatformKind.ios) ...[
            const _Fact('Exodus Privacy', 'Exodus Privacy reports the trackers and permissions in apps on Google Play and F-Droid, and its free command-line tool can scan any APK. Abide has no trackers.'),
            const _Fact('On a computer', 'Run: aapt2 dump permissions Abide.apk — there is no android.permission.INTERNET.'),
          ],
          if (kind != PlatformKind.android)
            const _Fact('App Privacy Report', 'iPhone Settings → Privacy & Security → App Privacy Report lists every website each app contacts. Abide\'s list stays empty.'),
          const _Fact('The source code', 'Abide is open source (MIT). Anyone can read exactly what it does.'),
        ],
      ),
    );
  }

  List<Widget> _checks(BuildContext context, PlatformKind kind, PrivacyCheck c) {
    if (!c.checked) {
      return const [_Fact('Preview', 'These checks run on a phone, against the installed app.')];
    }
    if (kind == PlatformKind.ios) {
      return [
        _Check(
          ok: c.backupsExcluded ?? false,
          yes: 'Kept out of iCloud and computer backups',
          no: 'Abide\'s data may be included in iCloud backups',
        ),
        const _Fact('Internet', 'iPhone has no internet permission to check. App Privacy Report (below) shows Abide contacts nothing.'),
      ];
    }
    return [
      _Check(
        ok: c.internet == false && c.networkPermissions.isEmpty,
        yes: 'Abide cannot use the internet',
        no: 'This build can use the internet (${c.networkPermissions.join(', ')})',
        detail: c.internet == false
            ? 'Android blocks every network connection for apps without the internet permission.'
            : 'Development builds include it. Release builds of Abide never do.',
      ),
      _Check(
        ok: c.backupAllowed == false,
        yes: 'No automatic backups',
        no: 'Android may back up Abide\'s data automatically',
        detail: 'Your journal and People never go to Google Drive or a new phone unless you export them.',
      ),
    ];
  }
}

class _Check extends StatelessWidget {
  const _Check({required this.ok, required this.yes, required this.no, this.detail});
  final bool ok;
  final String yes;
  final String no;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: Icon(ok ? Icons.check_circle_outline : Icons.error_outline,
          color: ok ? scheme.primary : scheme.error),
      title: Text(ok ? yes : no),
      subtitle: detail == null ? null : Text(detail!),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.title, this.body);
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => TextRow(title, subtitle: body);
}

/// Everything Abide has saved, exactly as stored.
class _StoredData extends StatelessWidget {
  const _StoredData();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final json = const JsonEncoder.withIndent('  ').convert(app.state.toJson());
    return Scaffold(
      appBar: AppBar(
        title: const Text('Everything Abide stores'),
        actions: [
          IconButton(
            tooltip: 'Copy',
            icon: const Icon(Icons.copy),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: json));
              toast(context, 'Copied.');
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: SelectableText(json, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
      ),
    );
  }
}
