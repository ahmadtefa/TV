import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'models.dart';

/// A file the screen will not take, with the reason named. [code] is one of
/// `codec`, `tenBit`, `size`, `container`, `unreadable`.
class MediaRejected implements Exception {
  const MediaRejected({
    required this.file,
    required this.code,
    required this.reason,
    required this.fix,
  });

  final String file;
  final String code;
  final String reason;
  final String fix;

  Map<String, Object?> toJson() => {
        'ok': false,
        'error': reason,
        'code': code,
        'file': file,
        'fix': fix,
      };

  @override
  String toString() => reason;
}

/// What the screen app must provide to the server.
abstract class ScreenServerDelegate {
  KayanDevice get device;

  ScreenStatus get status;

  /// Checks the PIN and returns a token to remember, or null when wrong.
  Future<String?> pair({
    required String pin,
    required String client,
    required String name,
  });

  /// Forgets every paired program and gives the screen a fresh PIN, so the
  /// code shows on the screen again. Returns the new PIN.
  Future<String> unpair();

  /// The screen's own numbers: frames a second, dropped frames, memory and
  /// where the content is stored. Read by the manager so a slow screen can be
  /// measured from the laptop without touching the television.
  Map<String, Object?> diagnostics();

  /// Shows the diagnostics panel on the screen itself for [seconds].
  void showDiagnostics(int seconds);

  /// Stores one uploaded file on the flash drive.
  Future<void> receiveUpload(String file, Stream<List<int>> data);

  /// Applies a manifest and returns what actually landed on the screen.
  Future<PushResult> applyManifest(PlaylistManifest manifest);

  Future<CallRequest> ring(CallRequest request);

  /// Ends the ringing call and returns the id it ended, or null when nothing
  /// was ringing. The id goes back in the answer so a manager whose own id is
  /// stale can see which call the screen cleared.
  Future<String?> answerCall(String callId, String by);

  Future<String?> cancelCall(String callId);

  Future<void> setTicker(TickerConfig ticker);

  /// Sets the password that leaves kiosk mode from the screen itself.
  Future<void> setExitPassword(String password);

  /// Header on or off.
  DisplayConfig get display;
  Future<void> setDisplay(DisplayConfig display);

  /// The company name and logo the screen shows.
  BrandConfig get brand;
  Future<void> setBrand(BrandConfig brand);

  /// Stores a logo image the manager sent, under the name it is referenced by.
  Future<void> saveBrandLogo(String name, Stream<List<int>> data);

  Future<void> setMode(PlayMode mode);

  /// Sets the panel brightness; the screen keeps it across a power cut.
  Future<void> setBrightness(int percent);

  /// Starts a live mirror: the screen answers the manager's WebRTC offer.
  Future<LiveAnswer> startLive(LiveRequest request);

  /// Ends the live mirror and goes back to the normal playlist.
  Future<void> stopLive();

  /// Leaves kiosk mode. Only the manager app may ask for this, after it has
  /// checked its own password; the screen obeys without asking. Returns false
  /// when the screen was not in kiosk mode.
  Future<bool> exitKiosk();

  /// The playlist the screen is playing now, so the manager's display tab can
  /// open on it instead of a blank page. Null when nothing is stored yet.
  PlaylistManifest? get savedPlaylist => null;

  /// Every file on the flash drive, with its size.
  Future<List<MediaFileInfo>> listMedia() async => const [];

  /// Clients connected or dropped, by kind ('display', 'manager', ...). Drives
  /// the "متصل ببرنامج العرض" and "متصل ببرنامج المدير" lights.
  void clientConnectionChanged(Map<String, int> connectedClients);
}

/// One request the screen answered, kept so the screen can show on its own
/// face what reached it and how it went.
class RequestNote {
  const RequestNote({
    required this.at,
    required this.method,
    required this.path,
    required this.status,
    this.error = '',
  });

  final DateTime at;
  final String method;
  final String path;
  final int status;

  /// The refusal text the screen sent back, whole, empty when it said yes.
  final String error;

  /// 101 is the WebSocket upgrade: the manager opened its window, which is
  /// not a request to do anything.
  bool get ok => status == 101 || (status >= 200 && status < 400);

  /// A request that asks the screen to do something: anything but a plain
  /// read, plus a refused read (a wrong token on a status poll is worth a
  /// line).
  bool get isCommand => method != 'GET' || !ok;
}

/// HTTP + WebSocket server hosted by the reception screen.
class KayanScreenServer {
  KayanScreenServer({
    required this.delegate,
    this.port = kDefaultHttpPort,
    this.pin = '',
    this.seenWindow = const Duration(minutes: 2),
    this.sweepEvery = const Duration(seconds: 5),
  });

  final ScreenServerDelegate delegate;
  final int port;

  /// PIN shown on the screen for pairing. Empty disables pairing.
  String pin;

  /// How long a client still counts as connected after its last authenticated
  /// request. The manager program sends files and reads the status over plain
  /// HTTP and only holds the event socket while its window is open, so a light
  /// that waited for a socket would say "not connected" while the screen is
  /// busy receiving a show from that same manager.
  ///
  /// Two minutes, not thirty seconds: a manager that sends one command and then
  /// sits quiet is still there, and a screen in a shop that turned its own line
  /// red a few seconds after a command that worked reads as a fault. The light
  /// goes out on its own after two full minutes with no word at all.
  final Duration seenWindow;

  /// How often expired clients are dropped and the lights are told.
  final Duration sweepEvery;

  /// The last requests, newest last, for the screen's own status line.
  final List<RequestNote> recent = [];

  /// Called after every recorded request.
  void Function()? onActivity;

  /// The newest request that asked for something or was refused.
  RequestNote? get lastCommand {
    for (var i = recent.length - 1; i >= 0; i--) {
      if (recent[i].isCommand) return recent[i];
    }
    return null;
  }

  void _record(HttpRequest request, int status, String error) {
    recent.add(RequestNote(
      at: DateTime.now(),
      method: request.method,
      path: request.uri.path,
      status: status,
      error: error,
    ));
    if (recent.length > 30) recent.removeAt(0);
    try {
      onActivity?.call();
    } on Object {
      // A listener that throws must not break the answer.
    }
  }

  HttpServer? _server;
  final Set<WebSocket> _sockets = {};
  final Set<String> _tokens = {};
  final Map<String, String> _tokenKinds = {};
  final Map<WebSocket, String> _socketKinds = {};
  final Map<String, DateTime> _lastSeen = {};
  Map<String, int> _reported = {};
  Timer? _sweep;

  int get connectedClients => _sockets.length;

  bool get isRunning => _server != null;

  Future<void> start() async {
    if (_server != null) return;
    final server = await HttpServer.bind(
      InternetAddress.anyIPv4,
      port,
      shared: true,
    );
    _server = server;
    server.listen(_handle, onError: (_) {});
    _sweep = Timer.periodic(sweepEvery, (_) => _dropExpiredClients());
  }

  Future<void> stop() async {
    _sweep?.cancel();
    _sweep = null;
    _lastSeen.clear();
    for (final socket in _sockets.toList()) {
      await socket.close();
    }
    _sockets.clear();
    await _server?.close(force: true);
    _server = null;
  }

  /// Adds a token restored from storage at startup.
  ///
  /// The kind is read from the token itself (`manager-…`, `display-…`), so a
  /// screen that restarts keeps telling the manager apart from the display.
  void rememberToken(String token) {
    if (token.isEmpty) return;
    _tokens.add(token);
    _tokenKinds[token] = _kindFromToken(token);
  }

  /// Sends an event to every connected client.
  void broadcast(ScreenEvent event) {
    final payload = event.encode();
    for (final socket in _sockets.toList()) {
      try {
        socket.add(payload);
      } on StateError {
        _sockets.remove(socket);
      }
    }
  }

  Future<void> _handle(HttpRequest request) async {
    request.response.headers.set('cache-control', 'no-store');
    try {
      final path = request.uri.path;
      if (path == '/ws') {
        await _handleWebSocket(request);
        return;
      }
      if (request.method == 'GET' && path == '/api/v1/info') {
        _noteSeenIfKnown(request);
        return await _json(request, 200, {'device': delegate.device.toJson()});
      }
      if (request.method == 'GET' && path == '/api/v1/ping') {
        _noteSeenIfKnown(request);
        return await _json(
            request, 200, {'ok': true, 'protocol': kProtocolVersion});
      }
      if (request.method == 'POST' && path == '/api/v1/pair') {
        return await _handlePair(request);
      }
      // Kiosk exit has its own three answers (left kiosk / not in kiosk / not
      // paired as manager), so it is handled before the generic token gate.
      if (request.method == 'POST' && path == '/api/v1/pair/reset') {
        return await _handlePairReset(request);
      }
      if (request.method == 'GET' && path == '/api/v1/diagnostics') {
        return await _handleDiagnostics(request);
      }
      if (request.method == 'POST' && path == '/api/v1/diagnostics/show') {
        return await _handleDiagnosticsShow(request);
      }
      if (request.method == 'POST' && path == '/api/v1/kiosk/password') {
        return await _handleKioskPassword(request);
      }
      if (request.method == 'POST' && path == '/api/v1/kiosk/exit') {
        return await _handleKioskExit(request);
      }
      if (!_authorized(request)) {
        return await _json(
            request, 401, {'error': 'محتاج ربط بالشاشة الأول (PIN)'});
      }
      _noteSeen(request);
      if (request.method == 'GET' && path == '/api/v1/status') {
        return await _json(request, 200, delegate.status.toJson());
      }
      if (request.method == 'GET' && path == '/api/v1/playlist') {
        final saved = delegate.savedPlaylist;
        return await _json(request, 200, {
          'playlist': saved == null || saved.playlistId.isEmpty
              ? null
              : saved.toJson(),
        });
      }
      if (request.method == 'GET' && path == '/api/v1/media') {
        final files = await delegate.listMedia();
        final status = delegate.status;
        return await _json(request, 200, {
          'usbPresent': status.usbPresent,
          'freeBytes': status.usbFreeBytes,
          'totalBytes': status.usbTotalBytes,
          'storageMode': status.storageMode.wire,
          'storageReason': status.storageReason,
          'media': [for (final file in files) file.toJson()],
        });
      }
      if (request.method == 'POST' && path == '/api/v1/space/check') {
        return await _handleSpaceCheck(request);
      }
      if (request.method == 'POST' && path == '/api/v1/upload') {
        return await _handleUpload(request);
      }
      if (request.method == 'POST' && path == '/api/v1/apply') {
        return await _handleApply(request);
      }
      if (request.method == 'POST' && path == '/api/v1/call') {
        return await _handleCall(request);
      }
      if (request.method == 'POST' && path == '/api/v1/ticker') {
        final body = await _readJson(request);
        // The ticker fields arrive at the top of the body; a client that wraps
        // them in `{"ticker": {...}}` is read the same way instead of being
        // answered `ok` while nothing changes on the screen.
        final wrapped = body['ticker'];
        final fields = wrapped is Map
            ? wrapped.cast<String, Object?>()
            : body;
        await delegate.setTicker(
          TickerConfig.fromJson(fields, base: delegate.status.ticker),
        );
        return await _json(request, 200, {'ok': true});
      }
      if (path == '/api/v1/display') {
        if (request.method == 'GET') {
          return await _json(request, 200, delegate.display.toJson());
        }
        final body = await _readJson(request);
        await delegate.setDisplay(
          DisplayConfig.fromJson(body, base: delegate.display),
        );
        return await _json(
            request, 200, {'ok': true, 'display': delegate.display.toJson()});
      }
      if (path == '/api/v1/brand') {
        if (request.method == 'GET') {
          return await _json(request, 200, delegate.brand.toJson());
        }
        final body = await _readJson(request);
        await delegate.setBrand(
          BrandConfig.fromJson(body, base: delegate.brand),
        );
        return await _json(
            request, 200, {'ok': true, 'brand': delegate.brand.toJson()});
      }
      if (request.method == 'POST' && path == '/api/v1/brand/logo') {
        final file = request.uri.queryParameters['file'] ?? 'brand-logo.png';
        if (file.contains('/') || file.trim().isEmpty) {
          return await _json(request, 400, {'error': 'اسم ملف غير صالح'});
        }
        await delegate.saveBrandLogo(file, request);
        await delegate.setBrand(delegate.brand.copyWith(logoFile: file));
        return await _json(request, 200, {'ok': true, 'logoFile': file});
      }
      if (request.method == 'POST' && path == '/api/v1/live/start') {
        if (_clientKind(request) != 'manager') {
          return await _json(
              request, 403, {'error': 'البث الحي من برنامج المدير بس'});
        }
        final body = await _readJson(request);
        final answer = await delegate.startLive(LiveRequest.fromJson(body));
        if (answer.accepted) {
          broadcast(ScreenEvent(ScreenEvent.liveStarted, {
            'sessionId': answer.sessionId,
            'title': body['title'] as String? ?? '',
            'from': body['from'] as String? ?? '',
          }));
        }
        return await _json(
            request, answer.accepted ? 200 : 409, answer.toJson());
      }
      if (request.method == 'POST' && path == '/api/v1/live/stop') {
        if (_clientKind(request) != 'manager') {
          return await _json(
              request, 403, {'error': 'البث الحي من برنامج المدير بس'});
        }
        await delegate.stopLive();
        broadcast(ScreenEvent(ScreenEvent.liveStopped));
        return await _json(request, 200, {'ok': true});
      }
      if (request.method == 'POST' && path == '/api/v1/brightness') {
        final body = await _readJson(request);
        final raw = body['percent'];
        if (raw is! num) {
          return await _json(request, 400, {
            'error': 'السطوع لازم يكون رقم من ١٠ لـ ١٠٠. '
                'إعادة إرسال الأمر بالنسبة المطلوبة.',
          });
        }
        final percent = clampBrightness(raw.toInt());
        await delegate.setBrightness(percent);
        broadcast(ScreenEvent(ScreenEvent.status, delegate.status.toJson()));
        return await _json(request, 200, {'ok': true, 'percent': percent});
      }
      if (request.method == 'POST' && path == '/api/v1/mode') {
        final body = await _readJson(request);
        await delegate.setMode(PlayMode.fromWire(body['mode'] as String?));
        return await _json(request, 200, {'ok': true});
      }
      final callAction =
          RegExp(r'^/api/v1/call/([^/]+)/(answer|cancel)$').firstMatch(path);
      if (request.method == 'POST' && callAction != null) {
        final callId = callAction.group(1)!;
        final action = callAction.group(2)!;
        final String? ended;
        if (action == 'answer') {
          final body = await _readJson(request);
          ended = await delegate.answerCall(
            callId,
            body['by'] as String? ?? 'secretary',
          );
        } else {
          ended = await delegate.cancelCall(callId);
        }
        return await _json(request, 200, {'ok': true, 'ended': ended});
      }
      return await _json(request, 404, {'error': 'مسار غير معروف: $path'});
    } on ScreenRejection catch (rejected) {
      try {
        return await _json(request, 409, rejected.toJson());
      } on StateError {
        return;
      }
    } on MediaRejected catch (rejected) {
      try {
        return await _json(request, 422, rejected.toJson());
      } on StateError {
        return;
      }
    } catch (error) {
      try {
        return await _json(request, 500, {'error': '$error'});
      } on StateError {
        return;
      }
    }
  }

  Future<void> _handlePair(HttpRequest request) async {
    final body = await _readJson(request);
    final provided = body['pin'] as String? ?? '';
    if (pin.isEmpty) {
      return await _json(request, 403, {'error': 'الربط مقفول على الشاشة'});
    }
    if (provided.trim() != pin) {
      return await _json(request, 403, {'error': 'PIN غلط'});
    }
    final token = await delegate.pair(
      pin: provided,
      client: body['client'] as String? ?? 'client',
      name: body['name'] as String? ?? '',
    );
    if (token == null) {
      return await _json(request, 403, {'error': 'الربط مرفوض'});
    }
    _tokens.add(token);
    final kind = body['client'] as String? ?? _kindFromToken(token);
    _tokenKinds[token] = kind;
    // The program that just paired is right here, so the light goes on now
    // instead of waiting for its first request.
    _lastSeen[kind] = DateTime.now();
    _publishClients();
    return await _json(request, 200, {
      'token': token,
      'device': delegate.device.toJson(),
    });
  }

  /// `POST /api/v1/kiosk/password` — changes the password typed on the screen
  /// to leave kiosk mode. The manager only: the password is the screen's lock,
  /// so a display client must not be able to set it.
  ///
  /// 200 with the new length, 400 when the password is too short or too long,
  /// 403 for a client that is not the manager, 401 when nobody is paired.
  /// Forgets every paired program and shows a fresh code on the screen.
  ///
  /// Only the manager may do it: it is the one that pairs again straight away.
  /// The display program would leave the screen with nothing to show.
  Future<void> _handlePairReset(HttpRequest request) async {
    final authorized = _authorized(request, allowQueryToken: true);
    if (!authorized) {
      return await _json(request, 401, {
        'error': 'محتاج ربط بالشاشة الأول (PIN)',
        'fix': 'اربط برنامج المدير بالشاشة بكود الربط ثم أعد المحاولة.',
      });
    }
    if (_clientKind(request) != 'manager') {
      return await _json(request, 403, {
        'error': 'إلغاء الربط من برنامج المدير بس',
        'fix': 'استخدم توكن برنامج المدير (client: "manager") مش برنامج العرض.',
      });
    }
    _noteSeen(request);
    final fresh = await delegate.unpair();
    pin = fresh;
    return await _json(request, 200, {
      'paired': false,
      'pin': fresh,
      'message': 'اتلغى الربط. الشاشة بتعرض كود جديد دلوقتي.',
    });
  }

  /// The screen's numbers, for the manager's diagnostics view.
  Future<void> _handleDiagnostics(HttpRequest request) async {
    if (!_authorized(request, allowQueryToken: true)) {
      return await _json(request, 401, {
        'error': 'محتاج ربط بالشاشة الأول (PIN)',
        'fix': 'اربط برنامج المدير بالشاشة بكود الربط ثم أعد المحاولة.',
      });
    }
    _noteSeen(request);
    return await _json(request, 200, {
      'screen': delegate.device.toJson(),
      'diagnostics': delegate.diagnostics(),
    });
  }

  /// Shows the same panel on the screen, so whoever stands in front of the
  /// television sees it without pressing anything.
  Future<void> _handleDiagnosticsShow(HttpRequest request) async {
    if (!_authorized(request, allowQueryToken: true)) {
      return await _json(request, 401, {
        'error': 'محتاج ربط بالشاشة الأول (PIN)',
        'fix': 'اربط برنامج المدير بالشاشة بكود الربط ثم أعد المحاولة.',
      });
    }
    if (_clientKind(request) != 'manager') {
      return await _json(request, 403, {
        'error': 'عرض التشخيص من برنامج المدير بس',
        'fix': 'استخدم توكن برنامج المدير (client: "manager").',
      });
    }
    _noteSeen(request);
    final body = await _readJson(request);
    final raw = body['seconds'];
    final seconds = raw is num ? raw.toInt().clamp(5, 600) : 60;
    delegate.showDiagnostics(seconds);
    return await _json(request, 200, {'ok': true, 'seconds': seconds});
  }

  Future<void> _handleKioskPassword(HttpRequest request) async {
    final authorized = _authorized(request, allowQueryToken: true);
    if (!authorized) {
      return await _json(request, 401, {
        'error': 'محتاج ربط بالشاشة الأول (PIN)',
        'fix': 'اربط برنامج المدير بالشاشة بكود الربط ثم أعد المحاولة.',
      });
    }
    if (_clientKind(request) != 'manager') {
      return await _json(request, 403, {
        'error': 'تغيير كلمة سر الخروج من برنامج المدير بس',
        'fix': 'استخدم توكن برنامج المدير (client: "manager") مش برنامج العرض.',
      });
    }
    _noteSeen(request);
    final body = await _readJson(request);
    final password = (body['password'] as String? ?? '').trim();
    if (password.length < 4 || password.length > 64) {
      return await _json(request, 400, {
        'error': 'كلمة السر لازم تكون من 4 لـ64 حرف',
        'fix': 'ابعت كلمة سر أطول من 3 حروف وأقصر من 65.',
      });
    }
    await delegate.setExitPassword(password);
    return await _json(request, 200, {
      'ok': true,
      'length': password.length,
    });
  }

  /// `POST /api/v1/kiosk/exit` — the manager's only way out of kiosk mode.
  ///
  /// 200 when the screen left kiosk mode, 409 when it was not in it, and 401
  /// when the caller is not the paired manager. Every answer carries the Arabic
  /// cause and the fix, so the manager can show it as it is.
  Future<void> _handleKioskExit(HttpRequest request) async {
    final authorized = _authorized(request, allowQueryToken: true);
    if (!authorized || _clientKind(request) != 'manager') {
      return await _json(request, 401, {
        'exited': false,
        'error': 'الجهاز مش مقترن كبرنامج مدير. '
            'اربط الشاشة بكود الـPIN من برنامج المدير.',
      });
    }
    _noteSeen(request);
    final exited = await delegate.exitKiosk();
    if (!exited) {
      return await _json(request, 409, {
        'exited': false,
        'error': 'الشاشة مش في وضع الكشك. مفيش حاجة تتعمل.',
      });
    }
    return await _json(request, 200, {'exited': true, 'error': ''});
  }

  /// `POST /api/v1/space/check` — the manager asks before sending anything
  /// whether there is room, so a big playlist fails early and with a clear
  /// reason instead of halfway through the transfer.
  ///
  /// The check follows where the screen is actually writing: the flash drive
  /// when one is in, the screen's own storage when not. Only a screen with
  /// nowhere to write at all is refused, and it is refused for that reason
  /// rather than for a missing flash drive.
  Future<void> _handleSpaceCheck(HttpRequest request) async {
    final body = await _readJson(request);
    final wanted = (body['bytes'] as num?)?.toInt() ?? 0;
    final status = delegate.status;
    final mode = status.storageMode;
    if (mode == StorageMode.none) {
      return await _json(request, 409, {
        'ok': false,
        'freeBytes': 0,
        'storageMode': mode.wire,
        'error': 'الشاشة مفيش عندها مكان تخزين تكتب عليه دلوقتي. '
            'تركيب فلاشة في مدخل الشاشة ثم إعادة المحاولة.',
      });
    }
    if (wanted > status.usbFreeBytes) {
      return await _json(request, 409, {
        'ok': false,
        'freeBytes': status.usbFreeBytes,
        'storageMode': mode.wire,
        'error': 'المساحة على ${mode.labelAr} مش كافية للمحتوى الجديد. '
            'تقليل عدد الملفات من «برنامج المدير» أو تركيب فلاشة أكبر ثم إعادة الإرسال.',
      });
    }
    return await _json(request, 200, {
      'ok': true,
      'freeBytes': status.usbFreeBytes,
      'storageMode': mode.wire,
      'error': '',
    });
  }

  Future<void> _handleUpload(HttpRequest request) async {
    final file = request.uri.queryParameters['file'] ?? '';
    if (file.isEmpty || file.contains('/') || file.contains(r'\')) {
      return await _json(request, 400, {'error': 'اسم ملف غير صالح'});
    }
    final total = request.contentLength;
    var received = 0;
    var lastReported = 0;
    final stream = request.map((chunk) {
      received += chunk.length;
      // One event every 256 KB keeps the manager's progress bar moving without
      // flooding the socket on a fast local network.
      if (received - lastReported >= 256 * 1024) {
        lastReported = received;
        broadcast(ScreenEvent(ScreenEvent.uploadProgress, {
          'file': file,
          'received': received,
          'total': total,
        }));
      }
      return chunk;
    });
    await delegate.receiveUpload(file, stream);
    broadcast(ScreenEvent(ScreenEvent.uploadProgress, {
      'file': file,
      'received': received,
      'total': total,
      'done': true,
    }));
    return await _json(request, 200, {'ok': true, 'file': file});
  }

  Future<void> _handleApply(HttpRequest request) async {
    final body = await _readJson(request);
    var manifest = PlaylistManifest.fromJson(body);
    // Sending a picture is not a request to reset the screen. A show that says
    // nothing about the ticker or the sound keeps the ones already on the
    // screen, and a ticker it half-describes keeps the rest of its fields, so
    // the manager never has to re-send a setting it did not touch.
    final now = delegate.status;
    final rawTicker = body['ticker'];
    // The ticker the manager sends is the ticker the screen shows: every show
    // carries the whole line, and an empty text means the line is empty. Only a
    // show that does not mention the ticker at all leaves the one on the screen
    // alone, which is what keeps an older client from wiping it by accident.
    manifest = manifest.copyWith(
      ticker: rawTicker is Map
          ? TickerConfig.fromJson(rawTicker.cast<String, Object?>())
          : now.ticker,
    );
    if (body['muteVideo'] == null) {
      manifest = manifest.copyWith(muteVideo: now.muteVideo);
    }
    if (manifest.playlistId.isEmpty) {
      return await _json(request, 400, {'error': 'الملف التعريفي للعرض ناقص'});
    }
    // Everything is checked before a single byte lands on the flash drive, so
    // a show is either fully accepted or not touched at all.
    final problems = manifest.slotProblems;
    if (problems.isNotEmpty) {
      return await _json(request, 400, {
        'ok': false,
        'error': problems.first.error,
        'fix': problems.first.fix,
      });
    }
    final stored = delegate.savedPlaylist;
    // The revision has to move forward: the same number is not a new show,
    // and an older one would undo what is on the screen. The answer carries
    // the revision the screen holds so the manager can catch up.
    if (manifest.revision > 0 &&
        stored != null &&
        stored.revision > 0 &&
        manifest.revision <= stored.revision) {
      return await _json(request, 409, {
        'ok': false,
        'error': 'نسخة مش أحدث من اللي على الشاشة (الـrevision الحالي '
            '${stored.revision})',
        'fix': 'ابعت نسخة برقم revision أكبر من ${stored.revision}.',
        'revision': stored.revision,
      });
    }
    final result = await delegate.applyManifest(manifest);
    broadcast(ScreenEvent(ScreenEvent.playlistApplied, result.toJson()));
    return await _json(request, 200, result.toJson());
  }

  Future<void> _handleCall(HttpRequest request) async {
    final body = await _readJson(request);
    var call = CallRequest.fromJson(body);
    if (call.callId.isEmpty) {
      call = CallRequest(
        callId: DateTime.now().microsecondsSinceEpoch.toString(),
        from: call.from,
        role: call.role,
        timeoutSec: call.timeoutSec,
      );
    }
    final accepted = await delegate.ring(call);
    final payload = {'call': accepted.toJson()};
    broadcast(ScreenEvent(ScreenEvent.callRinging, payload));
    return await _json(request, 200, payload);
  }

  Future<void> _handleWebSocket(HttpRequest request) async {
    if (!_authorized(request, allowQueryToken: true)) {
      request.response.statusCode = 401;
      await request.response.close();
      _record(request, 401, 'محتاج ربط بالشاشة الأول (PIN)');
      return;
    }
    final socket = await WebSocketTransformer.upgrade(request);
    _record(request, 101, '');
    // A screen sits in a shop all day and the manager keeps its window open:
    // without a heartbeat a Wi-Fi access point or a router silently drops the
    // idle connection and the manager shows "not connected" until it
    // reconnects. A ping every twenty seconds keeps it alive, and a socket
    // that stops answering is closed instead of looking connected.
    socket.pingInterval = const Duration(seconds: 20);
    _sockets.add(socket);
    _socketKinds[socket] = _clientKind(request);
    _publishClients();
    socket.add(
      ScreenEvent(ScreenEvent.status, delegate.status.toJson()).encode(),
    );
    socket.listen(
      (message) {
        final event = ScreenEvent.tryParse(message as String? ?? '');
        if (event?.type == 'ping') socket.add(ScreenEvent('pong').encode());
      },
      onDone: () {
        _sockets.remove(socket);
        _socketKinds.remove(socket);
        _publishClients();
      },
      onError: (_) {
        _sockets.remove(socket);
        _socketKinds.remove(socket);
        _publishClients();
      },
    );
  }

  Map<String, int> _clientCounts() {
    final counts = <String, int>{};
    for (final kind in _socketKinds.values) {
      counts[kind] = (counts[kind] ?? 0) + 1;
    }
    final cutoff = DateTime.now().subtract(seenWindow);
    for (final entry in _lastSeen.entries) {
      if (entry.value.isAfter(cutoff) && !counts.containsKey(entry.key)) {
        counts[entry.key] = 1;
      }
    }
    return counts;
  }

  /// Records that a client just talked to the screen.
  void _noteSeen(HttpRequest request) {
    _lastSeen[_clientKind(request)] = DateTime.now();
    _publishClients();
  }

  /// Drops clients that went quiet, so "connected" means "talked to this
  /// screen in the last minute" and the light goes off on its own.
  void _dropExpiredClients() {
    if (_lastSeen.isEmpty) return;
    final cutoff = DateTime.now().subtract(seenWindow);
    _lastSeen.removeWhere((_, at) => !at.isAfter(cutoff));
    _publishClients();
  }

  /// Tells the delegate when the set of connected clients changes. The counts
  /// already leave out expired clients, so the comparison is against what was
  /// last reported rather than against a second reading of the same clock.
  void _publishClients() {
    final now = _clientCounts();
    if (_sameCounts(_reported, now)) return;
    _reported = now;
    delegate.clientConnectionChanged(now);
    broadcast(ScreenEvent(ScreenEvent.status, delegate.status.toJson()));
  }

  bool _sameCounts(Map<String, int> a, Map<String, int> b) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }

  String _clientKind(HttpRequest request) {
    final token = _tokenOf(request);
    return token.isEmpty ? 'client' : _kindFromToken(token);
  }

  /// The token the caller presented, from the header or the query string.
  String _tokenOf(HttpRequest request) {
    final header = request.headers.value(HttpHeaders.authorizationHeader) ?? '';
    if (header.startsWith('Bearer ')) return header.substring(7).trim();
    final query = request.uri.queryParameters['token'];
    return query == null ? '' : query.trim();
  }

  /// Counts a caller we already know as in touch, on the two open routes that
  /// are answered before the token gate. The manager pings and asks for the
  /// device before it sends anything, and without this a manager that is only
  /// pinging reads as "not connected" on the screen's own line.
  void _noteSeenIfKnown(HttpRequest request) {
    final token = _tokenOf(request);
    if (token.isEmpty || !_tokens.contains(token)) return;
    _lastSeen[_kindFromToken(token)] = DateTime.now();
    _publishClients();
  }

  /// Which client a token belongs to. Pairing records it; a token restored
  /// from storage carries its kind in its own prefix (`manager-…`).
  String _kindFromToken(String token) {
    final known = _tokenKinds[token];
    if (known != null) return known;
    if (token.startsWith('manager-')) return 'manager';
    if (token.startsWith('display-')) return 'display';
    return 'client';
  }

  bool _authorized(HttpRequest request, {bool allowQueryToken = false}) {
    final header = request.headers.value(HttpHeaders.authorizationHeader) ?? '';
    if (header.startsWith('Bearer ')) {
      return _tokens.contains(header.substring(7).trim());
    }
    if (allowQueryToken) {
      final query = request.uri.queryParameters['token'];
      if (query != null && _tokens.contains(query)) return true;
    }
    return false;
  }

  Future<Map<String, Object?>> _readJson(HttpRequest request) async {
    final raw = await utf8.decoder.bind(request).join();
    if (raw.trim().isEmpty) return const {};
    final decoded = jsonDecode(raw);
    if (decoded is Map) return decoded.cast<String, Object?>();
    throw const FormatException('متوقع JSON object');
  }

  Future<void> _json(
    HttpRequest request,
    int status,
    Map<String, Object?> body,
  ) async {
    final response = request.response;
    response.statusCode = status;
    response.headers.contentType = ContentType(
      'application',
      'json',
      charset: 'utf-8',
    );
    response.write(jsonEncode(body));
    await response.close();
    final error = body['error'];
    _record(request, status, error is String ? error : '');
  }
}
