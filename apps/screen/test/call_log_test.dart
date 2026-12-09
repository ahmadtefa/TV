import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_screen/src/services/call_log.dart';

void main() {
  test('a failing pause and a failing bell never stop the overlay', () async {
    final log = CallLog(id: 'c1', from: 'المدير');
    final steps = <String>[];
    await runCallSteps(
      log: log,
      showOverlay: () => steps.add('overlay'),
      pause: () async {
        steps.add('pause');
        throw StateError('player gone');
      },
      ring: () async {
        steps.add('ring');
        throw StateError('no bell');
      },
    );
    expect(steps, ['overlay', 'pause', 'ring']);
    expect(log.overlayRequested, isTrue);
    expect(log.pauseResult, contains('player gone'));
    expect(log.ringResult, contains('no bell'));
    expect(log.toJson()['id'], 'c1');
    expect(log.line, contains('المدير'));
    expect(log.line, contains('no bell'));
  });

  test('a call with no trouble records ok', () async {
    final log = CallLog(id: 'c2', from: '');
    await runCallSteps(
      log: log,
      showOverlay: () {},
      pause: () async {},
      ring: () async {},
    );
    expect(log.pauseResult, 'ok');
    expect(log.ringResult, 'ok');
  });

  test('an overlay that throws is recorded and the rest still runs', () async {
    final log = CallLog(id: 'c3', from: 'x');
    var rang = false;
    await runCallSteps(
      log: log,
      showOverlay: () => throw StateError('draw'),
      pause: () async {},
      ring: () async => rang = true,
    );
    expect(log.overlayRequested, isFalse);
    expect(rang, isTrue);
  });
}
