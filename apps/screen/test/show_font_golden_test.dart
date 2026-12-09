import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

import 'package:kayan_screen/src/ui/v2/design.dart';
import 'package:kayan_screen/src/ui/v2/reception_screen.dart';
import 'package:kayan_screen/src/ui/v2/screen_state.dart';

/// The font the show asks for covers every piece of text on the screen, not
/// only the ticker: the store name, the status bar, the part titles, the error
/// box and the ticker line.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final entry in const {
      'Tajawal': ['Regular', 'Bold', 'Medium'],
      'Cairo': ['Regular', 'Bold'],
    }.entries) {
      final loader = FontLoader(entry.key);
      for (final weight in entry.value) {
        loader.addFont(
          rootBundle.load('assets/fonts/${entry.key}-$weight.ttf'),
        );
      }
      await loader.load();
    }
  });

  tearDown(() => KayanDesign.useFamily(KayanDesign.font));

  testWidgets('حالة 44-show-font-cairo', (tester) async {
    KayanDesign.useFamily('Cairo');
    tester.view.physicalSize = const Size(3420, 2160);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    const view = ScreenView(
      storeName: 'كيان',
      beaconLine: 'ببعت إشارة على 47801 · 192.168.1.24 · 148 إشارة · آخر واحدة 17:34:52',
      volumeSummary: 'شايفة 2 مكان تخزين',
      tickerEnabled: true,
      tickerText: 'عروض الأسبوع على زيت دوار الشمس والأرز البسمتي — اسأل الريسبشن',
      tickerFontFamily: 'Cairo',
      slots: [
        SlotView(id: 'slot-1', title: 'صورة واحدة', count: 1),
        SlotView(id: 'slot-2', title: 'صورة تانية', count: 1),
      ],
      arrangement: Arrangement.columns,
    );

    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(size: Size(1710, 1080), devicePixelRatio: 2),
        child: RepaintBoundary(child: ReceptionScreen(view: view)),
      ),
    );
    await tester.pump();
    for (var round = 0; round < 4; round++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      });
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    await expectLater(
      find.byType(ReceptionScreen),
      matchesGoldenFile('goldens/44-show-font-cairo.png'),
    );
  });
}
