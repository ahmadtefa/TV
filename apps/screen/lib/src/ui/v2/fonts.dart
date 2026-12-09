/// The Arabic families that ship inside the screen app, and the names the
/// manager program uses for them.
///
/// The manager offers a fixed list of families; every one of them is bundled
/// here with a regular and a bold file, so choosing one on the manager really
/// changes the letters on the screen instead of quietly falling back to the
/// device font. [system] means "خط الجهاز": the device's own Arabic face.
class KayanFonts {
  const KayanFonts._();

  /// The name that means the device font, not a bundled family.
  static const String system = 'system';

  /// The bundled families, spelled the way the manager spells them.
  static const List<String> families = [
    'Cairo',
    'Changa',
    'El Messiri',
    'Reem Kufi',
    'Noto Kufi Arabic',
    'Noto Naskh Arabic',
    'Rubik',
    'Tajawal',
    'Almarai',
    'Amiri',
  ];

  /// The family the screen draws with when the manager names nothing.
  static const String fallback = 'Tajawal';

  /// Lower case, no spaces, no hyphens, no underscores: `Noto Kufi Arabic`,
  /// `noto-kufi-arabic` and `notokufiarabic` all land on the same key.
  static String key(String name) =>
      name.toLowerCase().replaceAll(RegExp(r'[\s_\-]+'), '').trim();

  static final Map<String, String> _byKey = {
    for (final family in families) key(family): family,
    // The identity face from spec 709, still bundled.
    'notosansarabic': 'NotoSansArabic',
    // «خط الجهاز» in the words the manager uses for it.
    key(system): system,
    key('خط الجهاز'): system,
    'device': system,
    'default': system,
  };

  /// The bundled family for a name the manager sent, [system] for the device
  /// font, or null when the screen does not have that family at all.
  static String? resolve(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return fallback;
    return _byKey[key(trimmed)];
  }

  /// True when the manager named a family this screen cannot draw. The screen
  /// then uses [fallback] rather than pretending the choice took effect.
  static bool isMissing(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return false;
    return _byKey[key(trimmed)] == null;
  }

  /// The family the whole screen draws with for a show: the show's own font
  /// when it names one, else the ticker's, else the screen's face. An empty
  /// answer means the device font («خط الجهاز»).
  static String showFamily(String showFont, String tickerFont) {
    final asked = showFont.trim().isNotEmpty ? showFont : tickerFont;
    final resolved = resolve(asked);
    // A name the screen does not have falls back to its own face, never to an
    // arbitrary one.
    if (resolved == null) return fallback;
    if (resolved == system) return '';
    return resolved;
  }

  /// The family to hand to a `TextStyle`: null means the device font.
  static String? textFamily(String name) {
    final family = resolve(name);
    if (family == null || family == system) return null;
    return family;
  }
}
