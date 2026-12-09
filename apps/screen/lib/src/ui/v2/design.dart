import 'package:flutter/widgets.dart';

import 'fonts.dart';

/// The identity from spec 709 v2.3, section 3: colours, sizes and the text
/// styles the screen uses. Everything here is in logical pixels on a
/// 1710 × 1080 screen watched from 3 to 5 metres.
class KayanDesign {
  const KayanDesign._();

  static const Color ink = Color(0xFF111111);
  static const Color bar = Color(0xFF333333);

  /// Reads `#RRGGBB` or `#AARRGGBB` from the manager program, falling back to
  /// [fallback] for anything that is not a colour.
  static Color colorFrom(String hex, {Color fallback = bar}) {
    final value = hex.trim();
    if (!value.startsWith('#')) return fallback;
    final digits = value.substring(1);
    if (digits.length != 6 && digits.length != 8) return fallback;
    final parsed = int.tryParse(digits, radix: 16);
    if (parsed == null) return fallback;
    return Color(digits.length == 6 ? 0xFF000000 | parsed : parsed);
  }
  static const Color panel = Color(0xFFF3F3F3);
  static const Color edge = Color(0xFFDCDCDC);
  static const Color edgeDark = Color(0xFFBBBBBB);
  static const Color secondary = Color(0xFF555555);
  static const Color tertiary = Color(0xFF888888);
  static const Color red = Color(0xFFB3261E);
  static const Color redFill = Color(0xFFFFF5F4);
  static const Color redBar = Color(0xFFFDECEB);

  static const String font = 'Tajawal';

  /// The family every piece of text on the screen uses: the show's own font
  /// when the manager names one, the screen's face when it does not. Empty
  /// means the device font («خط الجهاز»).
  static String _family = font;

  /// Sets the family for the whole screen. Called once per build from the
  /// show the manager sent, before any text is drawn.
  static void useFamily(String family) {
    _family = family;
  }

  static const double screenWidth = 1710;
  static const double screenHeight = 1080;
  static const double topBarHeight = 88;
  static const double statusBarHeight = 46;
  static const double tickerHeight = 64;

  /// The empty space between the «إعلانات» label and the moving text.
  static const double tickerLabelGap = 20;

  /// The space the moving text has on an opaque bar: the bar, less the
  /// padding on both sides, the label and the gap. Never below zero.
  static double tickerViewport(double barWidth, double labelWidth) {
    final room = barWidth - 2 * sideMargin - labelWidth - tickerLabelGap;
    return room < 0 ? 0 : room;
  }

  /// True when an opaque bar has room for the label and still leaves the text
  /// somewhere to travel. When it does not, the bar drops the label and uses
  /// the slim padding, so the text still shows.
  static bool tickerLabelFits(double barWidth, double labelWidth) =>
      tickerViewport(barWidth, labelWidth) > 0;

  /// A slim strip: the text height plus a little air, not a fixed 64 px band.
  /// Whole pixels, so the column is never a fraction short.
  static double tickerBarHeight(num fontSize) {
    final wanted = fontSize * 1.5;
    return (wanted < 44 ? 44 : wanted).floorToDouble();
  }
  static const double sideMargin = 32;
  static const double bottomMargin = 26;

  /// Every bundled family ships one file per weight, so the weight picks the
  /// nearest declared file instead of a variation axis. [family] is the name
  /// the manager asked for, resolved through `KayanFonts`.
  static TextStyle style(
    double size, {
    int weight = 400,
    Color color = ink,
    double height = 1.35,
    String? family,
  }) =>
      TextStyle(
        fontFamily: _fontFamily(family),
        fontSize: size,
        height: height,
        color: color,
        fontWeight: FontWeight.values[(weight ~/ 100 - 1).clamp(0, 8)],
      );

  /// The family to hand to a [TextStyle]: the one asked for, else the show's,
  /// and null when the device font is wanted.
  static String? _fontFamily(String? asked) {
    final chosen = asked ?? _family;
    if (chosen.isEmpty || chosen == KayanFonts.system) return null;
    return chosen;
  }

  /// Top bar: the store name at 46 bold on the right, the screen name at 34
  /// on the left.
  static TextStyle get storeName => style(46, weight: 700, color: panel);
  static TextStyle get screenName => style(34, color: panel);
  static TextStyle get panelTitle => style(36, weight: 700);
  static TextStyle get productName => style(30);
  static TextStyle get videoTitle => style(30, color: panel);
  static TextStyle get nextList => style(28);
  static TextStyle get body => style(30);
  static TextStyle get small => style(26);
  static TextStyle get ticker => style(30, color: panel);
  static TextStyle get tickerLabel => style(26, weight: 700, color: panel);
  static TextStyle get callWord => style(96, weight: 700, color: panel);
  static TextStyle get callLine => style(30, color: panel);
  static TextStyle get problem => style(28);
  static TextStyle get button => style(30, weight: 700);

  static BoxDecoration get card => BoxDecoration(
        color: const Color(0xFFFFFFFF),
        border: Border.all(color: edge),
        borderRadius: const BorderRadius.all(Radius.circular(14)),
      );

  static BoxDecoration get problemBox => BoxDecoration(
        color: redFill,
        border: Border.all(color: red, width: 2),
        borderRadius: const BorderRadius.all(Radius.circular(14)),
      );
}
