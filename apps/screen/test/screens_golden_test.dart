import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_screen/src/ui/v2/reception_screen.dart';
import 'package:kayan_screen/src/ui/v2/screen_state.dart';

/// Renders the twelve reception-screen states from spec 709 v2.3 (section 9)
/// at the exported size, 3420 × 2160 (1710 × 1080 logical at 2×), so each one
/// can be looked at as an image.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // The app's own face, so the goldens show the same letterforms the panel
    // shows. Without this the test falls back to a font with no Arabic glyphs.
    final loader = FontLoader('Tajawal')
      ..addFont(rootBundle.load('assets/fonts/Tajawal-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Tajawal-Bold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Tajawal-Medium.ttf'));
    await loader.load();
  });

  const both = ScreenView();
  const imagesOnly = ScreenView(mode: ScreenMode.images);
  const videosOnly = ScreenView(mode: ScreenMode.videos);

  final states = <String, ScreenView>{
    '01-both': both,
    '02-images-only': imagesOnly,
    '03-videos-only': videosOnly,
    '04-call': both.copyWith(callActive: true),
    '05-offline': both.copyWith(online: false),
    '06-first-run-empty': both.copyWith(empty: true, products: [], videos: []),
    '07-receiving': both.copyWith(receiving: true),
    '08-receive-failed': both.copyWith(
      problemTitle: ScreenView.failedTitle,
      problemFix: ScreenView.failedFix,
    ),
    '09-usb-missing': both.copyWith(
      empty: true,
      products: const [],
      videos: const [],
      problemTitle: ScreenView.usbMissingTitle,
      problemFix: ScreenView.usbMissingFix,
    ),
    '09b-internal-storage': both.copyWith(
      empty: true,
      products: const [],
      videos: const [],
      storageNote: ScreenView.internalStorageNote,
    ),
    '10-usb-full': both.copyWith(
      problemTitle: ScreenView.usbFullTitle,
      problemFix: ScreenView.usbFullFix,
    ),
    '11-startup': both.copyWith(startup: true),
    '12-kiosk-exit': both.copyWith(kioskExit: true),
    '12b-kiosk-exit-wrong-password':
        both.copyWith(kioskExit: true, kioskError: true),
    // Long names: nothing is cut and nothing turns into «...».
    '13-long-names': both.copyWith(
      products: const [
        ProductCard('زيت دوار الشمس عافية عبوة عائلية كبيرة',
            Color(0xFFF3E2B8), IconData(0, fontFamily: 'MaterialIcons')),
        ProductCard('صابون غسيل سائل برائحة الليمون للغسالات الأوتوماتيك',
            Color(0xFFD8E4EC), IconData(0, fontFamily: 'MaterialIcons')),
        ProductCard('أرز بسمتي هندي فاخر معبأ',
            Color(0xFFEFE7D0), IconData(0, fontFamily: 'MaterialIcons')),
        ProductCard('دقيق', Color(0xFFEDE6DC), IconData(0, fontFamily: 'MaterialIcons')),
        ProductCard('شاي', Color(0xFFDDE7D6), IconData(0, fontFamily: 'MaterialIcons')),
        ProductCard('سكر', Color(0xFFE8E0D2), IconData(0, fontFamily: 'MaterialIcons')),
      ],
      videos: const [
        VideoCard('جولة في مخزن الأصناف الرئيسي بالدور الأرضي'),
        VideoCard('تجهيز طلب عميل من فرع مدينة نصر الكبير'),
        VideoCard('تحميل الشحنة'),
      ],
    ),
  };

  for (final entry in states.entries) {
    testWidgets('حالة ${entry.key}', (tester) async {
      tester.view.physicalSize = const Size(3420, 2160);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(1710, 1080),
            devicePixelRatio: 2,
          ),
          child: RepaintBoundary(
            child: ReceptionScreen(view: entry.value),
          ),
        ),
      );
      // The logo is decoded off the fake clock, so give the real event loop a
      // moment to finish the codecs before the frame is captured.
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      });
      // The ticker runs for ever, so the screen never settles; pump a fixed
      // slice instead and every run lands on the same frame.
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));

      await expectLater(
        find.byType(ReceptionScreen),
        matchesGoldenFile('goldens/${entry.key}.png'),
      );
    });
  }
}
