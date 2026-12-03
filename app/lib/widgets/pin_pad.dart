import 'package:material_ui/material_ui.dart';

/// Numeric keypad for the partner PIN. [onSubmit] returns null on success or
/// a message to show (e.g. "2 tries left").
class PinPad extends StatefulWidget {
  const PinPad({
    super.key,
    required this.title,
    required this.onSubmit,
    this.subtitle,
    this.minLength = 4,
    this.maxLength = 8,
  });

  final String title;
  final String? subtitle;
  final int minLength;
  final int maxLength;
  final Future<String?> Function(String pin) onSubmit;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _pin = '';
  String? _message;
  bool _busy = false;

  void _tap(String d) {
    if (_busy || _pin.length >= widget.maxLength) return;
    setState(() {
      _pin += d;
      _message = null;
    });
  }

  void _back() {
    if (_busy || _pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _submit() async {
    if (_pin.length < widget.minLength) return;
    setState(() => _busy = true);
    final msg = await widget.onSubmit(_pin);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = msg;
      if (msg != null) _pin = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    Widget key(String label, {VoidCallback? onTap, String? semantics}) => Expanded(
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Semantics(
              button: true,
              label: semantics ?? label,
              child: InkWell(
                borderRadius: BorderRadius.circular(40),
                onTap: onTap,
                child: SizedBox(
                  height: 60,
                  child: Center(child: Text(label, style: textTheme.headlineSmall)),
                ),
              ),
            ),
          ),
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.title, style: textTheme.titleLarge, textAlign: TextAlign.center),
        if (widget.subtitle != null) ...[
          const SizedBox(height: 6),
          Text(widget.subtitle!,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
        ],
        const SizedBox(height: 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < (_pin.length < widget.minLength ? widget.minLength : _pin.length); i++)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 6),
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < _pin.length ? scheme.onSurface : Colors.transparent,
                  border: Border.all(color: scheme.onSurfaceVariant),
                ),
              ),
          ],
        ),
        SizedBox(
          height: 28,
          child: Center(
            child: Text(_message ?? '',
                style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          ),
        ),
        for (final row in const [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9']])
          Row(children: [for (final d in row) key(d, onTap: () => _tap(d))]),
        Row(children: [
          key('⌫', onTap: _back, semantics: 'Delete'),
          key('0', onTap: () => _tap('0')),
          key('OK', onTap: _pin.length >= widget.minLength ? _submit : null, semantics: 'Submit PIN'),
        ]),
      ],
    );
  }
}
