import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';
import 'package:test/test.dart';

/// A screen that behaves like the real one for the parts the protocol owns:
/// pairing, kiosk mode, the live mirror and the playlist.
class _FakeScreen implements ScreenServerDelegate {
  _FakeScreen({this.inKiosk = true});

  bool inKiosk;

  /// Where the screen writes: the drive, its own storage, or nowhere.
  StorageMode storageMode = StorageMode.flash;

  bool get usbPresent => storageMode == StorageMode.flash;
  int brightness = kDefaultBrightness;
  PlaylistManifest? stored;
  List<MediaFileInfo> files = const [];
  int exitCalls = 0;
  int liveStarts = 0;
  int liveStops = 0;
  final List<String> uploads = [];
  PlaylistManifest? applied;

  final KayanDevice _device = const KayanDevice(
    id: 'screen-1',
    name: kDefaultScreenName,
    ip: '127.0.0.1',
    port: 47920,
  );

  @override
  KayanDevice get device => _device;

  @override
  ScreenStatus get status => ScreenStatus(
        mode: PlayMode.both,
        usbPresent: usbPresent,
        usbFreeBytes: storageMode == StorageMode.none ? 0 : 8000000000,
        usbTotalBytes: storageMode == StorageMode.none ? 0 : 16000000000,
        storageMode: storageMode,
        storageReason: storageMode == StorageMode.none
            ? 'مفيش مكان تخزين الشاشة قادرة تكتب عليه'
            : '',
        playing: true,
        nowTitle: 'زيت ذرة',
        brightness: brightness,
      );

  @override
  Map<String, Object?> diagnostics() => {
        'frames': 'إطارات: 60/ث',
        'memoryMb': 120,
        'storage': const <String>['مكان المحتوى الحالي: /storage/1A2B-3C4D/KayanTV'],
      };

  int diagnosticsShows = 0;

  @override
  void showDiagnostics(int seconds) => diagnosticsShows++;

  @override
  Future<String> unpair() async => '654321';

  @override
  Future<void> setBrightness(int percent) async {
    brightness = clampBrightness(percent);
  }

  @override
  PlaylistManifest? get savedPlaylist => stored;

  @override
  Future<List<MediaFileInfo>> listMedia() async => files;

  @override
  Future<String?> pair({
    required String pin,
    required String client,
    required String name,
  }) async =>
      '$client-1000';

  @override
  Future<void> receiveUpload(String file, Stream<List<int>> data) async {
    await data.drain<void>();
    uploads.add(file);
  }

  @override
  Future<PushResult> applyManifest(PlaylistManifest manifest) async {
    applied = manifest;
    return PushResult(
      revision: manifest.revision,
      savedFiles: manifest.allItems.map((item) => item.file).toList(),
    );
  }

  @override
  Future<CallRequest> ring(CallRequest request) async => request;

  @override
  Future<String?> answerCall(String callId, String by) async => callId;

  @override
  Future<String?> cancelCall(String callId) async => callId;

  @override
  Future<void> setTicker(TickerConfig ticker) async {}

  String exitPassword = '2468';

  @override
  Future<void> setExitPassword(String password) async =>
      exitPassword = password;

  DisplayConfig _display = const DisplayConfig();

  @override
  DisplayConfig get display => _display;

  @override
  Future<void> setDisplay(DisplayConfig display) async => _display = display;

  BrandConfig _brand = const BrandConfig();

  @override
  BrandConfig get brand => _brand;

  @override
  Future<void> setBrand(BrandConfig brand) async => _brand = brand;

  @override
  Future<void> saveBrandLogo(String name, Stream<List<int>> data) async {
    await data.drain<void>();
  }

  @override
  Future<void> setMode(PlayMode mode) async {}

  @override
  Future<LiveAnswer> startLive(LiveRequest request) async {
    liveStarts++;
    return LiveAnswer(
      sessionId: request.sessionId,
      answer: const {'type': 'answer', 'sdp': 'v=0 answer'},
    );
  }

  @override
  Future<void> stopLive() async {
    liveStops++;
  }

  @override
  Future<bool> exitKiosk() async {
    exitCalls++;
    if (!inKiosk) return false;
    inKiosk = false;
    return true;
  }

  @override
  void clientConnectionChanged(Map<String, int> connectedClients) {}
}

/// One HTTP call, so a test can assert the exact status code and body the
/// manager app will see.
Future<(int, Map<String, Object?>)> _call(
  int port,
  String method,
  String path, {
  String? token,
  Object? body,
}) async {
  final client = HttpClient();
  try {
    final request =
        await client.openUrl(method, Uri.parse('http://127.0.0.1:$port$path'));
    if (token != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
    }
    final response = await request.close();
    final text = await utf8.decoder.bind(response).join();
    final decoded = text.isEmpty ? <String, Object?>{} : jsonDecode(text);
    return (response.statusCode, decoded is Map<String, Object?>
        ? decoded
        : (decoded as Map).cast<String, Object?>());
  } finally {
    client.close(force: true);
  }
}

void main() {
  // Two test files run at the same time in separate processes, so a fixed
  // port range collides. Start somewhere of our own for each run.
  var nextPort = 44000 + DateTime.now().microsecondsSinceEpoch % 800;

  Future<(KayanScreenServer, _FakeScreen, ScreenApi, int)> startScreen({
    bool inKiosk = true,
  }) async {
    final fake = _FakeScreen(inKiosk: inKiosk);
    // Another test process may hold the port we picked; move on until one
    // binds instead of failing the run.
    late int port;
    late KayanScreenServer server;
    var attempts = 0;
    while (true) {
      port = nextPort++;
      server = KayanScreenServer(delegate: fake, port: port, pin: '123456');
      try {
        await server.start();
        break;
      } on SocketException {
        attempts++;
        if (attempts > 30) rethrow;
      }
    }
    final api = ScreenApi(baseUri: Uri.parse('http://127.0.0.1:$port'));
    addTearDown(() async {
      api.close();
      await server.stop();
    });
    return (server, fake, api, port);
  }

  group('الخروج من الكشك', () {
    test('المدير المقترن بيخرج الشاشة من الكشك', () async {
      final (_, fake, api, _) = await startScreen();
      await api.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');

      final result = await api.exitKiosk();

      expect(result.exited, isTrue);
      expect(result.error, isEmpty);
      expect(fake.inKiosk, isFalse);
      expect(fake.exitCalls, 1);
    });

    test('الشاشة اللي مش في الكشك بترد 409 بسبب عربي', () async {
      final (_, fake, api, port) = await startScreen(inKiosk: false);
      await api.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');

      final (status, body) = await _call(
        port,
        'POST',
        '/api/v1/kiosk/exit',
        token: 'manager-1000',
        body: const {},
      );

      expect(status, 409);
      expect(body['exited'], isFalse);
      expect(body['error'], contains('مش في وضع الكشك'));
      expect(fake.exitCalls, 1);
    });

    test('توكن برنامج العرض ممنوع من الخروج', () async {
      final (_, fake, api, _) = await startScreen();
      await api.pair(pin: '123456', client: 'display', name: 'برنامج العرض');

      final result = await api.exitKiosk();

      expect(result.exited, isFalse);
      expect(result.error, contains('مش مقترن كبرنامج مدير'));
      expect(fake.inKiosk, isTrue);
      expect(fake.exitCalls, 0);
    });

    test('توكن مش مربوط بيرد 401 بنفس الرسالة', () async {
      final (_, _, _, port) = await startScreen();

      final (status, body) = await _call(
        port,
        'POST',
        '/api/v1/kiosk/exit',
        token: 'manager-777',
        body: const {},
      );

      expect(status, 401);
      expect(body['exited'], isFalse);
      expect(body['error'], contains('اربط الشاشة'));
    });

    test('التوكن المحفوظ بعد إعادة التشغيل بيفضل معروف كمدير', () async {
      final (server, fake, _, port) = await startScreen();

      server.rememberToken('manager-9999');

      final (status, body) = await _call(
        port,
        'POST',
        '/api/v1/kiosk/exit',
        token: 'manager-9999',
        body: const {},
      );

      expect(status, 200);
      expect(body['exited'], isTrue);
      expect(fake.inKiosk, isFalse);
    });
  });

  group('البث الحي', () {
    test('المدير بيبدأ البث والعرض بيرجع بعده', () async {
      final (_, fake, api, _) = await startScreen();
      await api.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');

      final events = <ScreenEvent>[];
      final sub = api.events().listen(events.add);
      addTearDown(sub.cancel);
      await Future<void>.delayed(const Duration(milliseconds: 300));

      final answer = await api.startLive(
        sessionId: 'live-1',
        offer: const {'type': 'offer', 'sdp': 'v=0 offer'},
        title: 'شاشة أ. أحمد',
      );
      expect(answer.accepted, isTrue);
      expect(answer.answer['sdp'], 'v=0 answer');

      await api.stopLive();
      expect(fake.liveStarts, 1);
      expect(fake.liveStops, 1);

      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(events.any((e) => e.type == ScreenEvent.liveStarted), isTrue);
      expect(events.any((e) => e.type == ScreenEvent.liveStopped), isTrue);
    });

    test('برنامج العرض مش مسموح له يبدأ بث', () async {
      final (_, fake, api, _) = await startScreen();
      await api.pair(pin: '123456', client: 'display', name: 'برنامج العرض');

      await expectLater(
        api.startLive(
          sessionId: 'live-2',
          offer: const {'type': 'offer', 'sdp': 'v=0'},
        ),
        throwsA(isA<KayanProtocolException>()
            .having((e) => e.statusCode, 'statusCode', 403)),
      );
      expect(fake.liveStarts, 0);
    });
  });

  group('العرض والرفع', () {
    test('رفع ملف باسم فيه مسار بيترفض', () async {
      final (_, fake, api, port) = await startScreen();
      await api.pair(pin: '123456', client: 'display', name: 'برنامج العرض');

      final (status, body) = await _call(
        port,
        'POST',
        '/api/v1/upload?file=../../secret.txt',
        token: 'display-1000',
      );

      expect(status, 400);
      expect(body['error'], contains('غير صالح'));
      expect(fake.uploads, isEmpty);
    });

    test('apply من غير playlistId بيترفض', () async {
      final (_, _, api, port) = await startScreen();
      await api.pair(pin: '123456', client: 'display', name: 'برنامج العرض');

      final (status, body) = await _call(
        port,
        'POST',
        '/api/v1/apply',
        token: 'display-1000',
        body: const {'revision': 3},
      );

      expect(status, 400);
      expect(body['error'], contains('ناقص'));
    });

    test('النداء بيطلع بمفتاح id زي العقد', () async {
      final (_, _, api, port) = await startScreen();
      await api.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');

      final (status, body) = await _call(
        port,
        'POST',
        '/api/v1/call',
        token: 'manager-1000',
        body: const {'from': 'أ. أحمد القليتى', 'timeoutSec': 30},
      );

      expect(status, 200);
      final call = (body['call'] as Map).cast<String, Object?>();
      expect(call['id'], isNotEmpty);
      expect(call['answeredBy'], isEmpty);
    });

    test('الحالة من غير توكن بترد 401', () async {      final (_, _, _, port) = await startScreen();

      final (status, _) = await _call(port, 'GET', '/api/v1/status');
      expect(status, 401);

      final (infoStatus, info) = await _call(port, 'GET', '/api/v1/info');
      expect(infoStatus, 200);
      expect((info['device'] as Map)['name'], kDefaultScreenName);
    });
  });

  group('الـWebSocket', () {
    test('بيبعت الحالة أول ما يوصل وبيرد pong', () async {
      final (_, _, api, _) = await startScreen();
      await api.pair(pin: '123456', client: 'display', name: 'برنامج العرض');

      final events = <ScreenEvent>[];
      final socket = await WebSocket.connect(
        'ws://127.0.0.1:${api.baseUri.port}/ws?token=display-1000',
      );
      addTearDown(socket.close);
      final done = Completer<void>();
      socket.listen((message) {
        final event = ScreenEvent.tryParse(message as String? ?? '');
        if (event != null) {
          events.add(event);
          if (event.type == 'pong' && !done.isCompleted) done.complete();
        }
      });

      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(events.first.type, ScreenEvent.status);

      socket.add(jsonEncode({'type': 'ping'}));
      await done.future.timeout(const Duration(seconds: 5));
      expect(events.last.type, 'pong');
    });
  });

  group('السطوع', () {
    test('السطوع بيتظبط وبيبان في الحالة', () async {
      final (_, fake, api, _) = await startScreen();
      await api.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');

      final applied = await api.setBrightness(60);

      expect(applied, 60);
      expect(fake.brightness, 60);
      expect((await api.status()).brightness, 60);
    });

    test('الشاشة بتحصر السطوع بين ١٠ و١٠٠', () async {
      final (_, fake, api, _) = await startScreen();
      await api.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');

      expect(await api.setBrightness(5), kMinBrightness);
      expect(await api.setBrightness(300), kMaxBrightness);
      expect(fake.brightness, kMaxBrightness);
      expect((await api.status()).brightness, kMaxBrightness);
    });

    test('طلب سطوع من غير رقم بيرجع 400 برسالة عربي', () async {
      final (_, fake, api, port) = await startScreen();
      await api.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');

      final (status, body) = await _call(
        port,
        'POST',
        '/api/v1/brightness',
        token: 'manager-1000',
        body: const {'percent': 'عالي'},
      );

      expect(status, 400);
      expect(body['error'], contains('السطوع'));
      expect(fake.brightness, kDefaultBrightness);
    });
  });

  group('اللي على الشاشة', () {
    test('الشاشة بترجع العرض المحفوظ، وفاضي لما مفيش حاجة', () async {
      final (_, fake, api, _) = await startScreen();
      await api.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');

      expect(await api.playlist(), isNull);

      fake.stored = const PlaylistManifest(
        playlistId: 'pl-7',
        revision: 7,
        images: [MediaItem(file: 'a.jpg', kind: MediaKind.image)],
        sentBy: 'السكرتيرة',
      );

      final saved = await api.playlist();
      expect(saved?.playlistId, 'pl-7');
      expect(saved?.revision, 7);
      expect(saved?.images.single.file, 'a.jpg');
    });

    test('قايمة الملفات على الفلاشة بترجع بالحجم والنوع', () async {
      final (_, fake, api, _) = await startScreen();
      await api.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');

      fake.files = const [
        MediaFileInfo(file: 'zayt.jpg', bytes: 812345),
        MediaFileInfo(file: 'gawla.mp4', bytes: 91234567, kind: MediaKind.video),
      ];

      final listing = await api.media();
      expect(listing.usbPresent, isTrue);
      expect(listing.freeBytes, 8000000000);
      expect(listing.files.length, 2);
      expect(listing.files[1].kind, MediaKind.video);
      expect(listing.files[1].bytes, 91234567);
    });

    test('فحص المساحة قبل الرفع: كفاية، مش كفاية، ومفيش فلاشة', () async {
      final (_, fake, api, _) = await startScreen();
      await api.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');

      final enough = await api.checkSpace(1024 * 1024);
      expect(enough.ok, isTrue);
      expect(enough.freeBytes, 8000000000);
      expect(enough.storageMode, StorageMode.flash);

      final tooBig = await api.checkSpace(9000000000);
      expect(tooBig.ok, isFalse);
      expect(tooBig.error, contains('مش كافية'));
      expect(tooBig.error, contains('الفلاشة'));

      // مفيش فلاشة بس الشاشة شغالة على ذاكرتها: الفحص بيعدي، والمحتوى بيتبعت
      // على الذاكرة بدل ما برنامج المدير يفتكر إن الشاشة مش قادرة تستقبل حاجة.
      fake.storageMode = StorageMode.internal;
      final onDevice = await api.checkSpace(1024);
      expect(onDevice.ok, isTrue);
      expect(onDevice.storageMode, StorageMode.internal);

      fake.storageMode = StorageMode.none;
      final nowhere = await api.checkSpace(1024);
      expect(nowhere.ok, isFalse);
      expect(nowhere.storageMode, StorageMode.none);
      expect(nowhere.error, contains('مكان تخزين'));
      expect(nowhere.error, isNot(contains('الفلاشة غير موجودة')));
    });

    test('الرفع بيبعت تقدم على الـWebSocket', () async {
      final (_, _, api, _) = await startScreen();
      await api.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');

      final events = <ScreenEvent>[];
      final socket = await WebSocket.connect(
        'ws://127.0.0.1:${api.baseUri.port}/ws?token=manager-1000',
      );
      addTearDown(socket.close);
      final finished = Completer<ScreenEvent>();
      socket.listen((message) {
        final event = ScreenEvent.tryParse(message as String? ?? '');
        if (event == null) return;
        events.add(event);
        if (event.type == ScreenEvent.uploadProgress &&
            event.data['done'] == true &&
            !finished.isCompleted) {
          finished.complete(event);
        }
      });
      await Future<void>.delayed(const Duration(milliseconds: 200));

      final temp = await Directory.systemTemp.createTemp('kayan-upload');
      addTearDown(() => temp.delete(recursive: true));
      final file = File('${temp.path}/big.mp4');
      await file.writeAsBytes(List<int>.filled(700 * 1024, 7));

      await api.uploadFile('big.mp4', file);

      final done = await finished.future.timeout(const Duration(seconds: 5));
      expect(done.data['file'], 'big.mp4');
      expect(done.data['received'], 700 * 1024);
      expect(
        events.where((event) =>
            event.type == ScreenEvent.uploadProgress &&
            event.data['done'] != true),
        isNotEmpty,
      );
    });
  });

  group('نماذج البروتوكول', () {
    test('رد الخروج من الكشك بيتقري ويكتب زي ما هو', () {
      final exit = KioskExit.fromJson(const {'exited': true, 'error': ''});
      expect(exit.exited, isTrue);
      expect(exit.toJson(), {'exited': true, 'error': ''});
    });

    test('إعلان الشاشة على الشبكة بيتقري صح', () {
      final device = KayanDevice.fromJson(const {
        'id': '3f9a1c2b7d4e5061',
        'name': 'شاشة السكرتيرة',
        'role': 'screen',
        'protocol': 1,
        'version': '0.1.0',
        'ip': '192.168.1.24',
        'port': 47800,
        'model': 'android',
      });
      expect(device.id, '3f9a1c2b7d4e5061');
      expect(device.port, kDefaultHttpPort);
      expect(device.protocol, kProtocolVersion);
    });

    test('الحدث المسطح بيتقري من غير غلاف', () {
      final event = ScreenEvent.tryParse(
          '{"type":"call.ended","callId":"c-1","answeredBy":"secretary"}');
      expect(event?.type, ScreenEvent.callEnded);
      expect(event?.data['answeredBy'], 'secretary');
    });
  });

  group('سطر الحالة على الشاشة', () {
    test('النداء اللي وصل بيتسجل بوقته ورده', () async {
      final (server, _, api, port) = await startScreen();
      final token =
          await api.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');
      final before = server.recent.length;

      final (status, _) =
          await _call(port, 'POST', '/api/v1/call', token: token, body: {
        'from': 'المدير',
      });

      expect(status, 200);
      expect(server.recent.length, greaterThan(before));
      final note = server.lastCommand!;
      expect(note.path, '/api/v1/call');
      expect(note.status, 200);
      expect(note.isCommand, isTrue);
      expect(note.ok, isTrue);
    });

    test('نداء من غير ربط بيتسجل مرفوض ومعاه سببه', () async {
      final (server, _, _, port) = await startScreen();

      final (status, _) =
          await _call(port, 'POST', '/api/v1/call', body: {'from': 'المدير'});

      expect(status, 401);
      final note = server.lastCommand!;
      expect(note.path, '/api/v1/call');
      expect(note.status, 401);
      expect(note.isCommand, isTrue);
      expect(note.ok, isFalse);
      expect(note.error, isNotEmpty);
    });

    test('قراءة الحالة مش أمر، فمش بتمسح آخر أمر', () async {
      final (server, _, _, port) = await startScreen();

      await _call(port, 'GET', '/api/v1/ping');

      expect(server.recent, isNotEmpty);
      expect(server.lastCommand, isNull);
    });

    test('المدير اللي بيفتح الاتصال بيتسجل من غير ما يبقى أمر', () async {
      final (server, _, api, port) = await startScreen();
      final token =
          await api.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');

      final socket =
          await WebSocket.connect('ws://127.0.0.1:$port/ws?token=$token');
      addTearDown(() => socket.close());
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(server.recent.last.path, '/ws');
      expect(server.recent.last.status, 101);
      expect(server.recent.last.isCommand, isFalse);
    });
  });
}
