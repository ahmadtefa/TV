import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_screen/src/services/slot_player.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

/// The rules a single part follows on its own, without a screen around it.
void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('kayan-slot');
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  SlotPlayer player(List<String> files) => SlotPlayer(
        spec: SlotSpec(id: 'slot-1', files: files, intervalMs: 5000),
        fileFor: (name) => File('${dir.path}/$name'),
      );

  test('ملف ناقص: الجزء يفضل أسود والحالة تقول إن الملف ناقص', () async {
    final slot = player(['gone.jpg', 'also-gone.jpg']);
    await slot.start();
    expect(slot.missing, isTrue);
    expect(slot.index, 0, reason: 'الجزء مابيعديش لملف تاني لوحده');
    final now = slot.nowPlaying();
    expect(now.file, 'gone.jpg');
    expect(now.missing, isTrue);
    expect(now.slotId, 'slot-1');
    expect(now.count, 2);
    slot.dispose();
  });

  test('ملف موجود: الجزء عادي ومش بيقول ناقص', () async {
    File('${dir.path}/there.jpg').writeAsBytesSync(const [1, 2, 3]);
    final slot = player(['there.jpg']);
    await slot.start();
    expect(slot.missing, isFalse);
    expect(slot.nowPlaying().missing, isFalse);
    expect(slot.nowPlaying().file, 'there.jpg');
    slot.dispose();
  });

  test('نفس الملف في جزئين مسموح', () async {
    File('${dir.path}/shared.jpg').writeAsBytesSync(const [1, 2, 3]);
    final first = player(['shared.jpg']);
    final second = player(['shared.jpg']);
    await first.start();
    await second.start();
    expect(first.missing, isFalse);
    expect(second.missing, isFalse);
    first.dispose();
    second.dispose();
  });
}
