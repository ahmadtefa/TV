import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_screen/src/health_line.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

RequestNote note(
  String path,
  int status, {
  String error = '',
  String method = 'POST',
  int hour = 12,
  int minute = 9,
  int second = 40,
}) =>
    RequestNote(
      at: DateTime(2026, 12, 9, hour, minute, second),
      method: method,
      path: path,
      status: status,
      error: error,
    );

void main() {
  test('a screen that got nothing says so', () {
    final line = buildHealthLine(versionCode: 8300, managerConnected: false);
    expect(line, 'نسخة 8300 • المدير: غير متصل • آخر أمر: مفيش أوامر لسه');
  });

  test('a call that arrived shows as its name, time and answer', () {
    final line = buildHealthLine(
      versionCode: 8300,
      managerConnected: true,
      lastCommand: note('/api/v1/call', 200),
    );
    expect(line, 'نسخة 8300 • المدير: متصل • آخر أمر: نداء 12:09:40 (200)');
  });

  test('a status poll is not a command', () {
    expect(note('/api/v1/status', 200, method: 'GET').isCommand, isFalse);
    expect(note('/api/v1/call', 200).isCommand, isTrue);
  });

  test('a refused call is a command and gets a red line', () {
    final refused = note(
      '/api/v1/call',
      401,
      error: 'محتاج ربط بالشاشة الأول (PIN)',
    );
    expect(refused.isCommand, isTrue);
    final alarm = buildAlarmLine(lastCommand: refused);
    expect(alarm, 'مرفوض: محتاج ربط بالشاشة الأول (PIN)');
    // The request itself, its time and its answer are on the status line.
    final line = buildHealthLine(
      versionCode: 8300,
      managerConnected: false,
      lastCommand: refused,
    );
    expect(line, contains('آخر أمر: نداء 12:09:40 (401)'));
  });

  test('a video error shows with its own text, whole', () {
    final alarm = buildAlarmLine(
      lastCommand: note('/api/v1/call', 200),
      playerError: (
        file: 'promo-1.mp4',
        reason: 'الفيديو اتفتح بس مفيش عرض بعد 8 ثواني (الصورة واقفة)',
        at: DateTime(2026, 12, 9, 12, 9, 41),
      ),
    );
    expect(alarm, startsWith('خطأ فيديو: promo-1.mp4 — '));
    expect(alarm, contains('(الصورة واقفة)'));
  });

  test('the newest of a refusal and a video error wins', () {
    final refused = note('/api/v1/upload', 422, error: 'صيغة مش مدعومة');
    final older = buildAlarmLine(
      lastCommand: refused,
      playerError: (
        file: 'a.mp4',
        reason: 'خطأ قديم',
        at: DateTime(2026, 12, 9, 12, 0, 0),
      ),
    );
    expect(older, contains('مرفوض: صيغة مش مدعومة'));
    final newer = buildAlarmLine(
      lastCommand: refused,
      playerError: (
        file: 'a.mp4',
        reason: 'خطأ جديد',
        at: DateTime(2026, 12, 9, 13, 0, 0),
      ),
    );
    expect(newer, contains('خطأ فيديو: a.mp4'));
  });

  test('nothing wrong means no red line at all', () {
    expect(buildAlarmLine(lastCommand: note('/api/v1/call', 200)), '');
    expect(buildAlarmLine(), '');
  });

  test('a file that is not on the flash drive is named, not left black', () {
    final alarm = buildAlarmLine(missingFile: 'clip-3.mp4');
    expect(alarm, 'ملف مش موجود على الفلاشة: clip-3.mp4');
  });

  test('a real failure outranks a missing file', () {
    final alarm = buildAlarmLine(
      lastCommand: note('/api/v1/upload', 422, error: 'صيغة مش مدعومة'),
      missingFile: 'clip-3.mp4',
    );
    expect(alarm, 'مرفوض: صيغة مش مدعومة');
  });

  test('an unknown path is shown as it came', () {
    expect(commandName('/api/v1/something-new'), '/api/v1/something-new');
  });
}
