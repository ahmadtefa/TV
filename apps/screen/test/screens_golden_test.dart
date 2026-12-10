import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_screen/src/ui/v2/reception_screen.dart';
import 'package:kayan_screen/src/ui/v2/screen_state.dart';
import 'package:kayan_screen/src/ui/v2/video_diagnostic.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

/// Renders the twelve reception-screen states from spec 709 v2.3 (section 9)
/// at the exported size, 3420 × 2160 (1710 × 1080 logical at 2×), so each one
/// can be looked at as an image.
/// A solid-colour picture on disk, so the parts layout can be looked at with
/// something in it instead of black rectangles.
String _solidPng(
  Directory dir,
  String name,
  int red,
  int green,
  int blue, {
  int width = 32,
  int height = 18,
}) {
  final raw = BytesBuilder();
  for (var y = 0; y < height; y++) {
    raw.addByte(0);
    for (var x = 0; x < width; x++) {
      // A light band across the top, so a rotated picture looks rotated in the
      // golden instead of being a flat block of colour.
      final band = y < height ~/ 3;
      raw.add(band
          ? [(red + 255) ~/ 2, (green + 255) ~/ 2, (blue + 255) ~/ 2]
          : [red, green, blue]);
    }
  }
  final compressed = ZLibEncoder().convert(raw.toBytes());
  int crc(List<int> bytes) {
    var value = 0xFFFFFFFF;
    for (final byte in bytes) {
      value ^= byte;
      for (var bit = 0; bit < 8; bit++) {
        value = (value & 1) == 1
            ? (value >> 1) ^ 0xEDB88320
            : value >> 1;
      }
    }
    return value ^ 0xFFFFFFFF;
  }

  Uint8List chunk(String type, List<int> body) {
    final out = BytesBuilder()
      ..add(_be32(body.length))
      ..add(type.codeUnits)
      ..add(body);
    final typeAndBody = [...type.codeUnits, ...body];
    return (out..add(_be32(crc(typeAndBody)))).toBytes();
  }

  final png = BytesBuilder()
    ..add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    ..add(chunk('IHDR', [
      ..._be32(width),
      ..._be32(height),
      8,
      2,
      0,
      0,
      0,
    ]))
    ..add(chunk('IDAT', compressed))
    ..add(chunk('IEND', const []));
  final file = File('${dir.path}/$name')..writeAsBytesSync(png.toBytes());
  return file.path;
}

List<int> _be32(int value) => [
      (value >> 24) & 0xFF,
      (value >> 16) & 0xFF,
      (value >> 8) & 0xFF,
      value & 0xFF,
    ];

/// A tall picture, the shape a phone takes: it is what shows the difference
/// between a part that keeps the whole picture and one that fills and crops.
final String portraitPicture = _solidPng(
  Directory.systemTemp.createTempSync('kayan-portrait'),
  'tall.png',
  0xC9,
  0x6B,
  0x8F,
  width: 30,
  height: 60,
);

final List<String> slotPictures = () {
  final dir = Directory.systemTemp.createTempSync('kayan-goldens');
  return [
    _solidPng(dir, 'one.png', 0xC9, 0xA2, 0x6B),
    _solidPng(dir, 'two.png', 0x8F, 0xB3, 0x9A),
    _solidPng(dir, 'three.png', 0x6B, 0x8F, 0xC9),
    _solidPng(dir, 'four.png', 0xC9, 0x6B, 0x8F),
  ];
}();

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

  /// Four parts with a picture each, for the arrangement goldens.
  List<SlotView> parts({int count = 4, SlotFit fit = SlotFit.cover}) => [
        for (var index = 0; index < count; index++)
          SlotView(
            id: 'slot-${index + 1}',
            title: 'جزء ${index + 1}',
            imagePath: slotPictures[index % slotPictures.length],
            fit: fit,
            index: index,
            count: 3,
          ),
      ];

  const both = ScreenView(
    beaconLine: 'ببعت إشارة على 47801 · 192.168.1.24 · 148 إشارة · آخر واحدة 17:34:52',
    volumeSummary: 'شايفة 2 مكان تخزين',
  );
  final imagesOnly = both.copyWith(mode: ScreenMode.images);
  final videosOnly = both.copyWith(mode: ScreenMode.videos);

  final states = <String, ScreenView>{
    // The parts layout, one golden per arrangement.
    '30-slots-single': both.copyWith(slots: parts(count: 1)),
    '31-slots-columns': both.copyWith(
      slots: parts(count: 4),
      arrangement: Arrangement.columns,
    ),
    '32-slots-rows': both.copyWith(
      slots: parts(count: 3),
      arrangement: Arrangement.rows,
    ),
    '33-slots-grid': both.copyWith(
      slots: parts(count: 4),
      arrangement: Arrangement.grid,
    ),
    '34-slots-grid-odd': both.copyWith(
      slots: parts(count: 3),
      arrangement: Arrangement.grid,
    ),
    '35-slots-main-side': both.copyWith(
      slots: parts(count: 4),
      arrangement: Arrangement.mainSide,
    ),
    '37-slots-waiting': both.copyWith(
      waiting: true,
      slots: const [],
    ),
    '38-slots-rotated': both.copyWith(
      slots: [
        for (var index = 0; index < 4; index++)
          SlotView(
            id: 'slot-${index + 1}',
            title: 'جزء ${index + 1}',
            imagePath: slotPictures[index],
            rotation: const [0, 90, 180, 270][index],
            index: index,
            count: 1,
          ),
      ],
      arrangement: Arrangement.grid,
    ),
    '36-slots-contain': both.copyWith(
      slots: parts(count: 2, fit: SlotFit.contain),
      arrangement: Arrangement.columns,
    ),
    // The same tall picture in a 16:9 part: `cover` fills the part and crops
    // its top and bottom, `contain` keeps it whole on black. Cover is captured
    // first so the file is decoded before the second state is drawn.
    '41-fit-cover-portrait': both.copyWith(
      slots: [
        SlotView(
          id: 'slot-1',
          title: 'صورة طولية',
          imagePath: portraitPicture,
          fit: SlotFit.cover,
          count: 1,
        ),
      ],
      arrangement: Arrangement.single,
    ),
    '42-fit-contain-portrait': both.copyWith(
      slots: [
        SlotView(
          id: 'slot-1',
          title: 'صورة طولية',
          imagePath: portraitPicture,
          fit: SlotFit.contain,
          count: 1,
        ),
      ],
      arrangement: Arrangement.single,
    ),
    // A part the device could not decode names its file on the screen instead
    // of staying black with no explanation.
    '39-slots-broken': both.copyWith(
      slots: parts(count: 2, fit: SlotFit.contain),
      arrangement: Arrangement.columns,
      brokenFiles: const ['حفل-الافتتاح.mp4', 'عرض-قديم.avi'],
      brokenReasons: const {
        'حفل-الافتتاح.mp4':
            'MediaCodecVideoRenderer error, format_supported=NO_EXCEEDS_CAPABILITIES',
        'عرض-قديم.avi': '',
      },
    ),
    // The same failure in the diagnostics panel, with the player's whole text.
    '47-diagnostics-broken': both.copyWith(
      slots: parts(count: 2, fit: SlotFit.contain),
      arrangement: Arrangement.columns,
      showDiagnostics: true,
      frameLine: 'إطارات: 58/ث — 3 ساقطة آخر دقيقة — أسوأ فريم 41 مللي — ذاكرة: 212 ميجا',
      brokenFiles: const ['BB.mp4'],
      brokenReasons: const {
        'BB.mp4':
            'VideoError: Video player had error androidx.media3.exoplayer.ExoPlaybackException: '
                'MediaCodecVideoRenderer error, index=0, format=Format(1, video/hevc, 3840x2160), '
                'format_supported=NO_EXCEEDS_CAPABILITIES',
      },
    ),
    // A screen that has never been paired: the empty content plus the code and
    // the address at the bottom, which is what the reception sees on day one.
    // The panel the manager opens from the laptop, with the screen's numbers.
    '46-diagnostics-panel': both.copyWith(
      showDiagnostics: true,
      frameLine: 'إطارات: 58/ث — 3 ساقطة آخر دقيقة — أسوأ فريم 41 مللي — ذاكرة: 212 ميجا',
      diagnostics: const [
        'مكان المحتوى الحالي: \u202A/storage/1A2B-3C4D/Android/data/com.kayan.kayan_screen/files/KayanTV\u202C',
        'فلاشة 1A2B-3C4D — \u202A/storage/1A2B-3C4D\u202C — قابلة للكتابة',
        'ذاكرة الجهاز emulated — \u202A/storage/emulated/0\u202C — قابلة للكتابة',
      ],
    ),
    '45-first-run-unpaired': both.copyWith(
      empty: true,
      products: const [],
      videos: const [],
      slots: const [],
      tickerEnabled: false,
      pin: '482913',
      ipLine: '192.168.1.24:47800',
      showPairing: true,
    ),
    // سطر طويل: الشريط بيبدأ من أول الكلام، أول حرف ملزوق في الحرف اللي بيدخل
    // منه، مش من نص السطر.
    '55-ticker-long-start': both.copyWith(
      tickerText: 'عروض الأسبوع على كل المنتجات — خصم ٢٥٪ على الزيوت والسمن — '
          'التوصيل مجاني للطلبات فوق ٥٠٠ جنيه — شكراً لتعاملكم معانا',
    ),
    '01-both': both,
    '02-images-only': imagesOnly,
    '03-videos-only': videosOnly,
    // The manager's name, from the call's `from` field, in the red circle.
    '04-call': both.copyWith(callActive: true, callFrom: 'أحمد'),
    // النداء وصل: الشاشة بتقول كده فوق الصورة، والسطر تحت بيوري وقته ورده.
    '52-call-with-health': both.copyWith(
      callActive: true,
      callFrom: 'أحمد',
      healthLine: 'نسخة 8206 • المدير: متصل • آخر أمر: نداء 12:09:40 (200)',
    ),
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
    // An opaque bar too narrow for the label drops it, so the text still shows.
    '48-ticker-narrow-opaque': both.copyWith(
      tickerX: 0.52,
      tickerY: 0.08,
      tickerWidth: 0.08,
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
    // السطر اللي تحت الصورة: النسخة، وصلة المدير، وآخر أمر وصل امتى وبأي رد.
    '49-health-strip': both.copyWith(
      healthLine: 'نسخة 8206 • المدير: متصل • آخر أمر: نداء 12:09:40 (200)',
    ),
    // نفس السطر لما يكون فيه فشل: الأمر اترفض، والخطأ في الفيديو.
    '50-health-alarm': both.copyWith(
      healthLine: 'نسخة 8206 • المدير: غير متصل • آخر أمر: رفع ملف 12:04:02 (422)',
      healthAlarm: 'مرفوض: الفيديو بصيغة HEVC مش مدعومة على الشاشة دي',
    ),
    // تشخيص الفيديو: كل حاجة الشاشة عارفاها عن الفيديو على وشها.
    '53-video-diagnostic': both.copyWith(
      videoDiagnostic: const VideoDiagnostic(
        lines: [
          'المحرك: libmpv (media_kit 1.2.6) — فك الترميز: سوفتوير (hwdec=no)',
          'النسخة: 8203 — نسخة تشخيصية',
          'الجهاز: Android 9 · armeabi-v7a · 4 أنوية',
          'المعالج: ARMv7 Processor rev 4 (v7l)',
          'الذاكرة: 1024 ميجا',
          'الشاشة: 1920×1080 بكسل · 60 هرتز',
          'مكان المحتوى: /storage/1A2B-3C4D/KayanTV/media — موجودة · 2 ملف',
          'المستلم: /storage/1A2B-3C4D/KayanTV/incoming — موجودة · 0 ملف',
          'الملف: promo-1.mp4 — موجود · 15.7 ميجا',
          'الجزء: slot-video · 1 ملف · الملف رقم 1',
          'المشغل: فتح · h264 · 1920×1080 · 0:12 · الموضع 0:03',
          'فك الترميز: lavc h264 · yuv420p',
        ],
      ),
    ),
    // بعد ما الفيديو يشتغل: البانل بيتطبق لسطر رفيع فوق الصورة.
    '54-video-diagnostic-collapsed': both.copyWith(
      videoDiagnostic: const VideoDiagnostic(
        lines: [
          'المحرك: libmpv (media_kit 1.2.6) — فك الترميز: سوفتوير (hwdec=no)',
        ],
        collapsed: true,
        summary: 'الفيديو شغال: h264 · 1280×720 · الموضع 0:07 · '
            'libmpv (media_kit 1.2.6) سوفتوير',
      ),
    ),
    // مشكلة في الفيديو: الخطأ بياخد سطره الأحمر لوحده.
    '51-health-video-error': both.copyWith(
      healthLine: 'نسخة 8206 • المدير: متصل • آخر أمر: نداء 12:09:40 (200)',
      healthAlarm: 'خطأ فيديو: promo-1.mp4 — '
          'الفيديو اتفتح بس مفيش عرض بعد 8 ثواني (الصورة واقفة)',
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
      // Build once more before capturing: a picture whose first decode is
      // still in flight on the very first frame would leave its part black,
      // and the second build paints it from the cache on every run.
      await tester.pump();

      // The logo and the part pictures are decoded off the fake clock, so give
      // the real event loop a few rounds to finish the codecs before the frame
      // is captured.
      for (var round = 0; round < 4; round++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 120));
        });
        await tester.pump(const Duration(milliseconds: 20));
      }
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
