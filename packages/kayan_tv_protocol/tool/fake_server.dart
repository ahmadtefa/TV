import 'dart:io';

import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

/// A screen that answers the protocol without any Android device, so
/// `tools/verify_screen.sh` can be exercised against localhost.
class Fake implements ScreenServerDelegate {
  bool inKiosk = true;
  int brightness = kDefaultBrightness;
  StorageMode storageMode = StorageMode.flash;
  PlaylistManifest? stored;

  @override
  Future<void> setBrightness(int percent) async {
    brightness = clampBrightness(percent);
  }

  @override
  PlaylistManifest? get savedPlaylist => stored;

  @override
  Future<List<MediaFileInfo>> listMedia() async => const [
        MediaFileInfo(file: 'sample.jpg', bytes: 204800),
        MediaFileInfo(file: 'sample.mp4', bytes: 5242880, kind: MediaKind.video),
      ];

  @override
  KayanDevice get device => const KayanDevice(
      id: 'fake-1', name: kDefaultScreenName, ip: '127.0.0.1', port: 47800);

  @override
  ScreenStatus get status => ScreenStatus(
      mode: PlayMode.images,
      usbPresent: storageMode == StorageMode.flash,
      usbFreeBytes: storageMode == StorageMode.none ? 0 : 8000000000,
      usbTotalBytes: storageMode == StorageMode.none ? 0 : 16000000000,
      storageMode: storageMode,
      playing: true,
      nowTitle: 'اختبار',
      revision: 1,
      brightness: brightness);

  String pin = '123456';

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
    pin = '654321';
    return pin;
  }

  @override
  Future<String?> pair({
    required String pin,
    required String client,
    required String name,
  }) async =>
      pin == this.pin
          ? '$client-${DateTime.now().microsecondsSinceEpoch}'
          : null;

  @override
  Future<void> receiveUpload(String file, Stream<List<int>> data) async {
    await data.drain<void>();
  }

  @override
  Future<PushResult> applyManifest(PlaylistManifest manifest) async {
    stored = manifest;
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
  Future<LiveAnswer> startLive(LiveRequest request) async =>
      LiveAnswer(sessionId: request.sessionId);

  @override
  Future<void> stopLive() async {}

  @override
  Future<bool> exitKiosk() async {
    if (!inKiosk) return false;
    inKiosk = false;
    return true;
  }

  @override
  void clientConnectionChanged(Map<String, int> connectedClients) {}
}

Future<void> main(List<String> args) async {
  final server = KayanScreenServer(delegate: Fake(), port: 47800, pin: '123456');
  await server.start();
  stdout.writeln('fake screen on 47800');
  await Future<void>.delayed(const Duration(seconds: 90));
  await server.stop();
  exit(0);
}
