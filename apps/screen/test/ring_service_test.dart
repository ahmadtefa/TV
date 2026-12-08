import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_screen/src/services/ring_service.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

void main() {
  late List<(String, Map<String, Object?>)> calls;

  RingService service() {
    calls = [];
    return RingService((method, args) async => calls.add((method, args)));
  }

  test('الاستدعاء بيرن مرة واحدة بالمستوى والمدة', () async {
    final ring = service();
    await ring.start(const RingConfig(volume: 80, seconds: 45),
        callTimeoutSec: 45);
    expect(calls, hasLength(1));
    expect(calls.first.$1, 'ringStart');
    expect(calls.first.$2['volume'], 80);
    expect(calls.first.$2['seconds'], 45);
    expect(ring.ringing, isTrue);
  });

  test('الرد بيوقف الرن', () async {
    final ring = service();
    await ring.start(const RingConfig());
    await ring.stop();
    expect(calls.map((c) => c.$1), ['ringStart', 'ringStop']);
    expect(ring.ringing, isFalse);
  });

  test('المفتاح مقفول: مفيش صوت خالص', () async {
    final ring = service();
    await ring.start(const RingConfig(enabled: false));
    expect(calls, isEmpty);
    expect(ring.ringing, isFalse);
  });

  test('المستوى صفر: مفيش صوت', () async {
    final ring = service();
    await ring.start(const RingConfig(volume: 0));
    expect(calls, isEmpty);
  });

  test('استدعاء تاني أثناء الرن مابيرنش تاني', () async {
    final ring = service();
    await ring.start(const RingConfig());
    await ring.start(const RingConfig(volume: 40));
    expect(calls.where((c) => c.$1 == 'ringStart'), hasLength(1));
  });

  test('مدة الاستدعاء الأقصر بتحكم الرن', () async {
    final ring = service();
    await ring.start(const RingConfig(seconds: 120), callTimeoutSec: 45);
    expect(calls.first.$2['seconds'], 45);
  });

  test('القيم الغلط بتتقص', () async {
    final ring = service();
    await ring.start(const RingConfig(volume: 500, seconds: 900));
    expect(calls.first.$2['volume'], 100);
    expect(calls.first.$2['seconds'], 120);
  });

  test('الوقوف مرتين مالوش أثر', () async {
    final ring = service();
    await ring.start(const RingConfig());
    await ring.stop();
    await ring.stop();
    expect(calls.where((c) => c.$1 == 'ringStop'), hasLength(1));
  });
}
