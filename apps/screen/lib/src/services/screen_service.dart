import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

import 'device_channel.dart';
import 'live_service.dart';
import 'media_store.dart';
import 'playback.dart';
import 'ring_service.dart';
import 'settings_store.dart';

/// Owns everything that runs on the reception screen: the HTTP server, the
/// discovery beacon, the playback engine, the call overlay and the schedules.
class ScreenService extends ChangeNotifier implements ScreenServerDelegate {
  ScreenService();

  final DeviceChannel _device = DeviceChannel();
  late final SettingsStore _settings;
  late final MediaStore media;
  late final PlaybackController playback;
  late final LiveService live;

  KayanScreenServer? _server;
  DiscoveryBeacon? _beacon;
  Timer? _statusTimer;
  Timer? _powerTimer;
  Timer? _callTimeout;
  Timer? _usbTimer;
  CallRequest? _call;
  String _pin = '';
  String _localIp = '';
  bool _screenOn = true;
  Map<String, int> _clients = const {};
  String _bootError = '';
  bool _started = false;
  bool _kioskActive = false;

  String get pin => _pin;
  String get localIp => _localIp;
  CallRequest? get call => _call;
  Map<String, int> get clients => _clients;
  String get bootError => _bootError;
  bool get screenOn => _screenOn;

  /// True once the screen has read the flash drive and started serving.
  bool get started => _started;
  String get deviceName => _settings.deviceName;
  String get exitPassword => _settings.exitPassword;

  /// True once any office program has paired with this screen.
  bool get hasPairing => _settings.tokens.isNotEmpty;

  /// The company name and logo shown on the screen.
  @override
  BrandConfig get brand => _settings.brand;

  /// Header on or off.
  @override
  DisplayConfig get display => _settings.display;

  /// The logo file on the flash drive, when the manager sent one.
  File? get brandLogo => media.brandLogo(brand.logoFile);

  DiscoveryBeacon? get beacon => _beacon;

  /// One status-bar line proving the screen is sending its discovery signal,
  /// with its own address and the time of the last signal. Without this a
  /// silent beacon looks exactly like a network problem.
  String get beaconLine {
    final beacon = _beacon;
    if (beacon == null) return 'مش ببعت إشارة على $kDefaultDiscoveryPort';
    final at = beacon.lastAnnounceAt;
    return 'ببعت إشارة على $kDefaultDiscoveryPort · '
        '${_localIp.isEmpty ? '—' : _localIp} · '
        '${beacon.announceCount} إشارة · '
        'آخر واحدة ${_clock(at)}';
  }

  /// The network half of the diagnostics panel behind the kiosk window: where
  /// the signals go, how many went out, and whether any search request from a
  /// manager program arrived.
  List<String> get beaconLog {
    final beacon = _beacon;
    if (beacon == null) {
      return ['مفيش إشارة بتتبعت على $kDefaultDiscoveryPort.'];
    }
    final probeAt = beacon.lastProbeAt;
    return [
      'ببعت إشارة على $kDefaultDiscoveryPort إلى: ${beacon.targets.join(' , ')}',
      'عدد الإشارات: ${beacon.announceCount} — آخر واحدة ${_clock(beacon.lastAnnounceAt)}',
      'عنوان الشاشة: ${_localIp.isEmpty ? '—' : _localIp}:$kDefaultHttpPort',
      if (probeAt == null)
        'وصل طلبات بحث من برنامج المدير: 0'
      else
        'وصل طلبات بحث: ${beacon.probeCount} — آخر واحد من '
            '${beacon.lastProbeFrom} في ${_clock(probeAt)}',
      if (beacon.lastError.isNotEmpty) 'آخر خطأ في الإرسال: ${beacon.lastError}',
    ];
  }

  static String _clock(DateTime? at) {
    if (at == null) return '—';
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(at.hour)}:${two(at.minute)}:${two(at.second)}';
  }

  bool get displayConnected => (_clients['display'] ?? 0) > 0;
  bool get managerConnected => (_clients['manager'] ?? 0) > 0;

  /// The bell behind a manager call.
  late final RingService bell = RingService(_device.invoke);

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _settings = await SettingsStore.load();
    _pin = _settings.pin;
    media = MediaStore(_device);
    playback = PlaybackController(fileFor: media.fileFor);
    playback.addListener(_onPlaybackChanged);
    live = LiveService(onEnded: (reason) => _endLive(reason));
    live.addListener(_onPlaybackChanged);

    try {
      await media.refresh();
    } on Object catch (error) {
      _bootError = 'مشكلة في الفلاشة: $error';
    }

    final saved = _settings.manifest;
    if (saved.playlistId.isNotEmpty) {
      try {
        await playback.applyManifest(saved);
      } on Object catch (error) {
        _bootError = 'مش قادر أشغل آخر عرض: $error';
      }
    }

    _localIp = await _findLocalIp();
    final server = KayanScreenServer(
      delegate: this,
      port: kDefaultHttpPort,
      pin: _pin,
    );
    for (final token in _settings.tokens) {
      server.rememberToken(token);
    }
    try {
      await server.start();
    } on Object catch (error) {
      _bootError = 'مش قادر أفتح المنفذ $kDefaultHttpPort: $error';
    }
    _server = server;

    _beacon = await KayanDiscovery.startBeacon(
      device: () => device,
      broadcastAddresses: () async {
        final fromAndroid = await _device.broadcasts();
        if (fromAndroid.isNotEmpty) return fromAndroid;
        return KayanDiscovery.guessBroadcasts();
      },
    );

    _statusTimer = Timer.periodic(const Duration(seconds: 2), (_) => _publishStatus());
    _usbTimer = Timer.periodic(const Duration(seconds: 15), (_) => _checkUsb());
    _powerTimer = Timer.periodic(const Duration(seconds: 30), (_) => _applyPowerSchedule());

    await _device.setScreenOn(true);
    await _device.setBrightness(_settings.brightness);
    await _device.enterKiosk();
    _kioskActive = true;

    notifyListeners();
  }

  Future<String> _findLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        includeLinkLocal: false,
        type: InternetAddressType.IPv4,
      );
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (!address.isLoopback) return address.address;
        }
      }
    } on SocketException {
      // No network yet.
    }
    return '127.0.0.1';
  }

  void _onPlaybackChanged() => notifyListeners();

  Future<void> _publishStatus() async {
    _server?.broadcast(ScreenEvent(ScreenEvent.status, status.toJson()));
    notifyListeners();
  }

  Future<void> _checkUsb() async {
    final wasPresent = media.usbPresent;
    await media.refresh();
    if (wasPresent != media.usbPresent) {
      _server?.broadcast(ScreenEvent(ScreenEvent.usbChanged, status.toJson()));
      if (media.usbPresent && _settings.manifest.playlistId.isNotEmpty) {
        try {
          await playback.applyManifest(_settings.manifest);
        } on Object catch (_) {
          // The files may not be back yet; the next push fixes it.
        }
      }
      notifyListeners();
    }
  }

  Future<void> _applyPowerSchedule() async {
    final schedule = playback.manifest.power;
    if (!schedule.enabled) {
      if (!_screenOn) {
        _screenOn = true;
        await _device.setScreenOn(true);
        notifyListeners();
      }
      return;
    }
    final shouldBeOn = ClockTime.now().isWithin(schedule.onTime, schedule.offTime);
    if (shouldBeOn != _screenOn) {
      _screenOn = shouldBeOn;
      await _device.setScreenOn(shouldBeOn);
      notifyListeners();
    }
  }

  /// A manager pressed the bell.
  @override
  Future<CallRequest> ring(CallRequest request) async {
    _callTimeout?.cancel();
    _call = request;
    await playback.suspend();
    await bell.start(
      playback.manifest.ring,
      callTimeoutSec: request.timeoutSec,
    );
    _callTimeout = Timer(Duration(seconds: request.timeoutSec), () {
      unawaited(endCall(answeredBy: 'timeout'));
    });
    notifyListeners();
    return request;
  }

  @override
  Future<void> answerCall(String callId, String by) async {
    if (_call?.callId != callId) return;
    await endCall(answeredBy: by);
  }

  @override
  Future<void> cancelCall(String callId) async {
    if (_call?.callId != callId) return;
    await endCall(answeredBy: 'cancelled');
  }

  /// Ends the call and lets playback continue by itself.
  Future<void> endCall({required String answeredBy}) async {
    _callTimeout?.cancel();
    _callTimeout = null;
    final finished = _call;
    _call = null;
    await bell.stop();
    await playback.resume();
    _server?.broadcast(
      ScreenEvent(ScreenEvent.callEnded, {
        'callId': finished?.callId ?? '',
        'answeredBy': answeredBy,
      }),
    );
    notifyListeners();
  }

  /// The secretary answers from the screen itself.
  Future<void> answerHere() async {
    if (_call == null) return;
    await endCall(answeredBy: 'screen');
  }

  @override
  @override
  Future<void> setDisplay(DisplayConfig display) async {
    await _settings.saveDisplay(display);
    notifyListeners();
  }

  @override
  Future<void> setBrand(BrandConfig brand) async {
    await _settings.saveBrand(brand);
    notifyListeners();
  }

  @override
  Future<void> saveBrandLogo(String name, Stream<List<int>> data) async {
    await media.saveBrandLogo(name, data);
    notifyListeners();
  }

  @override
  Future<void> setTicker(TickerConfig ticker) async {
    final manifest = playback.manifest.copyWith(ticker: ticker);
    await playback.applyManifest(manifest);
    await _settings.saveManifest(manifest);
    notifyListeners();
  }

  /// The manager started mirroring its screen or one of its windows.
  @override
  Future<LiveAnswer> startLive(LiveRequest request) async {
    await playback.suspend();
    final answer = await live.start(request);
    if (!answer.accepted) {
      await playback.resume();
    }
    notifyListeners();
    return answer;
  }

  @override
  Future<void> stopLive() async {
    await _endLive('');
  }

  Future<void> _endLive(String reason) async {
    await live.stop(reason: '');
    await playback.resume();
    if (reason.isNotEmpty) {
      _bootError = reason;
    }
    notifyListeners();
  }

  @override
  Future<bool> exitKiosk() async {
    if (!_kioskActive) return false;
    await _device.exitKiosk();
    _kioskActive = false;
    _bootError = 'الشاشة خرجت من الكشك بأمر من برنامج المدير';
    notifyListeners();
    return true;
  }

  @override
  Future<void> setMode(PlayMode mode) async {
    final manifest = playback.manifest.copyWith(mode: mode);
    await playback.applyManifest(manifest);
    await _settings.saveManifest(manifest);
    notifyListeners();
  }

  /// Sets the panel brightness from the manager's display tab and keeps it, so
  /// the screen comes back at the same brightness after a power cut.
  @override
  Future<void> setBrightness(int percent) async {
    final value = clampBrightness(percent);
    await _settings.setBrightness(value);
    await _device.setBrightness(value);
    _publishStatus();
    notifyListeners();
  }

  /// The playlist the screen is playing now, for the manager's display tab.
  @override
  PlaylistManifest? get savedPlaylist => _settings.manifest;

  /// Every file on the flash drive with its size, so the manager can see what
  /// the screen really holds before sending anything new.
  @override
  Future<List<MediaFileInfo>> listMedia() async {
    final dir = media.mediaDir;
    if (dir == null || !await dir.exists()) return const [];
    final kinds = <String, MediaKind>{
      for (final item in _settings.manifest.allItems) item.file: item.kind,
    };
    final files = <MediaFileInfo>[];
    await for (final entity in dir.list()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      try {
        final stat = await entity.stat();
        files.add(MediaFileInfo(
          file: name,
          bytes: stat.size,
          kind: kinds[name] ?? _kindFromName(name),
        ));
      } on FileSystemException {
        // A file that vanished mid-listing is simply not there any more.
      }
    }
    files.sort((a, b) => a.file.compareTo(b.file));
    return files;
  }

  MediaKind _kindFromName(String name) {
    final lower = name.toLowerCase();
    const videoEndings = ['.mp4', '.mov', '.m4v', '.mkv', '.webm', '.avi'];
    return videoEndings.any(lower.endsWith) ? MediaKind.video : MediaKind.image;
  }

  @override
  Future<void> receiveUpload(String file, Stream<List<int>> data) async {
    await media.saveUpload(file, data);
    notifyListeners();
  }

  @override
  Future<PushResult> applyManifest(PlaylistManifest manifest) async {
    final revision = manifest.revision > _settings.revision
        ? manifest.revision
        : _settings.revision + 1;
    final withRevision = manifest.copyWith(revision: revision);
    final result = await media.apply(withRevision);
    await _settings.saveManifest(withRevision);
    await playback.applyManifest(withRevision);
    notifyListeners();
    return result;
  }

  @override
  Future<String?> pair({
    required String pin,
    required String client,
    required String name,
  }) async {
    if (pin != _pin) return null;
    final token = '$client-${DateTime.now().microsecondsSinceEpoch}';
    await _settings.addToken(token);
    notifyListeners();
    return token;
  }

  @override
  void clientConnectionChanged(Map<String, int> connected) {
    _clients = connected;
    notifyListeners();
  }

  @override
  KayanDevice get device => KayanDevice(
        id: _settings.deviceId,
        name: _settings.deviceName,
        role: 'screen',
        protocol: kProtocolVersion,
        version: '0.1.0',
        ip: _localIp.isEmpty ? '127.0.0.1' : _localIp,
        port: kDefaultHttpPort,
        model: Platform.isAndroid ? 'android' : Platform.operatingSystem,
      );

  @override
  ScreenStatus get status => ScreenStatus(
        mode: playback.manifest.mode,
        usbPresent: media.usbPresent,
        usbFreeBytes: media.freeBytes,
        usbTotalBytes: media.totalBytes,
        playing:
            !playback.suspended && (playback.images.isNotEmpty || playback.videos.isNotEmpty),
        paused: playback.suspended,
        nowTitle: playback.nowTitle,
        nowKind: playback.nowKind,
        nextTitle: playback.nextTitle,
        progress: playback.progress,
        nowPlaying: playback.nowPlaying(),
        callId: _call?.callId,
        revision: _settings.revision,
        ticker: playback.manifest.ticker,
        liveTitle: live.title,
        liveFrom: live.from,
        brightness: _settings.brightness,
        error: media.error.isNotEmpty ? media.error : playback.error,
      );

  Future<String> resetPin() async {
    _pin = await _settings.resetPin();
    _server?.pin = _pin;
    notifyListeners();
    return _pin;
  }

  Future<void> setDeviceName(String name) async {
    await _settings.setDeviceName(name);
    notifyListeners();
  }

  @override
  Future<void> setExitPassword(String value) async {
    await _settings.setExitPassword(value.trim());
    notifyListeners();
  }

  Future<void> leaveKiosk() => _device.exitKiosk();

  @override
  void dispose() {
    _statusTimer?.cancel();
    _powerTimer?.cancel();
    _usbTimer?.cancel();
    _callTimeout?.cancel();
    _beacon?.stop();
    final server = _server;
    if (server != null) unawaited(server.stop());
    playback.removeListener(_onPlaybackChanged);
    playback.dispose();
    live.removeListener(_onPlaybackChanged);
    live.dispose();
    media.dispose();
    super.dispose();
  }
}

/// Tiny clock helper so `HH:mm` strings can be compared without pulling in
/// material's TimeOfDay.
class ClockTime {
  const ClockTime(this.hour, this.minute);

  final int hour;
  final int minute;

  static ClockTime now() {
    final now = DateTime.now();
    return ClockTime(now.hour, now.minute);
  }

  static ClockTime parse(String value) {
    final parts = value.split(':');
    return ClockTime(
      int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 0,
      int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0,
    );
  }

  int get minutes => hour * 60 + minute;

  /// True when the clock is inside `[on, off)`, handling a window that runs
  /// past midnight.
  bool isWithin(String on, String off) {
    final start = parse(on).minutes;
    final end = parse(off).minutes;
    final current = minutes;
    if (start == end) return true;
    if (start < end) return current >= start && current < end;
    return current >= start || current < end;
  }
}
