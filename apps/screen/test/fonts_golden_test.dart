import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:kayan_screen/src/ui/v2/fonts.dart';

/// The file stem of each family, so the test loads the same files the app
/// ships.
const Map<String, String> _stems = {
  'Cairo': 'Cairo',
  'Changa': 'Changa',
  'El Messiri': 'ElMessiri',
  'Reem Kufi': 'ReemKufi',
  'Noto Kufi Arabic': 'NotoKufiArabic',
  'Noto Naskh Arabic': 'NotoNaskhArabic',
  'Rubik': 'Rubik',
  'Tajawal': 'Tajawal',
  'Almarai': 'Almarai',
  'Amiri': 'Amiri',
};

/// Registers the bundled files with the test engine, the way the app has them
/// at run time. Without this every line would be drawn in the test font and the
/// picture would prove nothing.
Future<void> _loadFonts() async {
  for (final entry in _stems.entries) {
    final loader = FontLoader(entry.key);
    for (final weight in ['Regular', 'Bold']) {
      loader.addFont(
        rootBundle.load('assets/fonts/${entry.value}-$weight.ttf'),
      );
    }
    await loader.load();
  }
}

/// Every Arabic family the manager offers, drawn at ticker size in its regular
/// and its bold weight, so a missing file or a weight that does not switch is
/// visible as a change in this picture.
void main() {
  testWidgets('كل خطوط المدير بترسم عادي وبولد', (tester) async {
    await _loadFonts();
    tester.view.physicalSize = const Size(1349, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: ColoredBox(
            color: const Color(0xFFFFFFFF),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final family in KayanFonts.families)
                    Expanded(
                      child: Row(
                        children: [
                          SizedBox(
                            width: 150,
                            child: Text(
                              family,
                              style: const TextStyle(
                                fontFamily: 'Tajawal',
                                fontSize: 18,
                                color: Color(0xFF555555),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              'عروض الأسبوع على زيت دوار الشمس ٤٨',
                              maxLines: 1,
                              style: TextStyle(
                                fontFamily: family,
                                fontSize: 34,
                                color: const Color(0xFF111111),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              'عروض الأسبوع على زيت دوار الشمس ٤٨',
                              maxLines: 1,
                              style: TextStyle(
                                fontFamily: family,
                                fontSize: 34,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF111111),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 150,
                          child: Text(
                            'خط الجهاز',
                            style: TextStyle(
                              fontFamily: 'Tajawal',
                              fontSize: 18,
                              color: Color(0xFF555555),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            'عروض الأسبوع على زيت دوار الشمس ٤٨',
                            maxLines: 1,
                            style: TextStyle(
                              fontFamily: KayanFonts.textFamily('خط الجهاز'),
                              fontSize: 34,
                              color: const Color(0xFF111111),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            'عروض الأسبوع على زيت دوار الشمس ٤٨',
                            maxLines: 1,
                            style: TextStyle(
                              fontFamily: KayanFonts.textFamily('system'),
                              fontSize: 34,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF111111),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/40-fonts.png'),
    );
  });
}
