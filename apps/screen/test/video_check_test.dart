import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_screen/src/services/video_check.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

List<int> box(String type, List<int> body) {
  final out = BytesBuilder();
  final size = ByteData(4)..setUint32(0, body.length + 8);
  out.add(size.buffer.asUint8List());
  out.add(type.codeUnits);
  out.add(body);
  return out.toBytes();
}

List<int> mp4(String codec, int w, int h, {int profile = 100}) {
  final entry = BytesBuilder();
  entry.add(List.filled(6, 0));
  entry.add([0, 1]);
  entry.add(List.filled(16, 0));
  entry.add([w >> 8, w & 255, h >> 8, h & 255]);
  entry.add(List.filled(50, 0));
  entry.add(box('avcC', [1, profile, 0, 40]));
  final sample = box(codec, entry.toBytes());
  final stsd = box('stsd', [0, 0, 0, 0, 0, 0, 0, 1, ...sample]);
  final tree = box('moov', box('trak', box('mdia', box('minf', box('stbl', stsd)))));
  return [...box('ftyp', 'isom0000'.codeUnits), ...box('mdat', List.filled(40, 7)), ...tree];
}

Future<MediaRejected?> run(List<int> bytes, [String name = 'a.mp4']) async {
  final dir = await Directory.systemTemp.createTemp('vc');
  final f = File('${dir.path}/$name')..writeAsBytesSync(bytes);
  try {
    await VideoCheck.check(f, name);
    return null;
  } on MediaRejected catch (e) {
    return e;
  } finally {
    await dir.delete(recursive: true);
  }
}

void main() {
  test('H.264 High 1080p passes', () async {
    expect(await run(mp4('avc1', 1920, 1080)), isNull);
  });
  test('HEVC is named', () async {
    final r = await run(mp4('hvc1', 1080, 2400));
    expect(r!.code, 'codec');
    expect(r.reason, contains('HEVC'));
  });
  test('10-bit H.264 is named', () async {
    final r = await run(mp4('avc1', 1280, 720, profile: 110));
    expect(r!.code, 'tenBit');
  });
  test('4K is named', () async {
    final r = await run(mp4('avc1', 3840, 2160));
    expect(r!.code, 'size');
  });
  test('mkv and broken files are named', () async {
    expect((await run([1, 2, 3], 'a.mkv'))!.code, 'container');
    expect((await run(List.filled(100, 0)))!.code, 'unreadable');
  });
  test('pictures pass', () async {
    expect(await run([1, 2, 3], 'a.jpg'), isNull);
  });
}
