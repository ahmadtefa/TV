import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

import '../build_info.dart';
import '../device_facts.dart';
import '../health_line.dart';
import 'call_log.dart';
import 'device_channel.dart';
import 'frame_stats.dart';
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
  RequestNote? _lastCommand;

  /// The device lines the video diagnosis prints: Android, ABI, CPU, memory.
  List<String> deviceLines = const [];
  String _bootError = '';
  bool _started = false;
  bool _ready = false;
  bool _kioskActive = false;

  String get pin => _pin;
  String get localIp => _localIp;
  CallRequest? get call => _call;
  Map<String, int> get clients => _clients;
  String get bootError => _bootError;
  bool get screenOn => _screenOn;

  /// True once the screen has read the flash drive and started serving.
  bool get started => _started;

  /// True once the saved settings are in memory, so the screen can be drawn.
  bool get ready => _ready;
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
      if (beacon.lastError.isNotEmpty)
        'آخر خطأ في الإرسال: ${beacon.lastError}',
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

  /// What the screen is really drawing, for the kiosk window.
  final FrameStats frames = FrameStats();

  Future<void> start() async {
    if (_started) return;
    _started = true;

    // The device lines the video diagnosis prints, read once at start.
    try {
      deviceLines = DeviceFacts.collect();
    } on Object {
      deviceLines = const ['الجهاز: مش معروف'];
    }

    // Reading the saved settings comes first and on its own: everything else
    // needs them, and a failure here is the one thing that leaves the screen
    // with nothing to show.
    try {
      _settings = await SettingsStore.load();
      _pin = _settings.pin;
    } on Object catch (error) {
      _bootError =
          '\u0645\u0634 \u0642\u0627\u062f\u0631 \u0623\u0642\u0631\u0623 \u0625\u0639\u062f\u0627\u062f\u0627\u062a \u0627\u0644\u0634\u0627\u0634\u0629: $error';
      _ready = true;
      notifyListeners();
      return;
    }

    media = MediaStore(_device);
    playback = PlaybackController(fileFor: media.fileFor);
    playback.addListener(_onPlaybackChanged);
    live = LiveService(onEnded: (reason) => _endLive(reason));
    live.addListener(_onPlaybackChanged);
    _ready = true;
    notifyListeners();

    // Nothing below is allowed to stop the screen from drawing. Each step that
    // can fail keeps its own note, and the last notifyListeners always runs so
    // the reception screen shows the pairing code even when a step broke.
    try {
      await _bringUp();
    } on Object catch (error) {
      if (_bootError.isEmpty) {
        _bootError =
            '\u0627\u0644\u0634\u0627\u0634\u0629 \u0628\u062f\u0623\u062a \u0646\u0627\u0642\u0635\u0629: $error';
      }
    }
    notifyListeners();
  }

  Future<void> _bringUp() async {
    try {
      await media.refresh();
    } on Object catch (error) {
      _bootError =
          '\u0645\u0634\u0643\u0644\u0629 \u0641\u064a \u0627\u0644\u0641\u0644\u0627\u0634\u0629: $error';
    }

    final saved = _settings.manifest;
    if (saved.playlistId.isNotEmpty) {
      try {
        await playback.applyManifest(saved);
      } on Object catch (error) {
        _bootError =
            '\u0645\u0634 \u0642\u0627\u062f\u0631 \u0623\u0634\u063a\u0644 \u0622\u062e\u0631 \u0639\u0631\u0636: $error';
      }
    }

    try {
      _localIp = await _findLocalIp();
    } on Object catch (error) {
      _bootError =
          '\u0645\u0634 \u0642\u0627\u062f\u0631 \u0623\u0639\u0631\u0641 \u0639\u0646\u0648\u0627\u0646 \u0627\u0644\u0634\u0627\u0634\u0629: $error';
    }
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
      _bootError =
          '\u0645\u0634 \u0642\u0627\u062f\u0631 \u0623\u0641\u062a\u062d \u0627\u0644\u0645\u0646\u0641\u0630 $kDefaultHttpPort: $error';
    }
    _server = server;
    server.onActivity = () {
      final note = server.lastCommand;
      if (note == null || identical(note, _lastCommand)) return;
      _lastCommand = note;
      notifyListeners();
    };

    try {
      _beacon = await KayanDiscovery.startBeacon(
        device: () => device,
        broadcastAddresses: () async {
          final fromAndroid = await _device.broadcasts();
          if (fromAndroid.isNotEmpty) return fromAndroid;
          return KayanDiscovery.guessBroadcasts();
        },
      );
    } on Object catch (error) {
      _bootError =
          '\u0645\u0634 \u0643\u0644\u0645\u0629 \u0641\u064a \u0627\u0644\u0625\u0634\u0627\u0631\u0629: $error';
    }

    frames.start();
    _statusTimer =
        Timer.periodic(const Duration(seconds: 2), (_) => _publishStatus());
    _usbTimer = Timer.periodic(const Duration(seconds: 15), (_) => _checkUsb());
    _powerTimer = Timer.periodic(
        const Duration(seconds: 30), (_) => _applyPowerSchedule());

    try {
      await _device.setScreenOn(true);
      await _device.setBrightness(_settings.brightness);
      await _device.enterKiosk();
      _kioskActive = true;
    } on Object catch (error) {
      if (_bootError.isEmpty) {
        _bootError =
            '\u0645\u0634 \u0642\u0627\u062f\u0631 \u0623\u0636\u0628\u0637 \u0634\u0627\u0634\u0629 \u0627\u0644\u062c\u0647\u0627\u0632: $error';
      }
    }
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

  /// Tells the manager program what the screen is doing, twice a minute.
  ///
  /// Deliberately no `notifyListeners()`: the screen does not change when this
  /// runs, and rebuilding the whole screen every two seconds dropped a frame
  /// in the middle of the ticker's movement on a slow box.
  Future<void> _publishStatus() async {
    _server?.broadcast(ScreenEvent(ScreenEvent.status, status.toJson()));
  }

  Future<void> _checkUsb() async {
    final wasPresent = media.usbPresent;
    final wasRoot = media.root;
    await media.refresh();
    if (wasPresent != media.usbPresent || wasRoot != media.root) {
      _server?.broadcast(ScreenEvent(ScreenEvent.usbChanged, status.toJson()));
      // The content moved between the flash drive and the screen's own storage:
      // play the same show from wherever it lives now, so a part whose file is
      // not there says so instead of showing the old picture for ever.
      if (media.root != null && _settings.manifest.playlistId.isNotEmpty) {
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
    final shouldBeOn =
        ClockTime.now().isWithin(schedule.onTime, schedule.offTime);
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
    final log = CallLog(id: request.callId, from: request.from);
    _lastCall = log;
    await runCallSteps(
      log: log,
      // The overlay first: a pause or a bell that fails must not hide it.
      showOverlay: () {
        notifyListeners();
        try {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            log.overlayDrawn = true;
            notifyListeners();
          });
          WidgetsBinding.instance.scheduleFrame();
        } on Object {
          // No binding (a test): the request itself is what is recorded.
        }
      },
      pause: playback.suspend,
      ring: () => bell.start(
        playback.manifest.ring,
        callTimeoutSec: request.timeoutSec,
      ),
    );
    _callTimeout = Timer(Duration(seconds: request.timeoutSec), () {
      unawaited(endCall(answeredBy: 'timeout'));
    });
    notifyListeners();
    return request;
  }

  CallLog? _lastCall;

  /// The last manager call and how it went, one line for the diagnostics
  /// panel. Empty until the first call arrives.
  String get callLine => _lastCall?.line ?? '';

  /// An answer from the manager ends whatever is ringing, even when the id it
  /// names is not the one on the screen. A call left ringing under a 200 in the
  /// manager's log is the worst answer there is; the id it ended goes back in
  /// the reply so a manager holding a stale id can see the difference.
  @override
  Future<String?> answerCall(String callId, String by) =>
      _endRinging(answeredBy: by, askedFor: callId);

  @override
  Future<String?> cancelCall(String callId) =>
      _endRinging(answeredBy: 'cancelled', askedFor: callId);

  /// Ends the call and lets playback continue by itself.
  Future<void> endCall({required String answeredBy}) async {
    await _endRinging(answeredBy: answeredBy);
  }

  /// Clears the overlay first, then stops the bell and starts the picture
  /// again: whatever either of those does, the call is off the screen.
  Future<String?> _endRinging({
    required String answeredBy,
    String askedFor = '',
  }) async {
    _callTimeout?.cancel();
    _callTimeout = null;
    final finished = _call;
    if (finished == null) return null;
    _call = null;
    notifyListeners();
    if (askedFor.isNotEmpty && askedFor != finished.callId) {
      debugPrint('call $askedFor ended the ringing call ${finished.callId}');
    }
    try {
      await bell.stop();
    } on Object {
      // A bell that fails to stop must not keep the call on the screen.
    }
    try {
      await playback.resume();
    } on Object {
      // Same for the player.
    }
    _server?.broadcast(
      ScreenEvent(ScreenEvent.callEnded, {
        'callId': finished.callId,
        'answeredBy': answeredBy,
      }),
    );
    notifyListeners();
    return finished.callId;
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
    // A replaced picture keeps its file name, and Flutter keeps a decoded
    // picture in memory keyed by that path, so the screen would go on showing
    // the old picture. Drop both the old and the new names before the new
    // playlist goes up.
    await _forgetPictures({
      for (final item in [
        ..._settings.manifest.allItems,
        ...withRevision.allItems,
      ])
        item.file,
    });
    await _settings.saveManifest(withRevision);
    await playback.applyManifest(withRevision);
    notifyListeners();
    return result;
  }

  /// Drops the decoded copies of these files so the next build reads them from
  /// the flash drive again.
  Future<void> _forgetPictures(Set<String> names) async {
    for (final name in names) {
      if (name.isEmpty) continue;
      await FileImage(media.fileFor(name)).evict();
    }
  }

  /// The screen's numbers, for the manager program.
  @override
  Map<String, Object?> diagnostics() => {
        'frames': frames.line,
        'fps': double.parse(frames.fps.toStringAsFixed(1)),
        'jankyFrames': frames.janky,
        'worstFrameMs': double.parse(frames.worstMs.toStringAsFixed(1)),
        'memoryMb': frames.memoryMb,
        'storage': media.diagnostics,
        'contentPath': media.root ?? '',
        'usbPresent': media.usbPresent,
        'storageMode': media.storageMode.wire,
        'storageReason': media.storageReason,
        'storageNote': media.storageNote,
        'freeBytes': media.freeBytes,
        'totalBytes': media.totalBytes,
        'nowTitle': status.nowTitle,
        'lastCall': _lastCall?.toJson(),
        'brokenFiles': [
          for (final entry in playback.brokenReasons.entries)
            {'file': entry.key, 'error': entry.value}
        ],
        'nowPlaying': [
          for (final slot in playback.slots) slot.nowPlaying().toJson()
        ],
      };

  bool _diagnosticsOpen = false;
  Timer? _diagnosticsTimer;

  /// True while the diagnostics panel is on the screen.
  bool get diagnosticsOpen => _diagnosticsOpen;

  /// Shows the diagnostics panel on the screen for [seconds], then closes it.
  @override
  void showDiagnostics(int seconds) {
    _diagnosticsOpen = true;
    _diagnosticsTimer?.cancel();
    _diagnosticsTimer = Timer(Duration(seconds: seconds), () {
      _diagnosticsOpen = false;
      notifyListeners();
    });
    notifyListeners();
  }

  @override
  Future<String> unpair() async {
    await _settings.clearTokens();
    _pin = await _settings.resetPin();
    _server?.pin = _pin;
    notifyListeners();
    return _pin;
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

  /// The newest request the manager sent that asked the screen to do
  /// something, or that the screen refused. What the status line on the screen
  /// shows, so a call that never arrived is visible as an old time.
  RequestNote? get lastCommand => _lastCommand;

  /// The last commands, newest first, for the diagnostics panel.
  List<String> get recentCommands {
    final server = _server;
    if (server == null) return const [];
    final lines = <String>[];
    for (final note in server.recent.reversed) {
      if (!note.isCommand) continue;
      final why = note.error.isEmpty ? '' : ' ${note.error}';
      lines.add('${clockOf(note.at)} ${note.method} ${note.path} '
          '(${note.status})$why');
      if (lines.length == 8) break;
    }
    return lines;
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
        version: '0.1.0+$kBuildNumber',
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
        storageMode: media.storageMode,
        storageReason: media.storageReason,
        storageNote: media.storageNote,
        playing: !playback.suspended &&
            (playback.images.isNotEmpty || playback.videos.isNotEmpty),
        paused: playback.suspended,
        nowTitle: playback.nowTitle,
        nowKind: playback.nowKind,
        nextTitle: playback.nextTitle,
        progress: playback.progress,
        nowPlaying: playback.nowPlaying(),
        callId: _call?.callId,
        muteVideo: playback.manifest.muteVideo,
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
    frames.stop();
    _diagnosticsTimer?.cancel();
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
