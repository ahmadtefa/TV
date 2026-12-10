import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_screen/src/ui/v2/reception_screen.dart';
import 'package:kayan_screen/src/ui/v2/screen_state.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

/// Two parts of the screen, both video, playing at the same time: the screen
/// takes one player per video part, so a layout like this is not refused.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final loader = FontLoader('Tajawal')
      ..addFont(rootBundle.load('assets/fonts/Tajawal-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Tajawal-Bold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Tajawal-Medium.ttf'));
    await loader.load();
  });

  const twoVideos = PlaylistManifest(
    playlistId: 'pl-two-videos',
    layout: LayoutSpec(
      id: 'lay-2',
      arrangement: Arrangement.columns,
      explicitSlots: true,
      slots: [
        SlotSpec(
          id: 'slot-1',
          kind: SlotKind.video,
          files: ['a.mp4', 'b.mp4'],
          play: SlotMode.repeat,
        ),
        SlotSpec(
          id: 'slot-2',
          kind: SlotKind.video,
          files: ['c.mp4'],
          play: SlotMode.repeat,
        ),
      ],
    ),
  );

  test('مانيفست بجزئين فيديو مقبول، وكل جزء ليه مشغله', () {
    expect(twoVideos.slotProblems, isEmpty);
    final slots = twoVideos.effectiveSlots;
    expect(slots.length, 2);
    expect(slots.every((slot) => slot.kind == SlotKind.video), isTrue);
    expect(slots[0].files, ['a.mp4', 'b.mp4']);
    expect(slots[1].files, ['c.mp4']);
  });

  testWidgets('الجزئين بيتعرضوا مع بعض، كل واحد بسطحه', (tester) async {
    tester.view.physicalSize = const Size(2560, 1440);
    tester.view.devicePixelRatio = 2;
    const view = ScreenView(
      beaconLine: 'ببعت إشارة على 47801 · 192.168.1.24 · 148 إشارة',
      volumeSummary: 'شايفة 2 مكان تخزين',
      slots: [
        SlotView(id: 'slot-1', title: 'فيديو 1', hasVideo: true, index: 0, count: 2),
        SlotView(id: 'slot-2', title: 'فيديو 2', hasVideo: true, index: 0, count: 1),
      ],
      arrangement: Arrangement.columns,
    );
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.rtl,
      child: ReceptionScreen(
        view: view,
        slotSurfaces: const {
          'slot-1': ColoredBox(color: Color(0xFF2E5E8C)),
          'slot-2': ColoredBox(color: Color(0xFF8C4A2E)),
        },
      ),
    ));
    await tester.pump();
    await expectLater(
      find.byType(ReceptionScreen),
      matchesGoldenFile('goldens/92-two-video-parts.png'),
    );
  });
}
