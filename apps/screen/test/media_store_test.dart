import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_screen/src/services/device_channel.dart';
import 'package:kayan_screen/src/services/media_store.dart';

void main() {
  group('StorageVolume.fromMap', () {
    test('reads every field the Android side sends', () {
      final volume = StorageVolume.fromMap(const {
        'path': '/storage/1A2B-3C4D',
        'label': '1A2B-3C4D',
        'removable': true,
        'freeBytes': 12,
        'totalBytes': 100,
        'root': '/storage/1A2B-3C4D',
        'uuid': '1A2B-3C4D',
        'state': 'mounted',
        'description': 'USB drive',
        'via': 'root',
        'writable': true,
        'appDir': '/storage/1A2B-3C4D/Android/data/com.kayan.kayan_screen/files',
      });
      expect(volume.path, '/storage/1A2B-3C4D');
      expect(volume.removable, isTrue);
      expect(volume.uuid, '1A2B-3C4D');
      expect(volume.writable, isTrue);
      expect(volume.via, 'root');
      expect(volume.displayPath, '/storage/1A2B-3C4D');
    });

    test('a blocked volume still shows its root', () {
      final volume = StorageVolume.fromMap(const {
        'path': '',
        'root': '/storage/ABCD-1234',
        'writable': false,
        'via': 'blocked',
        'state': 'mounted',
      });
      expect(volume.writable, isFalse);
      expect(volume.displayPath, '/storage/ABCD-1234');
    });
  });

  group('MediaStore.pickBest', () {
    test('prefers the flash drive over the device storage', () {
      const volumes = [
        StorageVolume(
          path: '/storage/emulated/0',
          totalBytes: 64000,
          freeBytes: 63000,
        ),
        StorageVolume(
          path: '/storage/1A2B-3C4D',
          removable: true,
          totalBytes: 16000,
          freeBytes: 15000,
        ),
      ];
      expect(MediaStore.pickBest(volumes)?.path, '/storage/1A2B-3C4D');
    });

    test('skips a mounted drive that cannot be written to', () {
      const volumes = [
        StorageVolume(
          path: '/storage/emulated/0',
          totalBytes: 64000,
          freeBytes: 63000,
        ),
        StorageVolume(
          path: '',
          root: '/storage/1A2B-3C4D',
          removable: true,
          writable: false,
          totalBytes: 16000,
          freeBytes: 15000,
        ),
      ];
      // The device's own memory is never used for the manager's files, so a
      // read-only flash drive means no storage at all.
      expect(MediaStore.pickBest(volumes), isNull);
    });

    test('a writable flash drive wins over the device memory', () {
      const volumes = [
        StorageVolume(
          path: '/storage/emulated/0',
          totalBytes: 64000,
          freeBytes: 63000,
        ),
        StorageVolume(
          path: '/storage/1A2B-3C4D',
          removable: true,
          totalBytes: 16000,
          freeBytes: 15000,
        ),
      ];
      expect(MediaStore.pickBest(volumes)?.path, '/storage/1A2B-3C4D');
    });

    test('returns nothing when no volume accepts writes', () {
      const volumes = [
        StorageVolume(path: '', root: '/storage/1A2B-3C4D', writable: false),
      ];
      expect(MediaStore.pickBest(volumes), isNull);
    });
  });

  group('MediaStore.diagnosticsFor', () {
    test('prints the current folder and every volume with its path', () {
      const volumes = [
        StorageVolume(
          path: '/storage/emulated/0',
          label: 'emulated',
          totalBytes: 64000,
        ),
        StorageVolume(
          path: '/storage/1A2B-3C4D',
          root: '/storage/1A2B-3C4D',
          uuid: '1A2B-3C4D',
          removable: true,
          totalBytes: 16000,
        ),
        StorageVolume(
          path: '',
          root: '/storage/9Z9Z-9Z9Z',
          uuid: '9Z9Z-9Z9Z',
          removable: true,
          writable: false,
        ),
      ];
      final lines = MediaStore.diagnosticsFor(volumes, '/storage/1A2B-3C4D/KayanTV');
      // A path is wrapped in left-to-right marks so its leading slash stays at
      // the front inside an Arabic line.
      String ltr(String value) => '\u202A$value\u202C';
      expect(lines.first, 'مكان المحتوى الحالي: ${ltr('/storage/1A2B-3C4D/KayanTV')}');
      expect(lines[1],
          'ذاكرة الجهاز ${ltr('emulated')} — ${ltr('/storage/emulated/0')} — قابلة للكتابة');
      expect(lines[2],
          'فلاشة ${ltr('1A2B-3C4D')} — ${ltr('/storage/1A2B-3C4D')} — قابلة للكتابة');
      expect(lines[3],
          'فلاشة ${ltr('9Z9Z-9Z9Z')} — ${ltr('/storage/9Z9Z-9Z9Z')} — مش قابلة للكتابة');
    });

    test('says so when the screen sees no storage at all', () {
      final lines = MediaStore.diagnosticsFor(const [], null);
      expect(lines, hasLength(2));
      expect(lines.last, 'الشاشة مش شايفة أي مكان تخزين.');
    });
  });
}
