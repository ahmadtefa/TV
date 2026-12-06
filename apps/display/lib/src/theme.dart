import 'package:material_ui/material_ui.dart';

class KayanColors {
  static const Color background = Color(0xFF070D18);
  static const Color surface = Color(0xFF0E1626);
  static const Color surfaceHigh = Color(0xFF141E33);
  static const Color border = Color(0xFF1E2A44);
  static const Color accent = Color(0xFF2DD4A7);
  static const Color gold = Color(0xFFE0B252);
  static const Color danger = Color(0xFFE5484D);
  static const Color text = Color(0xFFE9EEF7);
  static const Color textDim = Color(0xFF9AA7BD);
}

const String kFontFamily = 'Almarai';

ThemeData kayanTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: KayanColors.background,
    colorScheme: base.colorScheme.copyWith(
      primary: KayanColors.accent,
      secondary: KayanColors.gold,
      error: KayanColors.danger,
      surface: KayanColors.surface,
    ),
    textTheme: base.textTheme.apply(
      fontFamily: kFontFamily,
      bodyColor: KayanColors.text,
      displayColor: KayanColors.text,
    ),
  );
}
