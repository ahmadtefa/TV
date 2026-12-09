import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_screen/src/services/slot_player.dart';

void main() {
  test('a platform error keeps its code, message and details whole', () {
    final text = describePlayerError(
      PlatformException(code: 'VideoError', message: 'decoder failed', details: 'hevc'),
    );
    expect(text, 'VideoError: decoder failed\nhevc');
  });

  test('any other error keeps its own text', () {
    expect(describePlayerError(StateError('boom')), contains('boom'));
  });

  test('the red bar gets a named reason or a short line', () {
    expect(shortPlayerError('\n  first line here  \nsecond'), 'first line here');
    expect(shortPlayerError(''), '');
    expect(shortPlayerError('x format=video/hevc y'), 'HEVC مش مدعوم');
    expect(shortPlayerError('MediaCodecVideoRenderer error NO_EXCEEDS_CAPABILITIES'),
        'أكبر من قدرة الشاشة');
    expect(shortPlayerError('VideoError: ${'x' * 120}'), 'VideoError');
  });
}
