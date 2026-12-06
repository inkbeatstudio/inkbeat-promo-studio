import 'package:flutter/material.dart';

@immutable
class InkBeatColors {
  const InkBeatColors({
    required this.brightness,
    required this.background,
    required this.panel,
    required this.raised,
    required this.text,
    required this.muted,
    required this.accent,
    required this.onAccent,
    required this.danger,
    required this.success,
  });

  final Brightness brightness;
  final Color background;
  final Color panel;
  final Color raised;
  final Color text;
  final Color muted;
  final Color accent;
  final Color onAccent;
  final Color danger;
  final Color success;

  static const InkBeatColors dark = InkBeatColors(
    brightness: Brightness.dark,
    background: Color(0xFF101216),
    panel: Color(0xFF191C22),
    raised: Color(0xFF242832),
    text: Color(0xFFF2F4F7),
    muted: Color(0xFFA7AFBD),
    accent: Color(0xFF9AB8FF),
    onAccent: Color(0xFF101216),
    danger: Color(0xFFF28B82),
    success: Color(0xFF79C7A4),
  );

  static const InkBeatColors light = InkBeatColors(
    brightness: Brightness.light,
    background: Color(0xFFF5F6F8),
    panel: Color(0xFFFFFFFF),
    raised: Color(0xFFECEEF2),
    text: Color(0xFF161922),
    muted: Color(0xFF5A6372),
    accent: Color(0xFF3159A8),
    onAccent: Color(0xFFFFFFFF),
    danger: Color(0xFFB3261E),
    success: Color(0xFF1E7A52),
  );

  Map<String, Color> toMap() => <String, Color>{
        'background': background,
        'panel': panel,
        'raised': raised,
        'text': text,
        'muted': muted,
        'accent': accent,
        'onAccent': onAccent,
        'danger': danger,
        'success': success,
      };
}

class Space {
  const Space._();
  static const double xs = 4;
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

const double kTouchTarget = 48;

ThemeData buildTheme(InkBeatColors c) {
  final scheme = ColorScheme(
    brightness: c.brightness,
    primary: c.accent,
    onPrimary: c.onAccent,
    secondary: c.accent,
    onSecondary: c.onAccent,
    error: c.danger,
    onError: c.brightness == Brightness.dark ? c.background : c.panel,
    surface: c.panel,
    onSurface: c.text,
    onSurfaceVariant: c.muted,
    surfaceContainerHighest: c.raised,
    outline: c.muted,
  );
  final base = ThemeData(
    useMaterial3: true,
    fontFamily: 'Inter',
    colorScheme: scheme,
    scaffoldBackgroundColor: c.background,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard,
  );
  return base.copyWith(
    extensions: <ThemeExtension<dynamic>>[InkBeatThemeColors(c)],
    appBarTheme: AppBarTheme(
      backgroundColor: c.panel,
      foregroundColor: c.text,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      color: c.panel,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.raised),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(kTouchTarget, kTouchTarget),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(kTouchTarget, kTouchTarget),
        foregroundColor: c.text,
        side: BorderSide(color: c.muted),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
    textTheme: base.textTheme.apply(bodyColor: c.text, displayColor: c.text),
  );
}

@immutable
class InkBeatThemeColors extends ThemeExtension<InkBeatThemeColors> {
  const InkBeatThemeColors(this.colors);

  final InkBeatColors colors;

  static InkBeatColors of(BuildContext context) {
    final ext = Theme.of(context).extension<InkBeatThemeColors>();
    return ext?.colors ?? InkBeatColors.dark;
  }

  @override
  InkBeatThemeColors copyWith({InkBeatColors? colors}) =>
      InkBeatThemeColors(colors ?? this.colors);

  @override
  InkBeatThemeColors lerp(ThemeExtension<InkBeatThemeColors>? other, double t) {
    if (other is! InkBeatThemeColors) return this;
    return t < 0.5 ? this : other;
  }
}
