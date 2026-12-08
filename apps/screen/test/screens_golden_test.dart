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

  const both = ScreenView(
    beaconLine: 'ببعت إشارة على 47801 · 192.168.1.24 · 148 إشارة · آخر واحدة 17:34:52',
    volumeSummary: 'شايفة 2 مكان تخزين',
  );
  final imagesOnly = both.copyWith(mode: ScreenMode.images);
  final videosOnly = both.copyWith(mode: ScreenMode.videos);

  final states = <String, ScreenView>{
    '01-both': both,
    '02-images-only': imagesOnly,
    '03-videos-only': videosOnly,
    // The manager's name, from the call's `from` field, in the red circle.
    '04-call': both.copyWith(callActive: true, callFrom: 'أحمد'),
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
    // The kiosk window doubles as the diagnostics screen: address, pairing
    // code and every storage volume the app can see, with its path.
    '12c-kiosk-diagnostics': both.copyWith(
      kioskExit: true,
      pin: '482913',
      ipLine: '192.168.1.24:47800',
      diagnostics: const [
        'مكان المحتوى الحالي: /storage/1A2B-3C4D/KayanTV',
        'ذاكرة الجهاز emulated — /storage/emulated/0 — قابلة للكتابة',
        'فلاشة 1A2B-3C4D — /storage/1A2B-3C4D — قابلة للكتابة',
      ],
      beaconLog: const [
        'ببعت إشارة على 47801 إلى: 255.255.255.255 , 192.168.1.255',
        'عدد الإشارات: 148 — آخر واحدة 17:34:52',
        'عنوان الشاشة: 192.168.1.24:47800',
        'وصل طلبات بحث: 3 — آخر واحد من 192.168.1.10 في 17:34:50',
      ],
    ),
    // First run, nothing paired yet: the code and the address are on screen so
    // the manager can be pointed at this screen by hand.
    '14-pairing': both.copyWith(
      empty: true,
      products: const [],
      videos: const [],
      showPairing: true,
      pin: '482913',
      ipLine: '192.168.1.24:47800',
      beaconLine: 'ببعت إشارة على 47801 · 192.168.1.24 · 148 إشارة · آخر واحدة 17:34:52',
      volumeSummary: 'شايفة 2 مكان تخزين',
    ),
    // التيكر كما يظبطه المدير: اتجاه، ألوان، خط، حجم، سرعة، ومكان.
    '15-ticker-ltr-light': both.copyWith(
      tickerLeftToRight: true,
      tickerBackground: '#FFFFFF',
      tickerColor: '#111111',
    ),
    '16-ticker-colors': both.copyWith(
      tickerBackground: '#2755F3',
      tickerColor: '#FFD400',
      tickerFontFamily: 'Almarai',
      tickerFontSize: 40,
      tickerSpeed: 120,
    ),
    // بدون خلفية: الكلام بيتحرك فوق المحتوى نفسه وبيكون له ظل.
    '17-ticker-transparent': both.copyWith(
      tickerBackground: 'transparent',
      tickerColor: '#FFFFFF',
      tickerFontSize: 36,
    ),
    // مكان مخصص: مش شريط سفلي.
    '18-ticker-floating': both.copyWith(
      tickerX: 0.52,
      tickerY: 0.08,
      tickerWidth: 0.44,
      tickerBackground: '#111111',
      tickerColor: '#FFFFFF',
      tickerFontSize: 32,
    ),
    '19-brand-name': both.copyWith(storeName: 'شركة النور للتجارة'),
    // ملء الشاشة: الشريط العلوي وشريط الحالة مخفيين، والمحتوى واخد المكان كله.
    '20-header-hidden': both.copyWith(headerVisible: false),
    // وضغطة على الشاشة بترجّع سطر التشخيص والكود 10 ثواني.
    '21-header-hidden-peek': both.copyWith(
      headerVisible: false,
      showDiagnosticsPeek: true,
      pin: '482913',
      ipLine: '192.168.1.24:47800',
    ),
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
