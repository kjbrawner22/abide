import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../widgets/quiet_while_open.dart';

/// A quiet minute (or more). No sound, no stats — just stillness and an end.
class PrayScreen extends StatefulWidget {
  const PrayScreen({
    super.key,
    this.duration = const Duration(minutes: 1),
    this.line = 'Be still, and know that I am God.',
    this.reference = 'Psalm 46:10',
  });

  final Duration duration;
  final String line;
  final String reference;

  @override
  State<PrayScreen> createState() => _PrayScreenState();
}

class _PrayScreenState extends State<PrayScreen> {
  late final DateTime _start = clock.now();
  Timer? _ticker;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted) return;
      final finished = clock.now().difference(_start) >= widget.duration;
      if (finished && !_done) {
        HapticFeedback.lightImpact();
        _ticker?.cancel();
      }
      setState(() => _done = finished);
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final elapsed = clock.now().difference(_start);
    final progress = (elapsed.inMilliseconds / widget.duration.inMilliseconds).clamp(0.0, 1.0);

    return QuietWhileOpen(child: Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            children: [
              const Spacer(flex: 2),
              Text(widget.line,
                  textAlign: TextAlign.center, style: scriptureStyle(context, size: 24)),
              const SizedBox(height: 10),
              Text('— ${widget.reference}',
                  style: TextStyle(color: scheme.onSurfaceVariant)),
              const Spacer(),
              SizedBox(
                width: 160,
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 2,
                  backgroundColor: scheme.outline,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const Spacer(flex: 2),
              AnimatedOpacity(
                opacity: _done ? 1 : 0.35,
                duration: const Duration(milliseconds: 600),
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(_done ? 'Amen' : 'End early'),
                ),
              ),
            ],
          ),
        ),
      ),
    ));
  }
}
