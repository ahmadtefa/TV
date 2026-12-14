import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_screen/src/services/media_store.dart';
import 'package:kayan_screen/src/services/playback.dart';
import 'package:kayan_screen/src/services/video_engine.dart';
import 'package:kayan_screen/src/ui/v2/reception_screen.dart';
import 'package:kayan_screen/src/ui/v2/screen_state.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

/// What keeps the picture moving on a weak box: mpv is told to drop frames
/// rather than fall behind, and the four ticks a second that move the thin
/// progress line no longer rebuild the whole screen.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('إعدادات mpv للجهاز الضعيف بتتطبق كلها', () {
    expect(EngineVideo.lowPowerTuning['hwdec'], 'no');
    expect(EngineVideo.lowPowerTuning['framedrop'], 'decoder');
    expect(EngineVideo.lowPowerTuning['vd-lavc-threads'], '2');
    expect(EngineVideo.lowPowerTuning['vd-lavc-fast'], 'yes');
    expect(EngineVideo.lowPowerTuning['vd-lavc-skiploopfilter'], 'all');
    expect(EngineVideo.lowPowerTuning['cache'], 'no');
    expect(EngineVideo.lowPowerTuning['scale'], 'bilinear');
    expect(EngineVideo.lowPowerTuning['interpolation'], 'no');
  });

  test('تكة التقدم مابتبعتش إشعار للشاشة كلها', () async {
    final dir = Directory.systemTemp.createTempSync('kayan-tick');
    final playback =
        PlaybackController(fileFor: (name) => File('${dir.path}/$name'));
    var notifications = 0;
    playback.addListener(() => notifications++);
    await playback.applyManifest(PlaylistManifest.empty);
    final settled = notifications;

    await Future<void>.delayed(const Duration(milliseconds: 800));

    expect(notifications - settled, 0,
        reason: 'الشاشة كانت بتتبني ٤ مرات في الثانية بسبب التكة دي');
    playback.dispose();
    dir.deleteSync(recursive: true);
  });

  testWidgets('الشريط بيتحرك لما الساعة تتك من غير إعادة بناء', (tester) async {
    final tick = ValueNotifier<double>(0.2);
    addTearDown(tick.dispose);
    tester.view.physicalSize = const Size(3420, 2160);
    tester.view.devicePixelRatio = 2;

    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.rtl,
      child: ReceptionScreen(view: ScreenView(videoProgressTick: tick)),
    ));

    Finder bar() => find.byWidgetPredicate((widget) =>
        widget is FractionallySizedBox &&
        widget.alignment == Alignment.centerRight);

    expect(tester.widget<FractionallySizedBox>(bar()).widthFactor,
        closeTo(0.2, 0.001));
    tick.value = 0.8;
    await tester.pump();
    expect(tester.widget<FractionallySizedBox>(bar()).widthFactor,
        closeTo(0.8, 0.001));
  });

  test('تحذير المقاس الكبير: بيتقال ومابيرفضش', () {
    expect(MediaStore.oversizeWarning('a.mp4', 1920, 1080),
        contains('1920×1080'));
    expect(MediaStore.oversizeWarning('a.mp4', 1920, 1080), contains('يتقطع'));
    expect(MediaStore.oversizeWarning('a.mp4', 1280, 720), isNull);
    expect(MediaStore.oversizeWarning('a.mp4', 960, 540), isNull);
    expect(MediaStore.oversizeWarning('a.mp4', null, null), isNull);
  });
}
