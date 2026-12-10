import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_screen/src/ui/v2/kiosk_keypad.dart';
import 'package:kayan_screen/src/ui/v2/reception_screen.dart';
import 'package:kayan_screen/src/ui/v2/screen_state.dart';

/// The exit window on a television: the remote's arrows move the highlight,
/// OK presses the key, and nothing on the way out needs a touch screen.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final loader = FontLoader('Tajawal')
      ..addFont(rootBundle.load('assets/fonts/Tajawal-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Tajawal-Bold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Tajawal-Medium.ttf'));
    await loader.load();
  });

  testWidgets('الريموت بيكتب كلمة السر ويبعت من غير لمس', (tester) async {
    final typed = <String>[];
    var backspaces = 0;
    var submits = 0;
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.rtl,
      child: KioskKeypad(
        length: 0,
        onDigit: typed.add,
        onBackspace: () => backspaces++,
        onSubmit: () => submits++,
      ),
    ));
    await tester.pump();

    // The highlight starts on 1: OK types it.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(typed, ['1']);
    // Right to 2, OK; right to 3, OK.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(typed, ['1', '2', '3']);
    // Down three times to the last row, left to مسح.
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(backspaces, 1);
    // Right to 0, right to دخول, OK submits.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(typed, ['1', '2', '3', '0']);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(submits, 1);
  });

  testWidgets('نافذة الخروج على التليفزيون فيها الباد', (tester) async {
    tester.view.physicalSize = const Size(3420, 2160);
    tester.view.devicePixelRatio = 2;
    const view = ScreenView(
      kioskExit: true,
      pin: '482913',
      ipLine: '192.168.1.24:47800',
    );
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.rtl,
      child: ReceptionScreen(
        view: view,
        kioskKeypad: KioskKeypad(
          length: 2,
          onDigit: (_) {},
          onBackspace: () {},
          onSubmit: () {},
        ),
        onKioskEnter: () {},
        onKioskCancel: () {},
      ),
    ));
    await tester.pump();
    await expectLater(
      find.byType(ReceptionScreen),
      matchesGoldenFile('goldens/94-kiosk-keypad.png'),
    );
  });
}
