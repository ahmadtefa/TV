import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_screen/src/services/device_channel.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';
import 'package:kayan_screen/src/services/media_store.dart';
import 'package:kayan_screen/src/ui/v2/reception_screen.dart';
import 'package:kayan_screen/src/ui/v2/screen_state.dart';

/// Where the content lives: the flash drive when one is plugged in, the
/// screen's own storage when it is not, and back to the drive when it returns.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('kayan/tv');

  setUpAll(() async {
    final loader = FontLoader('Tajawal')
      ..addFont(rootBundle.load('assets/fonts/Tajawal-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Tajawal-Bold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Tajawal-Medium.ttf'));
    await loader.load();
  });

  late Directory flash;
  late Directory device;

  setUp(() {
    flash = Directory.systemTemp.createTempSync('kayan-flash');
    device = Directory.systemTemp.createTempSync('kayan-device');
  });

  tearDown(() {
    for (final dir in [flash, device]) {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    }
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  void mockVolumes(List<Map<String, Object?>> volumes) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'volumes':
          return volumes;
        case 'space':
          return {'freeBytes': 900, 'totalBytes': 1000};
      }
      return null;
    });
  }

  Map<String, Object?> volume(String path,
          {required bool removable, bool writable = true}) =>
      {
        'path': path,
        'root': path,
        'uuid': removable ? '1A2B-3C4D' : '',
        'label': removable ? '1A2B-3C4D' : 'ذاكرة الجهاز',
        'removable': removable,
        'writable': writable,
        'freeBytes': removable ? 15000 : 63000,
        'totalBytes': removable ? 16000 : 64000,
        'state': 'mounted',
        'via': 'root',
      };

  test('الفلاشة هي الأولوية لما تكون راكبة', () async {
    mockVolumes([
      volume(device.path, removable: false),
      volume(flash.path, removable: true),
    ]);
    final media = MediaStore(DeviceChannel());
    await media.refresh();
    expect(media.root, '${flash.path}/KayanTV');
    expect(media.usbPresent, isTrue);
    expect(media.storageMode, StorageMode.flash);
    expect(media.storageReason, isEmpty);
    expect(media.onDeviceStorage, isFalse);
    expect(media.volumeSummary, startsWith('من الفلاشة'));
    expect(media.error, isEmpty);
  });

  test('من غير فلاشة الشاشة بتشتغل من ذاكرتها من غير أي رسالة خطأ', () async {
    mockVolumes([volume(device.path, removable: false)]);
    final media = MediaStore(DeviceChannel());
    await media.refresh();
    expect(media.root, '${device.path}/KayanTV');
    expect(media.onDeviceStorage, isTrue);
    expect(media.usbPresent, isFalse);
    expect(media.storageMode, StorageMode.internal,
        reason: 'المدير بيقرا ده بدل ما يفسّر usbPresent=false');
    expect(media.storageReason, isEmpty, reason: 'فيه مكان بيكتب عليه');
    expect(media.error, isEmpty, reason: 'مفيش فلاشة مش مشكلة');
    expect(media.storageLine, 'المحتوى على ذاكرة الشاشة');
    expect(media.mediaDir?.existsSync(), isTrue);
    expect(media.incomingDir?.existsSync(), isTrue);
  });

  test('شيل الفلاشة في نص التشغيل بيرجع للذاكرة، ورجوعها بيرجع للفلاشة', () async {
    mockVolumes([
      volume(device.path, removable: false),
      volume(flash.path, removable: true),
    ]);
    final media = MediaStore(DeviceChannel());
    await media.refresh();
    expect(media.usbPresent, isTrue);

    // الفلاشة اتشالت.
    mockVolumes([volume(device.path, removable: false)]);
    await media.refresh();
    expect(media.usbPresent, isFalse);
    expect(media.onDeviceStorage, isTrue);
    expect(media.root, '${device.path}/KayanTV');

    // رجعت تاني.
    mockVolumes([
      volume(device.path, removable: false),
      volume(flash.path, removable: true),
    ]);
    await media.refresh();
    expect(media.usbPresent, isTrue);
    expect(media.root, '${flash.path}/KayanTV');
  });

  test('فلاشة للقراءة بس بتتخطى والذاكرة الداخلية بتشتغل', () async {
    mockVolumes([
      volume(device.path, removable: false),
      volume(flash.path, removable: true, writable: false),
    ]);
    final media = MediaStore(DeviceChannel());
    await media.refresh();
    expect(media.onDeviceStorage, isTrue);
    expect(media.root, '${device.path}/KayanTV');
  });

  test('مفيش أي مكان تخزين: رسالة واضحة مش فشل صامت', () async {
    mockVolumes([]);
    final media = MediaStore(DeviceChannel());
    await media.refresh();
    expect(media.root, isNull);
    expect(media.mediaDir, isNull);
    expect(media.storageMode, StorageMode.none);
    expect(media.storageReason, isNotEmpty);
    expect(media.error, isNotEmpty);
    expect(media.volumeSummary, 'مفيش مكان تخزين');
  });

  test('الرفع اللي نزل على الفلاشة بيتلاقى لو الشاشة اتنقلت لذاكرتها', () async {
    mockVolumes([
      volume(device.path, removable: false),
      volume(flash.path, removable: true),
    ]);
    final media = MediaStore(DeviceChannel());
    await media.refresh();
    await media.saveUpload(
        '1.jpeg', Stream.value([0xFF, 0xD8, 0xFF, 0xE0]));
    expect(File('${flash.path}/KayanTV/incoming/1.jpeg').existsSync(), isTrue);

    // الفلاشة بقت مش قابلة للكتابة، فالشاشة اتنقلت لذاكرتها، والملف لسه مكانه.
    mockVolumes([
      volume(device.path, removable: false),
      volume(flash.path, removable: true, writable: false),
    ]);
    await media.refresh();
    expect(media.root, '${device.path}/KayanTV');

    final result = await media.apply(const PlaylistManifest(
      playlistId: 'pl-1',
      images: [MediaItem(file: '1.jpeg', kind: MediaKind.image)],
    ));
    expect(result.savedFiles, ['1.jpeg']);
    expect(File('${device.path}/KayanTV/media/1.jpeg').existsSync(), isTrue);
    expect(File('${flash.path}/KayanTV/incoming/1.jpeg').existsSync(), isFalse,
        reason: 'الملف اتنقل مش اتنسخ مرتين');
  });

  test('الملف اللي اترفع باسم والعرض سمّاه بلاحقة بيتطابق', () async {
    mockVolumes([volume(device.path, removable: false)]);
    final media = MediaStore(DeviceChannel());
    await media.refresh();
    await media.saveUpload('1.jpeg', Stream.value([0xFF, 0xD8, 0xFF, 0xE0]));

    final result = await media.apply(const PlaylistManifest(
      playlistId: 'pl-1',
      images: [MediaItem(file: '1.jpeg-1796934881496968', kind: MediaKind.image)],
    ));
    expect(result.savedFiles, ['1.jpeg-1796934881496968']);
    expect(
        File('${device.path}/KayanTV/media/1.jpeg-1796934881496968')
            .existsSync(),
        isTrue);
  });

  test('رفع ملف ثم قراءة القايمة فوراً بيرجّعه', () async {
    mockVolumes([volume(device.path, removable: false)]);
    final media = MediaStore(DeviceChannel());
    await media.refresh();

    await media.saveUpload(
        'kayan-1.jpeg', Stream.value([0xFF, 0xD8, 0xFF, 0xE0]));
    final afterUpload = await media.listFiles();
    final listed = afterUpload.where((f) => f.file == 'kayan-1.jpeg');
    expect(listed, hasLength(1), reason: 'الملف اترفع، لازم يبان في القايمة');
    expect(listed.first.pending, isTrue);
    expect(listed.first.kind, MediaKind.image);

    // وبعد ما عرض يسمّيه، بيفضل في القايمة بس مش pending.
    await media.apply(const PlaylistManifest(
      playlistId: 'pl-1',
      images: [MediaItem(file: 'kayan-1.jpeg', kind: MediaKind.image)],
    ));
    final afterApply = await media.listFiles();
    final applied = afterApply.firstWhere((f) => f.file == 'kayan-1.jpeg');
    expect(applied.pending, isFalse);
  });

  test('اسم الملف بلاحقة تانية بيتطابق لما يبقى مرشح واحد', () async {
    mockVolumes([volume(device.path, removable: false)]);
    final media = MediaStore(DeviceChannel());
    await media.refresh();
    await media.saveUpload(
        'IMG_2221.MOV-1111111111111111', Stream.value([1, 2, 3]));
    expect(MediaStore.baseName('IMG_2221.MOV-1111111111111111'),
        'IMG_2221.MOV');

    final result = await media.apply(const PlaylistManifest(
      playlistId: 'pl-1',
      videos: [MediaItem(file: 'IMG_2221.MOV-2222222222222222', kind: MediaKind.video)],
    ));
    expect(result.savedFiles, ['IMG_2221.MOV-2222222222222222']);
    expect(
        File('${device.path}/KayanTV/media/IMG_2221.MOV-2222222222222222')
            .existsSync(),
        isTrue);
  });

  test('مرشحين بلاحقتين مختلفتين: مفيش تخمين، رفض واضح', () async {
    mockVolumes([volume(device.path, removable: false)]);
    final media = MediaStore(DeviceChannel());
    await media.refresh();
    await media.saveUpload('1.jpeg-111111', Stream.value([0xFF, 0xD8, 0xFF, 0xE0]));
    await media.saveUpload('1.jpeg-222222', Stream.value([0xFF, 0xD8, 0xFF, 0xE1]));

    await expectLater(
      media.apply(const PlaylistManifest(
        playlistId: 'pl-1',
        images: [MediaItem(file: '1.jpeg-333333', kind: MediaKind.image)],
      )),
      throwsA(isA<ScreenRejection>()),
    );
  });

  test('ملف اترفض وقت الرفع: الرفض بيقول السبب وشرط H.264', () async {
    mockVolumes([volume(device.path, removable: false)]);
    final media = MediaStore(DeviceChannel());
    await media.refresh();
    await expectLater(
      media.saveUpload('clip.mkv', Stream.value([1, 2, 3])),
      throwsA(isA<MediaRejected>()),
    );

    await expectLater(
      media.apply(const PlaylistManifest(
        playlistId: 'pl-1',
        videos: [MediaItem(file: 'clip.mkv-1797085366746290', kind: MediaKind.video)],
      )),
      throwsA(isA<ScreenRejection>()
          .having((e) => e.fix, 'fix', contains('اترفض'))
          .having((e) => e.fix, 'fix', contains('H.264'))),
    );
  });

  test('اسم فيه علامة اتجاه مخفية بيلاقي الملف بنفس الاسم النضيف', () async {
    mockVolumes([volume(device.path, removable: false)]);
    final media = MediaStore(DeviceChannel());
    await media.refresh();
    await media.saveUpload(
        'IMG_2221.MOV-1797085366746290', Stream.value([1, 2, 3]));
    // الاسم اللي جاي من العرض فيه علامة اتجاه في الآخر، وشكله زي اللي على
    // الشاشة بالحرف.
    expect(MediaStore.cleanName('IMG_2221.MOV-1797085366746290\u200F'),
        'IMG_2221.MOV-1797085366746290');

    final result = await media.apply(const PlaylistManifest(
      playlistId: 'pl-1',
      videos: [
        MediaItem(
            file: 'IMG_2221.MOV-1797085366746290\u200F',
            kind: MediaKind.video),
      ],
    ));
    expect(result.savedFiles, ['IMG_2221.MOV-1797085366746290\u200F']);
    expect(
        File('${device.path}/KayanTV/media/IMG_2221.MOV-1797085366746290')
            .existsSync(),
        isTrue);
  });

  test('ملف على الشاشة اسمه فيه حرف مخفي والعرض باسم نضيف', () async {
    mockVolumes([volume(device.path, removable: false)]);
    final media = MediaStore(DeviceChannel());
    await media.refresh();
    final odd = File('${device.path}/KayanTV/incoming/1.jpeg\u200F');
    odd.writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE0]);

    final result = await media.apply(const PlaylistManifest(
      playlistId: 'pl-1',
      images: [MediaItem(file: '1.jpeg-999999', kind: MediaKind.image)],
    ));
    expect(result.savedFiles, ['1.jpeg-999999']);
    expect(File('${device.path}/KayanTV/media/1.jpeg-999999').existsSync(), isTrue);
  });

  test('اكتر من مرشح بعد شيل الحروف المخفية: مفيش تخمين والرد بيقول السبب',
      () async {
    mockVolumes([volume(device.path, removable: false)]);
    final media = MediaStore(DeviceChannel());
    await media.refresh();
    File('${device.path}/KayanTV/incoming/1.jpeg\u200F')
        .writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE0]);
    File('${device.path}/KayanTV/incoming/1.jpeg')
        .writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE1]);

    await expectLater(
      media.apply(const PlaylistManifest(
        playlistId: 'pl-1',
        images: [MediaItem(file: '1.jpeg-777777', kind: MediaKind.image)],
      )),
      throwsA(isA<ScreenRejection>()
          .having((e) => e.fix, 'fix', contains('حروف مخفية'))),
    );
  });

  test('عرض بينزّل ملف مش من ضمنه مايمسحوش، فالعرض اللي بعده بيلاقيه', () async {
    mockVolumes([volume(device.path, removable: false)]);
    final media = MediaStore(DeviceChannel());
    await media.refresh();
    await media.saveUpload('1.jpeg', Stream.value([0xFF, 0xD8, 0xFF, 0xE0]));
    await media.saveUpload('2.jpeg', Stream.value([0xFF, 0xD8, 0xFF, 0xE1]));

    // المدير بعت العرض وفيه 1.jpeg بس، و2.jpeg لسه في مجلد الاستلام.
    await media.apply(const PlaylistManifest(
      playlistId: 'pl-1',
      images: [MediaItem(file: '1.jpeg', kind: MediaKind.image)],
    ));
    expect(File('${device.path}/KayanTV/incoming/2.jpeg').existsSync(), isTrue,
        reason: 'ملف لسه طازة، مش من حق العرض يمسحه');

    // ضاف 2.jpeg وبعت العرض تاني: بيلاقيه وبيشتغل.
    final second = await media.apply(const PlaylistManifest(
      playlistId: 'pl-2',
      images: [
        MediaItem(file: '1.jpeg', kind: MediaKind.image),
        MediaItem(file: '2.jpeg', kind: MediaKind.image),
      ],
    ));
    expect(second.savedFiles, ['2.jpeg']);
    expect(File('${device.path}/KayanTV/media/2.jpeg').existsSync(), isTrue);
  });

  test('ملف مش موجود خالص: رفض عربي بيقول الشاشة عندها إيه', () async {
    mockVolumes([volume(device.path, removable: false)]);
    final media = MediaStore(DeviceChannel());
    await media.refresh();
    await media.saveUpload('2.jpeg', Stream.value([0xFF, 0xD8, 0xFF, 0xE0]));

    await expectLater(
      media.apply(const PlaylistManifest(
        playlistId: 'pl-1',
        images: [MediaItem(file: '9.jpeg-17', kind: MediaKind.image)],
      )),
      throwsA(isA<ScreenRejection>()
          .having((e) => e.error, 'error', contains('9.jpeg-17'))
          .having((e) => e.fix, 'fix', contains('2.jpeg'))),
    );
  });

  test('فلاشة راكبة ومش قابلة للكتابة: الشاشة بتقول كده مش «مفيش فلاشة»',
      () async {
    mockVolumes([
      volume(device.path, removable: false),
      volume(flash.path, removable: true, writable: false),
    ]);
    final media = MediaStore(DeviceChannel());
    await media.refresh();
    expect(media.storageMode, StorageMode.internal);
    expect(media.storageNote, contains('راكبة'));
    expect(media.storageNote, contains('مش قادرة أكتب عليها'));
  });

  testWidgets('سطر الحالة بيقول المحتوى فين', (tester) async {
    tester.view.physicalSize = const Size(3420, 2160);
    tester.view.devicePixelRatio = 2;

    Future<void> shot(ScreenView view, String name) async {
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.rtl,
        child: ReceptionScreen(view: view),
      ));
      await tester.pump();
      await expectLater(
        find.byType(ReceptionScreen),
        matchesGoldenFile('goldens/$name.png'),
      );
    }

    const base = ScreenView(
      beaconLine: 'ببعت إشارة على 47801 · 192.168.1.24 · 148 إشارة',
    );
    // الشغال من الفلاشة.
    await shot(
      base.copyWith(volumeSummary: 'من الفلاشة · شايفة 2 مكان تخزين'),
      '95-storage-flash',
    );
    // بعد ما الفلاشة اتشالت: شغال من ذاكرة الشاشة، بدون صندوق أحمر.
    await shot(
      base.copyWith(
        volumeSummary: 'من ذاكرة الشاشة · شايفة 1 مكان تخزين',
        storageNote: ScreenView.internalStorageNote,
      ),
      '96-storage-device',
    );
    // رجعت الفلاشة: نفس سطر الفلاشة.
    await shot(
      base.copyWith(volumeSummary: 'من الفلاشة · شايفة 2 مكان تخزين'),
      '97-storage-flash-back',
    );
  });
}
