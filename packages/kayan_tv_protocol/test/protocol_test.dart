import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';
import 'package:test/test.dart';

class _FakeDelegate implements ScreenServerDelegate {
  _FakeDelegate(this._device);

  final KayanDevice _device;
  PlaylistManifest? lastManifest;
  final Map<String, List<int>> uploads = {};
  CallRequest? ringing;
  String? answeredBy;
  int clients = 0;

  int brightness = kDefaultBrightness;

  @override
  Future<void> setBrightness(int percent) async {
    brightness = clampBrightness(percent);
  }

  @override
  PlaylistManifest? get savedPlaylist => lastManifest;

  @override
  Future<List<MediaFileInfo>> listMedia() async => const [
        MediaFileInfo(file: 'a.jpg', bytes: 1000),
      ];

  @override
  KayanDevice get device => _device;

  @override
  ScreenStatus get status => ScreenStatus(
        mode: lastManifest?.mode ?? PlayMode.both,
        usbPresent: true,
        usbFreeBytes: 8000000000,
        usbTotalBytes: 16000000000,
        playing: ringing == null,
        nowTitle: 'زيت ذرة',
        revision: lastManifest?.revision ?? 0,
        ticker: lastManifest?.ticker ?? const TickerConfig(enabled: false),
        muteVideo: lastManifest?.muteVideo ?? false,
      );

  String pin = '123456';
  bool paired = true;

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
  Future<String> unpair() async {
    paired = false;
    pin = '654321';
    return pin;
  }

  @override
  Future<String?> pair({
    required String pin,
    required String client,
    required String name,
  }) async =>
      pin == this.pin ? 'token-$client' : null;

  @override
  Future<void> receiveUpload(String file, Stream<List<int>> data) async {
    uploads[file] = await data.expand((chunk) => chunk).toList();
  }

  @override
  @override
  Future<PushResult> applyManifest(PlaylistManifest manifest) async {
    lastManifest = manifest;
    return PushResult(
      revision: manifest.revision,
      savedFiles: manifest.allItems.map((item) => item.file).toList(),
      freeBytes: 7000000000,
    );
  }

  @override
  Future<CallRequest> ring(CallRequest request) async {
    ringing = request;
    return request;
  }

  @override
  Future<String?> answerCall(String callId, String by) async {
    answeredBy = by;
    final ended = ringing?.callId;
    ringing = null;
    return ended;
  }

  @override
  Future<String?> cancelCall(String callId) async {
    final ended = ringing?.callId;
    ringing = null;
    return ended;
  }

  TickerConfig? lastTicker;

  @override
  Future<void> setTicker(TickerConfig ticker) async => lastTicker = ticker;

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

  bool kioskLeft = false;
  LiveRequest? live;

  @override
  Future<LiveAnswer> startLive(LiveRequest request) async {
    live = request;
    return LiveAnswer(
      sessionId: request.sessionId,
      answer: const {'type': 'answer', 'sdp': 'v=0 test'},
    );
  }

  @override
  Future<void> stopLive() async => live = null;

  @override
  Future<bool> exitKiosk() async {
    if (kioskLeft) return false;
    kioskLeft = true;
    return true;
  }

  @override
  void clientConnectionChanged(Map<String, int> connectedClients) =>
      clients = connectedClients.values.fold(0, (sum, count) => sum + count);
}

void main() {
  const device = KayanDevice(
    id: 'screen-1',
    name: kDefaultScreenName,
    ip: '127.0.0.1',
    port: 47911,
  );

  test('manifest survives a JSON round trip', () {
    final manifest = PlaylistManifest(
      playlistId: 'pl-1',
      revision: 4,
      mode: PlayMode.both,
      images: const [
        MediaItem(
            file: 'a.jpg',
            kind: MediaKind.image,
            title: 'زيت ذرة',
            durationMs: 5000),
      ],
      videos: const [
        MediaItem(
            file: 'b.mp4', kind: MediaKind.video, title: 'جولة في المصنع'),
      ],
      ticker: const TickerConfig(
          enabled: true, text: 'عروض الأسبوع | شكراً لتعاملكم معنا'),
      schedule: const [
        ScheduleSlot(
            id: 's1', label: 'صور المنتجات', start: '09:00', end: '12:00'),
      ],
      sentBy: 'أحمد',
    );

    final decoded = PlaylistManifest.fromJson(
      jsonDecode(jsonEncode(manifest.toJson())) as Map<String, Object?>,
    );

    expect(decoded.mode, PlayMode.both);
    expect(decoded.effectiveLayout.imageSlots, 4);
    expect(decoded.images.single.title, 'زيت ذرة');
    expect(decoded.videos.single.kind, MediaKind.video);
    expect(decoded.ticker.lines, ['عروض الأسبوع', 'شكراً لتعاملكم معنا']);
    expect(decoded.schedule.single.end, '12:00');
    expect(decoded.sentBy, 'أحمد');
  });

  test('كتم صوت الفيديو بيسافر مع المانيفست، وغيابه معناه الصوت شغال',
      () {
    const silent = PlaylistManifest(
      playlistId: 'pl-mute',
      muteVideo: true,
    );
    final back = PlaylistManifest.fromJson(
      jsonDecode(jsonEncode(silent.toJson())) as Map<String, Object?>,
    );
    expect(back.muteVideo, isTrue);
    expect(
      PlaylistManifest.fromJson(const {'playlistId': 'pl-1'}).muteVideo,
      isFalse,
      reason: 'العميل القديم مش بيبعت الحقل، والصوت بيفضل شغال',
    );
    // الشاشة بتطبق نسخة معدّلة برقم النسخة، والكتم لازم يعدّي معاها.
    expect(silent.copyWith(revision: 9).muteVideo, isTrue,
        reason: 'copyWith بيسيب الكتم زي ما هو');
    expect(
      ScreenStatus(muteVideo: true).toJson()['muteVideo'],
      isTrue,
      reason: 'الحالة بتقول للمدير إن الشاشة كاتمة',
    );
  });

  test('إلغاء الربط بيمسح التوكن ويطلّع كود جديد', () async {
    final delegate = _FakeDelegate(device);
    final server =
        KayanScreenServer(delegate: delegate, port: device.port, pin: '123456');
    await server.start();
    addTearDown(server.stop);

    final manager =
        ScreenApi(baseUri: Uri.parse('http://127.0.0.1:${device.port}'));
    addTearDown(manager.close);
    await manager.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');

    final pin = await manager.resetPairing();
    expect(pin, '654321');
    expect(delegate.paired, isFalse);

    await expectLater(manager.status(), throwsA(isA<KayanProtocolException>()));

    final again =
        ScreenApi(baseUri: Uri.parse('http://127.0.0.1:${device.port}'));
    addTearDown(again.close);
    final token =
        await again.pair(pin: '654321', client: 'manager', name: 'برنامج المدير');
    expect(token, 'token-manager');
  });

  test('مانيفست من نسخة مدير قديمة مش بيمسح الشاشة', () async {
    final delegate = _FakeDelegate(device);
    final server =
        KayanScreenServer(delegate: delegate, port: device.port, pin: '123456');
    await server.start();
    addTearDown(server.stop);

    final manager =
        ScreenApi(baseUri: Uri.parse('http://127.0.0.1:${device.port}'));
    addTearDown(manager.close);
    final token =
        await manager.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');

    // عرض حديث: أجزاء + تيكر + كتم.
    await manager.apply(const PlaylistManifest(
      playlistId: 'pl-new',
      revision: 5,
      ticker: TickerConfig(enabled: true, text: 'عروض الأسبوع', speed: 90),
      muteVideo: true,
      layout: LayoutSpec(
        id: 'layout-1',
        explicitSlots: true,
        slots: [
          SlotSpec(id: 'slot-1', kind: SlotKind.video, files: ['a.mp4']),
        ],
      ),
    ));
    expect(delegate.lastManifest?.ticker.text, 'عروض الأسبوع');

    // عميل قديم: mode + images + videos بس، من غير تيكر ولا كتم ولا أجزاء.
    final client = HttpClient();
    addTearDown(client.close);
    final request = await client.postUrl(
        Uri.parse('http://127.0.0.1:${device.port}/api/v1/apply'));
    request.headers.set('Authorization', 'Bearer $token');
    request.headers.contentType = ContentType.json;
    request.write('{"playlistId":"pl-old","revision":6,"mode":"both",'
        '"images":[{"file":"a.jpg","kind":"image"}],'
        '"videos":[{"file":"b.mp4","kind":"video"}]}');
    final response = await request.close();
    final body = jsonDecode(await response.transform(utf8.decoder).join())
        as Map<String, Object?>;

    expect(response.statusCode, 200, reason: '$body');
    final applied = delegate.lastManifest!;
    // الشاشة فضلت شغالة: الصور والفيديو وصلوا والأجزاء اتحوّلت من mode.
    expect(applied.images.map((item) => item.file), contains('a.jpg'));
    expect(applied.videos.map((item) => item.file), contains('b.mp4'));
    expect(applied.effectiveSlots, isNotEmpty);
    // واللي العميل القديم مش بيعرفه فضل زي ما هو بدل ما يتصفّر.
    expect(applied.ticker.text, 'عروض الأسبوع');
    expect(applied.ticker.speed, 90);
    expect(applied.muteVideo, isTrue);
  });

  test('مانيفست من غير تيكر بيسيب تيكر الشاشة زي ما هو', () async {
    final delegate = _FakeDelegate(device);
    final server =
        KayanScreenServer(delegate: delegate, port: device.port, pin: '123456');
    await server.start();
    addTearDown(server.stop);

    final manager =
        ScreenApi(baseUri: Uri.parse('http://127.0.0.1:${device.port}'));
    addTearDown(manager.close);
    final token =
        await manager.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');

    await manager.apply(const PlaylistManifest(
      playlistId: 'pl-1',
      revision: 1,
      ticker: TickerConfig(enabled: true, text: 'عروض الأسبوع', speed: 90),
    ));
    expect(delegate.lastManifest?.ticker.text, 'عروض الأسبوع');

    // مانيفست مش بيذكر التيكر خالص: الشاشة بتسيب اللي عندها.
    final client = HttpClient();
    addTearDown(client.close);
    Future<Map<String, Object?>> post(String body) async {
      final request = await client.postUrl(
          Uri.parse('http://127.0.0.1:${device.port}/api/v1/apply'));
      request.headers.set('Authorization', 'Bearer $token');
      request.headers.contentType = ContentType.json;
      request.write(body);
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      return jsonDecode(text) as Map<String, Object?>;
    }

    await post('{"playlistId":"pl-2","revision":2}');
    expect(delegate.lastManifest?.ticker.text, 'عروض الأسبوع',
        reason: 'إرسال صورة مش معناه تصفير التيكر');
    expect(delegate.lastManifest?.ticker.speed, 90);
    expect(delegate.lastManifest?.ticker.enabled, isTrue);

    // تيكر فاضي بيتبعت صريح: النص بيتفضّى فعلًا والشريط يختفي.
    await post('{"playlistId":"pl-3","revision":3,'
        '"ticker":{"enabled":false,"text":""}}');
    expect(delegate.lastManifest?.ticker.text, isEmpty);
    expect(delegate.lastManifest?.ticker.enabled, isFalse);
  });

  test('أمر الشريط بيوصل بنفسه، سواء الحقول فوق أو جوّه ticker', () async {
    final delegate = _FakeDelegate(device);
    final server =
        KayanScreenServer(delegate: delegate, port: device.port, pin: '123456');
    await server.start();
    addTearDown(server.stop);

    final manager =
        ScreenApi(baseUri: Uri.parse('http://127.0.0.1:${device.port}'));
    addTearDown(manager.close);
    final token = await manager.pair(
        pin: '123456', client: 'manager', name: 'برنامج المدير');

    final client = HttpClient();
    addTearDown(client.close);
    Future<void> postTicker(String body) async {
      final request = await client.postUrl(
          Uri.parse('http://127.0.0.1:${device.port}/api/v1/ticker'));
      request.headers.set('Authorization', 'Bearer $token');
      request.headers.contentType = ContentType.json;
      request.write(body);
      final response = await request.close();
      await response.drain<void>();
      expect(response.statusCode, 200);
    }

    // الحقول فوق زي ما الـendpoint موصوف.
    await postTicker('{"enabled":true,"text":"عروض الأسبوع"}');
    expect(delegate.lastTicker?.text, 'عروض الأسبوع');
    expect(delegate.lastTicker?.enabled, isTrue);

    // مدير بيلفّهم جوّه ticker: الشاشة تفهمهم بدل ما ترد ok ومايحصلش حاجة.
    await postTicker('{"ticker":{"enabled":true,"text":"خصم ٢٥٪"}}');
    expect(delegate.lastTicker?.text, 'خصم ٢٥٪');

    // إطفاء صريح: الشريط يختفي.
    await postTicker('{"enabled":false,"text":""}');
    expect(delegate.lastTicker?.enabled, isFalse);
    expect(delegate.lastTicker?.text, isEmpty);
  });

  test('المدير اللي بيبعت ping بتوكنه بيبان متصل، والسكوت الطويل بيطفي النور',
      () async {
    final delegate = _FakeDelegate(device);
    final server = KayanScreenServer(
      delegate: delegate,
      port: device.port,
      pin: '123456',
      seenWindow: const Duration(milliseconds: 400),
      sweepEvery: const Duration(milliseconds: 100),
    );
    await server.start();
    addTearDown(server.stop);

    final manager =
        ScreenApi(baseUri: Uri.parse('http://127.0.0.1:${device.port}'));
    addTearDown(manager.close);
    final token = await manager.pair(
        pin: '123456', client: 'manager', name: 'برنامج المدير');

    final client = HttpClient();
    addTearDown(client.close);
    Future<void> ping() async {
      final request = await client.getUrl(Uri.parse(
          'http://127.0.0.1:${device.port}/api/v1/ping?token=$token'));
      final response = await request.close();
      await response.drain<void>();
    }

    // الربط نفسه بيسجّل المدير، فلما يسكت أطول من المدة النور يطفي.
    await Future<void>.delayed(const Duration(milliseconds: 800));
    expect(delegate.clients, 0);

    await ping();
    expect(delegate.clients, 1,
        reason: 'ping بتوكن المدير معناه المدير لسه موجود، مش غير متصل');
  });

  test('المدير بيقرأ تشخيص الشاشة ويعرضه على التلفزيون', () async {
    final delegate = _FakeDelegate(device);
    final server =
        KayanScreenServer(delegate: delegate, port: device.port, pin: '123456');
    await server.start();
    addTearDown(server.stop);

    final manager =
        ScreenApi(baseUri: Uri.parse('http://127.0.0.1:${device.port}'));
    addTearDown(manager.close);
    await manager.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');

    final report = await manager.diagnostics();
    expect(report['frames'], isA<String>());
    expect(report['memoryMb'], isA<num>());

    await manager.showDiagnostics(30);
    expect(delegate.diagnosticsShows, 1);
  });

  test('برنامج العرض مش مسموح له يعرض التشخيص على الشاشة', () async {
    final delegate = _FakeDelegate(device);
    final server =
        KayanScreenServer(delegate: delegate, port: device.port, pin: '123456');
    await server.start();
    addTearDown(server.stop);

    final display =
        ScreenApi(baseUri: Uri.parse('http://127.0.0.1:${device.port}'));
    addTearDown(display.close);
    await display.pair(pin: '123456', client: 'display', name: 'برنامج العرض');

    await expectLater(
      display.showDiagnostics(30),
      throwsA(isA<KayanProtocolException>()),
    );
    expect(delegate.diagnosticsShows, 0);
  });

  test('برنامج العرض مش مسموح له يلغي الربط', () async {
    final delegate = _FakeDelegate(device);
    final server =
        KayanScreenServer(delegate: delegate, port: device.port, pin: '123456');
    await server.start();
    addTearDown(server.stop);

    final display =
        ScreenApi(baseUri: Uri.parse('http://127.0.0.1:${device.port}'));
    addTearDown(display.close);
    await display.pair(pin: '123456', client: 'display', name: 'برنامج العرض');

    await expectLater(
      display.resetPairing(),
      throwsA(isA<KayanProtocolException>()),
    );
    expect(delegate.paired, isTrue, reason: 'الربط ما اتلغاش');
  });

  test('screen rejects a bad PIN and accepts the right one', () async {
    final delegate = _FakeDelegate(device);
    final server =
        KayanScreenServer(delegate: delegate, port: device.port, pin: '123456');
    await server.start();
    addTearDown(server.stop);

    final api =
        ScreenApi(baseUri: Uri.parse('http://127.0.0.1:${device.port}'));
    addTearDown(api.close);

    final info = await api.info();
    expect(info.name, kDefaultScreenName);

    expect(
      () => api.pair(pin: '000000', client: 'display', name: 'برنامج العرض'),
      throwsA(isA<KayanProtocolException>()),
    );

    final token =
        await api.pair(pin: '123456', client: 'display', name: 'برنامج العرض');
    expect(token, 'token-display');

    final status = await api.status();
    expect(status.usbPresent, isTrue);
    expect(status.nowTitle, 'زيت ذرة');
  });

  test('push uploads a file and applies the manifest', () async {
    final delegate = _FakeDelegate(device);
    final server =
        KayanScreenServer(delegate: delegate, port: device.port, pin: '123456');
    await server.start();
    addTearDown(server.stop);

    final api =
        ScreenApi(baseUri: Uri.parse('http://127.0.0.1:${device.port}'));
    addTearDown(api.close);
    await api.pair(pin: '123456', client: 'display', name: 'برنامج العرض');

    final temp = await Directory.systemTemp.createTemp('kayan-test');
    addTearDown(() => temp.delete(recursive: true));
    final file = File('${temp.path}/a.jpg');
    await file.writeAsBytes(List<int>.generate(1024, (index) => index % 256));

    await api.uploadFile('a.jpg', file);
    expect(delegate.uploads['a.jpg']?.length, 1024);

    final result = await api.apply(
      PlaylistManifest(
        playlistId: 'pl-2',
        revision: 5,
        images: const [MediaItem(file: 'a.jpg', kind: MediaKind.image)],
        sentBy: 'السكرتيرة',
      ),
    );
    expect(result.revision, 5);
    expect(delegate.lastManifest?.images.single.file, 'a.jpg');
  });

  test('only the manager can change the kiosk exit password', () async {
    final delegate = _FakeDelegate(device);
    final server =
        KayanScreenServer(delegate: delegate, port: device.port, pin: '123456');
    await server.start();
    addTearDown(server.stop);

    final client = HttpClient();
    addTearDown(client.close);
    Future<(int, Map<String, Object?>)> post(String token, String body) async {
      final request = await client.post(
          '127.0.0.1', device.port, '/api/v1/kiosk/password');
      request.headers.set('Authorization', 'Bearer $token');
      request.headers.contentType = ContentType.json;
      request.write(body);
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      return (
        response.statusCode,
        jsonDecode(text) as Map<String, Object?>,
      );
    }

    // Nobody paired yet.
    final (unauthorized, _) = await post('nothing', '{"password":"9182"}');
    expect(unauthorized, 401);
    expect(delegate.exitPassword, '2468');

    // A display client is not allowed to set the screen's lock.
    final api =
        ScreenApi(baseUri: Uri.parse('http://127.0.0.1:${device.port}'));
    addTearDown(api.close);
    await api.pair(pin: '123456', client: 'display', name: 'برنامج العرض');
    final (forbidden, forbiddenBody) =
        await post('token-display', '{"password":"9182"}');
    expect(forbidden, 403);
    expect(forbiddenBody['error'], contains('برنامج المدير'));
    expect(delegate.exitPassword, '2468');

    // The manager changes it, and a short password is refused.
    await api.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');
    final (tooShort, _) = await post('token-manager', '{"password":"12"}');
    expect(tooShort, 400);
    final (ok, okBody) = await post('token-manager', '{"password":"9182"}');
    expect(ok, 200);
    expect(okBody['length'], 4);
    expect(delegate.exitPassword, '9182');
  });

  test('manager call rings and the secretary answer resumes playback',
      () async {
    final delegate = _FakeDelegate(device);
    final server =
        KayanScreenServer(delegate: delegate, port: device.port, pin: '123456');
    await server.start();
    addTearDown(server.stop);

    final api =
        ScreenApi(baseUri: Uri.parse('http://127.0.0.1:${device.port}'));
    addTearDown(api.close);
    await api.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');

    final events = <ScreenEvent>[];
    final sub = api.events().listen(events.add);
    addTearDown(sub.cancel);
    await Future<void>.delayed(const Duration(milliseconds: 300));

    final call = await api.ring(
      const CallRequest(callId: 'c-1', from: 'أ. أحمد القليتى', timeoutSec: 30),
    );
    expect(call.callId, 'c-1');

    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(
        events.any((event) => event.type == ScreenEvent.callRinging), isTrue);

    await api.answer('c-1', by: 'secretary');
    expect(delegate.answeredBy, 'secretary');
  });

  test('a manager that just sent something lights the screen without the socket',
      () async {
    final delegate = _FakeDelegate(device);
    final server = KayanScreenServer(
      delegate: delegate,
      port: device.port,
      pin: '123456',
      seenWindow: const Duration(milliseconds: 300),
      sweepEvery: const Duration(milliseconds: 50),
    );
    await server.start();
    addTearDown(server.stop);

    final api = ScreenApi(baseUri: Uri.parse('http://127.0.0.1:${device.port}'));
    addTearDown(api.close);
    final token =
        await api.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');
    expect(delegate.clients, 1, reason: 'اللي قاعد يقترن ده بنفسه متصل');

    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(delegate.clients, 0, reason: 'سكت، يبقى الضوء يطفي لوحده');

    // The manager program sends files and reads the status over plain HTTP and
    // only holds the event socket while its window is open, so the screen has
    // to count a request as "the manager is here" on its own.
    final client = HttpClient();
    addTearDown(client.close);
    final request =
        await client.get('127.0.0.1', device.port, '/api/v1/status');
    request.headers.set('Authorization', 'Bearer $token');
    final response = await request.close();
    await response.drain<void>();
    expect(response.statusCode, 200);
    expect(delegate.clients, 1, reason: 'المدير بيتكلم مع الشاشة، يبقى متصل');

    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(delegate.clients, 0, reason: 'سكت تاني، يبقى الضوء يطفي');
  });


  test('slots round trip and the old counts still become slots', () {
    final manifest = PlaylistManifest(
      playlistId: 'pl-slots',
      layout: const LayoutSpec(
        id: 'custom',
        arrangement: Arrangement.columns,
        slots: [
          SlotSpec(
            id: 'slot-1',
            kind: SlotKind.images,
            play: SlotMode.repeat,
            intervalMs: 4000,
            files: ['one.jpg'],
          ),
          SlotSpec(
            id: 'slot-2',
            kind: SlotKind.video,
            play: SlotMode.next,
            files: ['v1.mp4', 'v2.mp4'],
          ),
        ],
      ),
    );

    final back = PlaylistManifest.fromJson(
        jsonDecode(jsonEncode(manifest.toJson())) as Map<String, Object?>);
    final slots = back.effectiveSlots;
    expect(slots, hasLength(2));
    expect(slots.first.id, 'slot-1');
    expect(slots.first.play, SlotMode.repeat);
    expect(slots.first.fileAt(5), 'one.jpg',
        reason: 'جزء «يتكرر» بيفضل على أول ملف مهما عدّى الوقت');
    expect(slots.last.kind, SlotKind.video);
    expect(slots.last.fileAt(2), 'v1.mp4', reason: 'next بيلف على القائمة');
    expect(back.effectiveLayout.arrangement, Arrangement.columns);

    // An older client sends only the counts and the two pools.
    final legacy = PlaylistManifest.fromJson({
      'playlistId': 'pl-legacy',
      'mode': 'both',
      'layout': {'id': 'images_2_video', 'imageSlots': 2, 'videoSlots': 1},
      'images': [
        {'file': 'a.jpg', 'kind': 'image', 'durationMs': 3000},
        {'file': 'b.jpg', 'kind': 'image', 'durationMs': 3000},
        {'file': 'c.jpg', 'kind': 'image', 'durationMs': 3000},
      ],
      'videos': [
        {'file': 'v.mp4', 'kind': 'video'},
      ],
    });
    final converted = legacy.effectiveSlots;
    expect(converted, hasLength(3));
    expect(converted.first.kind, SlotKind.video);
    expect(converted[1].files, ['a.jpg', 'c.jpg']);
    expect(converted[2].files, ['b.jpg']);
    expect(converted[1].intervalMs, 3000);
  });

  test('الدوران: افتراضي 0، والقيم المسموحة 0/90/180/270 بس', () {
    PlaylistManifest withRotation(Object rotation) => PlaylistManifest.fromJson({
          'playlistId': 'pl-rot',
          'layout': {
            'id': 'custom',
            'slots': [
              {
                'id': 'slot-1',
                'kind': 'images',
                'files': ['a.jpg'],
                'rotation': rotation,
              },
            ],
          },
        });
    expect(
        PlaylistManifest.fromJson({
          'playlistId': 'pl-rot-default',
          'layout': {
            'id': 'custom',
            'slots': [
              {'id': 'slot-1', 'files': ['a.jpg']},
            ],
          },
        }).effectiveSlots.first.rotation,
        0);
    for (final value in [0, 90, 180, 270]) {
      expect(withRotation(value).effectiveSlots.first.rotation, value);
      expect(withRotation(value).slotProblems, isEmpty);
    }
    final bad = withRotation(45);
    expect(bad.slotProblems, isNotEmpty, reason: '45 مش من الأربعة');
    expect(bad.slotProblems.first.error, contains('الدوران'));
  });

  test('حجم خط التيكر: افتراضي 48، من 24 لـ120', () {
    expect(const TickerConfig().fontSize, 48);
    PlaylistManifest withSize(Object size) => PlaylistManifest.fromJson({
          'playlistId': 'pl-size',
          'ticker': {'enabled': true, 'text': 'عرض', 'tickerFontSize': size},
        });
    expect(withSize(10).ticker.fontSize, 24, reason: 'أصغر من 24 يبقى 24');
    expect(withSize(500).ticker.fontSize, 120, reason: 'أكبر من 120 يبقى 120');
    expect(withSize(72).ticker.fontSize, 72);
    final json = withSize(72).toJson()['ticker'] as Map<String, Object?>;
    expect(json['tickerFontSize'], 72);
    expect(json.containsKey('fontSize'), isFalse,
        reason: 'الاسم القديم مش بنبعته');
    final legacy = PlaylistManifest.fromJson({
      'playlistId': 'pl-size-old',
      'ticker': {'enabled': true, 'text': 'عرض', 'fontSize': 40},
    });
    expect(legacy.ticker.fontSize, 40, reason: 'المدير القديم لسه شغال');
  });

  test('أسماء التيكر الجديدة بتتقرا والقديمة لسه شغالة', () {
    final manifest = PlaylistManifest.fromJson({
      'playlistId': 'pl-names',
      'backgroundColor': '#102030',
      'shadow': false,
      'ticker': {
        'enabled': true,
        'text': 'عرض',
        'tickerBackgroundColor': '#112233',
        'tickerTextColor': '#AABBCC',
        'tickerBold': true,
      },
    });
    expect(manifest.backgroundColor, '#102030');
    expect(manifest.shadow, isFalse);
    expect(manifest.ticker.background, '#112233');
    expect(manifest.ticker.color, '#AABBCC');
    expect(manifest.ticker.bold, isTrue);
    final tickerJson = manifest.toJson()['ticker'] as Map<String, Object?>;
    expect(tickerJson.containsKey('color'), isFalse,
        reason: 'الاسم القديم اتشال من اللي بنبعته');
    expect(tickerJson['tickerTextColor'], '#AABBCC');
    expect(tickerJson['tickerBackgroundColor'], '#112233');
    expect(tickerJson['tickerBold'], isTrue);

    final legacy = PlaylistManifest.fromJson({
      'playlistId': 'pl-old',
      'ticker': {
        'enabled': true,
        'text': 'عرض',
        'background': '#010203',
        'color': '#040506',
      },
    });
    expect(legacy.ticker.background, '#010203');
    expect(legacy.ticker.color, '#040506');
    expect(legacy.ticker.bold, isFalse);
  });

  test('بلوك الرن بيتقرا ويرجع والقيم الغلط بتتقص', () {
    final manifest = PlaylistManifest.fromJson({
      'playlistId': 'pl-ring',
      'ring': {'enabled': false, 'volume': 150, 'seconds': 0},
    });
    expect(manifest.ring.enabled, isFalse);
    expect(manifest.ring.volume, 100, reason: 'فوق 100 بيتقص');
    expect(manifest.ring.seconds, 1, reason: 'أقل من ثانية يبقى ثانية');
    final back = PlaylistManifest.fromJson(
        jsonDecode(jsonEncode(manifest.toJson())) as Map<String, Object?>);
    expect(back.ring, manifest.ring, reason: 'بيرجع زي ما هو');
    expect(PlaylistManifest(playlistId: 'x').ring.enabled, isTrue,
        reason: 'الافتراضي مفعّل');
    expect(const RingConfig().volume, 80);
    expect(const RingConfig().seconds, 45);
  });

  test('الحالة بتبعت إعدادات الرن', () {
    const status = ScreenStatus(ring: RingConfig(volume: 55, seconds: 30));
    final back = ScreenStatus.fromJson(
        jsonDecode(jsonEncode(status.toJson())) as Map<String, Object?>);
    expect(back.ring.volume, 55);
    expect(back.ring.seconds, 30);
  });

  test('الحالة فيها سطر لكل جزء شغال', () {
    const status = ScreenStatus(
      nowPlaying: [
        SlotNowPlaying(
          slotId: 'slot-1',
          file: 'a.jpg',
          index: 1,
          count: 3,
          positionMs: 2500,
          startedAt: '2026-12-08T15:00:00.000Z',
        ),
        SlotNowPlaying(slotId: 'slot-2', file: 'v.mp4', count: 1),
      ],
    );
    final back = ScreenStatus.fromJson(
        jsonDecode(jsonEncode(status.toJson())) as Map<String, Object?>);
    expect(back.nowPlaying, hasLength(2));
    expect(back.nowPlaying.first.slotId, 'slot-1');
    expect(back.nowPlaying.first.index, 1, reason: 'التاني من تلاتة');
    expect(back.nowPlaying.first.positionMs, 2500);
    expect(back.nowPlaying.last.file, 'v.mp4');
    expect(ScreenStatus().nowPlaying, isEmpty,
        reason: 'شاشة من غير أجزاء بتبعت قايمة فاضية مش خطأ');
  });

  test('قايمة أجزاء فاضية مقبولة ومعناها شاشة انتظار', () {
    final manifest = PlaylistManifest.fromJson({
      'playlistId': 'pl-empty',
      'layout': {
        'id': 'custom',
        'slots': <Object?>[],
      },
    });
    expect(manifest.effectiveLayout.explicitSlots, isTrue,
        reason: 'العميل قال «مفيش أجزاء» بالقصد');
    expect(manifest.slotProblems, isEmpty, reason: 'مفيش خطأ، يبقى 200');
    expect(manifest.effectiveSlots, isEmpty,
        reason: 'الشاشة تستنى بدل ما ترجع للعدد القديم');
  });

  test('cover و contain الاتنين مقبولين، وأي قيمة تانية تبقى cover', () {
    PlaylistManifest withFit(String fit) => PlaylistManifest.fromJson({
          'playlistId': 'pl-fit',
          'layout': {
            'id': 'custom',
            'slots': [
              {
                'id': 'slot-1',
                'kind': 'images',
                'files': ['a.jpg'],
                'fit': fit,
              },
            ],
          },
        });
    expect(withFit('cover').effectiveSlots.first.fit, SlotFit.cover);
    expect(withFit('contain').effectiveSlots.first.fit, SlotFit.contain);
    expect(withFit('fill').effectiveSlots.first.fit, SlotFit.cover,
        reason: 'قيمة مش معروفة بترجع للأمان: تملأ الجزء');
    expect(withFit('contain').slotProblems, isEmpty);
  });

  test('fit على اللوحة بيتوزع على الأجزاء اللي مش محددة fit', () {
    PlaylistManifest withLayoutFit(String fit) => PlaylistManifest.fromJson({
          'playlistId': 'pl-layout-fit',
          'layout': {
            'id': 'images_2_video',
            'imageSlots': 2,
            'videoSlots': 1,
            'fit': fit,
          },
          'images': [
            {'file': 'a.jpg'},
            {'file': 'b.jpg'},
          ],
          'videos': [
            {'file': 'v.mp4'},
          ],
        });
    final contain = withLayoutFit('contain').effectiveSlots;
    expect(contain, isNotEmpty);
    expect(contain.every((slot) => slot.fit == SlotFit.contain), isTrue,
        reason: 'اللوحة اللي بتقول contain لازم كل أجزائها تبقى contain');
    final cover = withLayoutFit('cover').effectiveSlots;
    expect(cover.every((slot) => slot.fit == SlotFit.cover), isTrue);
    final round = PlaylistManifest.fromJson(
        jsonDecode(jsonEncode(withLayoutFit('contain').toJson()))
            as Map<String, Object?>);
    expect(round.effectiveSlots.first.fit, SlotFit.contain,
        reason: 'الـfit بيلف مع المانيفست ويرجع زي ما هو');
  });

  test('الجزء اللي مش بيحدد fit بياخد fit اللوحة، واللي بيحدد بيفضل على كلامه', () {
    final manifest = PlaylistManifest.fromJson({
      'playlistId': 'pl-fit-inherit',
      'layout': {
        'id': 'custom',
        'fit': 'contain',
        'slots': [
          {'id': 'slot-1', 'kind': 'images', 'files': ['a.jpg']},
          {'id': 'slot-2', 'kind': 'images', 'files': ['b.jpg'], 'fit': 'cover'},
        ],
      },
    });
    final slots = manifest.effectiveSlots;
    expect(slots.first.fit, SlotFit.contain,
        reason: 'مفيش fit على الجزء، فبياخد بتاع اللوحة');
    expect(slots.last.fit, SlotFit.cover,
        reason: 'الجزء اللي قال cover بيفضل cover');
  });

  test('اسم الـfit بيتقري بحروف كبيرة ومسافات', () {
    expect(SlotFit.fromWire('Contain'), SlotFit.contain);
    expect(SlotFit.fromWire(' CONTAIN '), SlotFit.contain);
    expect(SlotFit.fromWire('Cover'), SlotFit.cover);
    expect(SlotFit.fromWire(null), SlotFit.cover);
  });

  test('الدورة بقت على كل جزء لوحده: مفيش جمع مدد', () {
    final manifest = PlaylistManifest.fromJson({
      'playlistId': 'pl-cycle',
      'layout': {
        'id': 'custom',
        'arrangement': 'columns',
        'slots': [
          {'id': 'slot-1', 'kind': 'images', 'intervalMs': 5000, 'files': ['a.jpg']},
          {'id': 'slot-2', 'kind': 'video', 'files': ['v.mp4']},
        ],
      },
    });
    final slots = manifest.effectiveSlots;
    expect(slots, hasLength(2));
    expect(slots.first.intervalMs, 5000);
    expect(slots.last.kind, SlotKind.video,
        reason: 'الجزء التاني فيديو ومؤقته من الفيديو نفسه');
    expect(manifest.toJson().containsKey('totalMs'), isFalse,
        reason: 'مفيش حقل بيجمع مدد الأجزاء: كل جزء بيدور لوحده');
  });


  test('a bad layout is refused before anything is applied', () async {
    final delegate = _FakeDelegate(device);
    final server =
        KayanScreenServer(delegate: delegate, port: device.port, pin: '123456');
    await server.start();
    addTearDown(server.stop);

    final api = ScreenApi(baseUri: Uri.parse('http://127.0.0.1:${device.port}'));
    addTearDown(api.close);
    await api.pair(pin: '123456', client: 'manager', name: 'برنامج المدير');

    final client = HttpClient();
    addTearDown(client.close);
    Future<(int, Map<String, Object?>)> apply(
        Map<String, Object?> body) async {
      final request =
          await client.post('127.0.0.1', device.port, '/api/v1/apply');
      request.headers.set('Authorization', 'Bearer ${api.token}');
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      final decoded = text.isEmpty
          ? const <String, Object?>{}
          : jsonDecode(text) as Map<String, Object?>;
      return (response.statusCode, decoded);
    }

    Map<String, Object?> withSlots(List<Map<String, Object?>> slots,
            {String arrangement = 'columns', int revision = 1}) =>
        {
          'playlistId': 'pl-check',
          'revision': revision,
          'layout': {
            'arrangement': arrangement,
            'slots': slots,
          },
        };

    final seven = await apply(withSlots([
      for (var i = 1; i <= 7; i++)
        {'id': 'slot-$i', 'kind': 'images', 'files': <String>[]},
    ]));
    expect(seven.$1, 400);

    final singleTooMany = await apply(withSlots([
      {'id': 'slot-1', 'files': <String>[]},
      {'id': 'slot-2', 'files': <String>[]},
    ], arrangement: 'single'));
    expect(singleTooMany.$1, 400);

    final wrongKind = await apply(withSlots([
      {'id': 'slot-1', 'kind': 'video', 'files': ['photo.jpg']},
    ]));
    expect(wrongKind.$1, 400);
    expect(wrongKind.$2['error'], contains('photo.jpg'));

    final badInterval = await apply(withSlots([
      {'id': 'slot-1', 'kind': 'images', 'intervalMs': 0, 'files': ['a.jpg']},
    ]));
    expect(badInterval.$1, 400);

    final badName = await apply(withSlots([
      {'id': 'slot-1', 'files': ['../secret.jpg']},
    ]));
    expect(badName.$1, 400);

    final duplicateId = await apply(withSlots([
      {'id': 'same', 'files': <String>[]},
      {'id': 'same', 'files': <String>[]},
    ]));
    expect(duplicateId.$1, 400);

    expect(delegate.lastManifest, isNull,
        reason: 'ولا طلب غلط منهم المفروض يوصل للتطبيق');

    final ok = await apply(withSlots([
      {'id': 'slot-1', 'kind': 'images', 'files': ['a.jpg']},
    ], revision: 5));
    expect(ok.$1, 200);
    expect(delegate.lastManifest!.revision, 5);
    expect(delegate.lastManifest!.allItems.map((i) => i.file), contains('a.jpg'));

    // An empty list is a real choice: the call is accepted and the screen
    // waits with its logo and name instead of showing an error.
    final empty = await apply(withSlots(const [], revision: 6));
    expect(empty.$1, 200);
    final waiting = await api.status();
    expect(waiting.revision, 6, reason: 'التطبيق اتنفذ والشاشة لسه بترد');
    expect(delegate.lastManifest!.effectiveSlots, isEmpty,
        reason: 'الشاشة بتستنى بدل ما تعرض حاجة قديمة');

    final older = await apply(withSlots([
      {'id': 'slot-1', 'kind': 'images', 'files': ['b.jpg']},
    ], revision: 3));
    expect(older.$1, 409);
    expect(older.$2['error'], contains('مش أحدث'));
    expect(older.$2['revision'], 6, reason: 'الرد بيقول الـrevision الحالي');

    final same = await apply(withSlots([
      {'id': 'slot-1', 'kind': 'images', 'files': ['b.jpg']},
    ], revision: 6));
    expect(same.$1, 409, reason: 'نفس الرقم مش نسخة جديدة');
    expect(same.$2['revision'], 6);

    final newer = await apply(withSlots([
      {'id': 'slot-1', 'kind': 'images', 'files': ['b.jpg']},
    ], revision: 7));
    expect(newer.$1, 200, reason: 'الرقم الأكبر بيمشي');
  });

}
