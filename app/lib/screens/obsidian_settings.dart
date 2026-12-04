import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../widgets/common.dart';

/// Settings row: connect or manage the Obsidian vault.
class ObsidianRow extends StatelessWidget {
  const ObsidianRow({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final v = app.state.vault;
    if (v == null) {
      return TextRow(
        'Connect Obsidian vault',
        subtitle: 'Keep prayers and journal as Markdown in your vault',
        onTap: () => connectVault(context),
      );
    }
    return TextRow(
      'Obsidian vault: ${v.name}',
      subtitle: 'Prayers in ${v.layout.prayersFolder} · notes in your daily notes',
      onTap: () => _manage(context),
    );
  }

  Future<void> _manage(BuildContext context) async {
    final app = AppScope.read(context);
    final v = app.state.vault!;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SectionLabel('Obsidian vault "${v.name}"'),
          TextRow('Open the prayer list in Obsidian', onTap: () => Navigator.pop(c, 'open')),
          TextRow('Disconnect', dim: true, onTap: () => Navigator.pop(c, 'disconnect')),
        ]),
      ),
    );
    if (!context.mounted) return;
    if (choice == 'open') {
      final ok = await app.platform.openInObsidian(v.name, v.layout.prayerListBase);
      if (!ok && context.mounted) toast(context, 'Obsidian isn\'t installed on this phone.');
    } else if (choice == 'disconnect') {
      if (await confirm(context,
          title: 'Disconnect "${v.name}"?',
          message: 'Your prayers and notes stay in the vault. Abide\'s journal will start empty on this phone.',
          action: 'Disconnect')) {
        await app.disconnectVault();
      }
    }
  }
}

/// Pick the vault folder, connect, and offer to move existing entries in.
Future<void> connectVault(BuildContext context) async {
  final app = AppScope.read(context);
  final info = await app.platform.pickVault();
  if (info == null || !context.mounted) return;
  if (!info.isVault &&
      !await confirm(context,
          title: 'Not an Obsidian vault?',
          message: '"${info.name}" has no .obsidian folder. Pick the vault\'s main folder, or use this one anyway.',
          action: 'Use anyway')) {
    return;
  }
  await app.connectVault(info);
  final count = app.state.journal.length;
  if (!context.mounted) return;
  if (count == 0) {
    toast(context, 'Connected to "${info.name}".');
    return;
  }
  final move = await confirm(context,
      title: 'Move your journal into "${info.name}"?',
      message: 'Your $count ${count == 1 ? 'entry' : 'entries'} will become notes in the vault: prayers in '
          '${app.state.vault!.layout.prayersFolder}, notes in the daily note of the day you wrote them.',
      action: 'Move');
  if (!move) return;
  final moved = await app.moveJournalToVault();
  if (!context.mounted) return;
  final left = app.state.journal.length;
  toast(context, left == 0 ? 'Moved $moved into the vault.' : 'Moved $moved; $left couldn\'t be saved and stayed in Abide.');
}
