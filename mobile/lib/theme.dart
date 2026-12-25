import 'package:material_ui/material_ui.dart';

/// Exact palette matched to desktop/Appearance.cs and desktop/Dashboard.xaml.
class AppPalette extends ThemeExtension<AppPalette> {
  final Color canvas;
  final Color surface;
  final Color ink;
  final Color muted;
  final Color track;
  final Color accent;
  final Color tint;
  final Color menuFill;
  final Color menuHover;
  final Color warning;
  final Color inputBorder;

  const AppPalette({
    required this.canvas,
    required this.surface,
    required this.ink,
    required this.muted,
    required this.track,
    required this.accent,
    required this.tint,
    required this.menuFill,
    required this.menuHover,
    required this.warning,
    required this.inputBorder,
  });

  static const primaryButton = Color(0xFF126452);
  static const checkGreen = Color(0xFF128365);
  static const heroBg = Color(0xFF123F39);
  static const heroEyebrow = Color(0xFF9FE7CD);
  static const heroBody = Color(0xFFCDF3E4);
  static const heroVersion = Color(0xFFBEEBD9);

  static const light = AppPalette(
    canvas: Color(0xFFF2F6F5),
    surface: Color(0xFFFFFFFF),
    ink: Color(0xFF183D36),
    muted: Color(0xFF506A64),
    track: Color(0xFFE4EFEB),
    accent: Color(0xFF145447),
    tint: Color(0xFFDDF1E9),
    menuFill: Color(0xFFEFFAF5),
    menuHover: Color(0xFFC0EAD9),
    warning: Color(0xFFAC382A),
    inputBorder: Color(0xFFAFCBC2),
  );

  static const dark = AppPalette(
    canvas: Color(0xFF101A1C),
    surface: Color(0xFF1A292C),
    ink: Color(0xFFEBF6F3),
    muted: Color(0xFFADC4C1),
    track: Color(0xFF324548),
    accent: Color(0xFF93E5CD),
    tint: Color(0xFF244A43),
    menuFill: Color(0xFF18312F),
    menuHover: Color(0xFF34665D),
    warning: Color(0xFFFFADA4),
    inputBorder: Color(0xFF3D5A57),
  );

  @override
  AppPalette copyWith({
    Color? canvas,
    Color? surface,
    Color? ink,
    Color? muted,
    Color? track,
    Color? accent,
    Color? tint,
    Color? menuFill,
    Color? menuHover,
    Color? warning,
    Color? inputBorder,
  }) => AppPalette(
    canvas: canvas ?? this.canvas,
    surface: surface ?? this.surface,
    ink: ink ?? this.ink,
    muted: muted ?? this.muted,
    track: track ?? this.track,
    accent: accent ?? this.accent,
    tint: tint ?? this.tint,
    menuFill: menuFill ?? this.menuFill,
    menuHover: menuHover ?? this.menuHover,
    warning: warning ?? this.warning,
    inputBorder: inputBorder ?? this.inputBorder,
  );

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      track: Color.lerp(track, other.track, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      tint: Color.lerp(tint, other.tint, t)!,
      menuFill: Color.lerp(menuFill, other.menuFill, t)!,
      menuHover: Color.lerp(menuHover, other.menuHover, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      inputBorder: Color.lerp(inputBorder, other.inputBorder, t)!,
    );
  }
}

extension PaletteContext on BuildContext {
  AppPalette get palette =>
      Theme.of(this).extension<AppPalette>() ?? AppPalette.light;
}

ThemeData buildTrackerTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final p = isDark ? AppPalette.dark : AppPalette.light;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: AppPalette.primaryButton,
        brightness: brightness,
      ).copyWith(
        surface: p.surface,
        onSurface: p.ink,
        onSurfaceVariant: p.muted,
        primary: isDark ? p.accent : AppPalette.primaryButton,
        onPrimary: isDark ? const Color(0xFF0E2923) : Colors.white,
        primaryContainer: p.tint,
        onPrimaryContainer: p.accent,
        surfaceContainerHighest: p.track,
        error: p.warning,
      );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.canvas,
    extensions: [p],
    dividerColor: p.track,
    appBarTheme: AppBarThemeData(
      backgroundColor: p.canvas,
      foregroundColor: p.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    drawerTheme: DrawerThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: p.canvas,
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      labelStyle: TextStyle(color: p.muted),
      hintStyle: TextStyle(color: p.muted.withValues(alpha: 0.75)),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: p.inputBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: p.inputBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: p.accent, width: 1.8),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: p.track),
      ),
    ),
  );
}

const appPaletteColors = [
  Color(0xFF9265EB),
  Color(0xFFEF853D),
  Color(0xFF31BACD),
  Color(0xFFE56AB2),
  Color(0xFF82B747),
  Color(0xFF697CEA),
  Color(0xFFAC7860),
  Color(0xFFD29FE4),
];

Color baseAppColor(String name) {
  switch (name.toLowerCase()) {
    case 'msedge':
      return const Color(0xFFEFBA30);
    case 'chatgpt':
      return const Color(0xFFEA5866);
    case 'file explorer':
      return const Color(0xFF4A96F3);
    case 'screentracker':
      return const Color(0xFF17AA8E);
    default:
      final hash = name.toLowerCase().codeUnits.fold<int>(
        0,
        (a, b) => a * 31 + b,
      );
      return appPaletteColors[hash.abs() % appPaletteColors.length];
  }
}

Map<String, Color> assignAppColors(Iterable<String> keys) {
  final map = <String, Color>{};
  final used = <Color>{};
  for (final key in keys) {
    var color = baseAppColor(key);
    if (used.contains(color)) {
      color = appPaletteColors.firstWhere(
        (c) => !used.contains(c),
        orElse: () => HSVColor.fromAHSV(
          1,
          used.length * 137.508 % 360,
          0.65,
          0.85,
        ).toColor(),
      );
    }
    map[key] = color;
    used.add(color);
  }
  return map;
}
