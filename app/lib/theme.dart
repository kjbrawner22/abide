import 'package:material_ui/material_ui.dart';

/// Calm, near-monochrome palette. One muted olive accent, used sparingly for
/// the single primary action on a screen. No red anywhere: nothing here is an
/// alarm.
class AbideColors {
  const AbideColors._();

  static const lightBg = Color(0xFFF5F3EE);
  static const lightSurface = Color(0xFFFBFAF7);
  static const lightInk = Color(0xFF1F1D1A);
  static const lightMuted = Color(0xFF6E6A63);
  static const lightLine = Color(0xFFDDD8CE);
  static const lightAccent = Color(0xFF55654A);

  static const darkBg = Color(0xFF121110);
  static const darkSurface = Color(0xFF1B1A18);
  static const darkInk = Color(0xFFECE8E0);
  static const darkMuted = Color(0xFF9A958C);
  static const darkLine = Color(0xFF2E2C28);
  static const darkAccent = Color(0xFFA9B798);
}

/// Literata (SIL OFL, bundled) — designed for long reading on screens.
const serifFamily = 'Literata';
const serifFallback = ['Georgia', 'Noto Serif', 'serif'];

ThemeData abideTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final bg = dark ? AbideColors.darkBg : AbideColors.lightBg;
  final surface = dark ? AbideColors.darkSurface : AbideColors.lightSurface;
  final ink = dark ? AbideColors.darkInk : AbideColors.lightInk;
  final muted = dark ? AbideColors.darkMuted : AbideColors.lightMuted;
  final line = dark ? AbideColors.darkLine : AbideColors.lightLine;
  final accent = dark ? AbideColors.darkAccent : AbideColors.lightAccent;

  final scheme = ColorScheme(
    brightness: b,
    primary: accent,
    onPrimary: dark ? AbideColors.darkBg : Colors.white,
    secondary: ink,
    onSecondary: bg,
    // Selected chips and segments: a quiet olive tint, not solid black.
    secondaryContainer: dark ? const Color(0xFF2C3328) : const Color(0xFFE3E7DC),
    onSecondaryContainer: ink,
    error: dark ? const Color(0xFFD6A38F) : const Color(0xFF8A4B36),
    onError: bg,
    surface: surface,
    onSurface: ink,
    onSurfaceVariant: muted,
    outline: line,
    outlineVariant: line,
    surfaceContainerHighest: surface,
  );

  final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: b);
  final text = base.textTheme.apply(bodyColor: ink, displayColor: ink);

  return base.copyWith(
    scaffoldBackgroundColor: bg,
    canvasColor: bg,
    dividerColor: line,
    splashFactory: NoSplash.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge?.copyWith(fontWeight: FontWeight.w500),
    ),
    textTheme: text.copyWith(
      displayMedium: text.displayMedium?.copyWith(fontWeight: FontWeight.w300, letterSpacing: -1),
      headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w400),
      bodyMedium: text.bodyMedium?.copyWith(height: 1.45),
      labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w500, letterSpacing: 0.2),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        foregroundColor: ink,
        side: BorderSide(color: line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: muted),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: line)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: line)),
    ),
    listTileTheme: ListTileThemeData(iconColor: muted, textColor: ink),
    // Time picker: a visible dial and a quiet AM/PM toggle (not solid black).
    timePickerTheme: TimePickerThemeData(
      backgroundColor: surface,
      dialBackgroundColor: bg,
      dayPeriodColor: WidgetStateColor.resolveWith((states) => states.contains(WidgetState.selected)
          ? (dark ? const Color(0xFF2C3328) : const Color(0xFFE3E7DC))
          : Colors.transparent),
      dayPeriodTextColor: ink,
      dayPeriodBorderSide: BorderSide(color: line),
    ),
    switchTheme: SwitchThemeData(
      trackOutlineColor: WidgetStatePropertyAll(line),
    ),
  );
}

/// Scripture style: serif, generous line height.
TextStyle scriptureStyle(BuildContext context, {double size = 20}) => TextStyle(
      fontFamily: serifFamily,
      fontFamilyFallback: serifFallback,
      fontSize: size,
      height: 1.55,
      color: Theme.of(context).colorScheme.onSurface,
    );
