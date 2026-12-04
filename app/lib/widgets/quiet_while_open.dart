import 'package:material_ui/material_ui.dart';

import '../controller.dart';

/// Marks a screen as prayer or reading: while it's open (and Abide is in
/// front), notifications are held so nothing interrupts. Nest freely.
class QuietWhileOpen extends StatefulWidget {
  const QuietWhileOpen({super.key, required this.child});
  final Widget child;

  @override
  State<QuietWhileOpen> createState() => _QuietWhileOpenState();
}

class _QuietWhileOpenState extends State<QuietWhileOpen> {
  late final AppController _app;

  @override
  void initState() {
    super.initState();
    _app = AppScope.read(context);
    _app.enterFocus();
  }

  @override
  void dispose() {
    _app.exitFocus();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
