import 'dart:async';

import 'package:abide_core/abide_core.dart';
import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../widgets/common.dart';
import '../widgets/quiet_while_open.dart';
import 'reader_screen.dart';

/// Morning / midday / evening prayer: an opening line, a short passage,
/// optional silence, and a closing line that points away from the screen.
class OfficeScreen extends StatefulWidget {
  const OfficeScreen({super.key});

  @override
  State<OfficeScreen> createState() => _OfficeScreenState();
}

enum _Phase { reading, silence, closing }

class _OfficeScreenState extends State<OfficeScreen> {
  _Phase _phase = _Phase.reading;
  DateTime? _silenceStart;
  Timer? _ticker;

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _startSilence(Office office) {
    setState(() {
      _phase = _Phase.silence;
      _silenceStart = clock.now();
    });
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final left = _silenceLeft(office);
      if (left == Duration.zero) {
        _ticker?.cancel();
        HapticFeedback.lightImpact();
        setState(() => _phase = _Phase.closing);
      } else {
        setState(() {});
      }
    });
  }

  Duration _silenceLeft(Office office) {
    final end = _silenceStart!.add(Duration(minutes: office.silenceMinutes));
    final left = end.difference(clock.now());
    return left.isNegative ? Duration.zero : left;
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final office = AppController.rhythm.officeAt(app.now());
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return QuietWhileOpen(child: Scaffold(
      appBar: AppBar(title: Text('${office.title} prayer')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(office.opening,
                  style: textTheme.titleMedium?.copyWith(color: scheme.onSurfaceVariant)),
              const SizedBox(height: 28),
              Expanded(
                child: SingleChildScrollView(
                  child: PassageView(
                    reference: office.reference,
                    text: app.passageText(office.reference),
                    size: 22,
                  ),
                ),
              ),
              ...switch (_phase) {
                _Phase.reading => [
                    TextButton(
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => ChapterScreen(
                          bookCode: office.reference.book.code,
                          chapter: office.reference.chapter,
                        ),
                      )),
                      child: Text('Read all of ${office.reference.book.code == 'PSA' ? 'Psalm' : office.reference.book.name} ${office.reference.chapter}'),
                    ),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: () => _startSilence(office),
                      child: Text('${office.silenceMinutes} minutes of silence'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: () => setState(() => _phase = _Phase.closing),
                      child: const Text('Skip the silence'),
                    ),
                  ],
                _Phase.silence => [
                    Center(
                      child: Text(
                        _format(_silenceLeft(office)),
                        style: textTheme.displaySmall?.copyWith(
                            fontWeight: FontWeight.w300, color: scheme.onSurfaceVariant),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: Text('Be still.',
                          style: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                    ),
                    const SizedBox(height: 20),
                    OutlinedButton(
                      onPressed: () {
                        _ticker?.cancel();
                        setState(() => _phase = _Phase.closing);
                      },
                      child: const Text('End silence'),
                    ),
                  ],
                _Phase.closing => [
                    Center(
                      child: Text(office.closing,
                          textAlign: TextAlign.center, style: textTheme.titleLarge),
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Amen'),
                    ),
                  ],
              },
            ],
          ),
        ),
      ),
    ));
  }

  static String _format(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
}
