import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'models.dart';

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

  /// Stores one uploaded file on the flash drive.
  Future<void> receiveUpload(String file, Stream<List<int>> data);

  /// Applies a manifest and returns what actually landed on the screen.
  Future<PushResult> applyManifest(PlaylistManifest manifest);

  Future<CallRequest> ring(CallRequest request);

  Future<void> answerCall(String callId, String by);

  Future<void> cancelCall(String callId);

  Future<void> setTicker(TickerConfig ticker);

  Future<void> setMode(PlayMode mode);

  /// Starts a live mirror: the screen answers the manager's WebRTC offer.
  Future<LiveAnswer> startLive(LiveRequest request);

  /// Ends the live mirror and goes back to the normal playlist.
  Future<void> stopLive();

  /// Leaves kiosk mode. Only the manager app may ask for this, after it has
  /// checked its own password; the screen obeys without asking. Returns false
  /// when the screen was not in kiosk mode.
  Future<bool> exitKiosk();

  /// Clients connected or dropped, by kind ('display', 'manager', ...). Drives
  /// the "متصل ببرنامج العرض" and "متصل ببرنامج المدير" lights.
  void clientConnectionChanged(Map<String, int> connectedClients);
}

/// HTTP + WebSocket server hosted by the reception screen.
class KayanScreenServer {
  KayanScreenServer({
    required this.delegate,
    this.port = kDefaultHttpPort,
    this.pin = '',
  });

  final ScreenServerDelegate delegate;
  final int port;

  /// PIN shown on the screen for pairing. Empty disables pairing.
  String pin;

  HttpServer? _server;
  final Set<WebSocket> _sockets = {};
  final Set<String> _tokens = {};
  final Map<String, String> _tokenKinds = {};
  final Map<WebSocket, String> _socketKinds = {};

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
  }

  Future<void> stop() async {
    for (final socket in _sockets.toList()) {
      await socket.close();
    }
    _sockets.clear();
    await _server?.close(force: true);
    _server = null;
  }

  /// Adds a token restored from storage at startup.
  void rememberToken(String token) {
    if (token.isNotEmpty) _tokens.add(token);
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
        return await _json(request, 200, {'device': delegate.device.toJson()});
      }
      if (request.method == 'GET' && path == '/api/v1/ping') {
        return await _json(
            request, 200, {'ok': true, 'protocol': kProtocolVersion});
      }
      if (request.method == 'POST' && path == '/api/v1/pair') {
        return await _handlePair(request);
      }
      if (!_authorized(request)) {
        return await _json(
            request, 401, {'error': 'محتاج ربط بالشاشة الأول (PIN)'});
      }
      if (request.method == 'GET' && path == '/api/v1/status') {
        return await _json(request, 200, delegate.status.toJson());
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
        await delegate.setTicker(TickerConfig.fromJson(body));
        return await _json(request, 200, {'ok': true});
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
      if (request.method == 'POST' && path == '/api/v1/kiosk/exit') {
        if (_clientKind(request) != 'manager') {
          return await _json(
              request, 403, {'error': 'أمر الخروج من الكشك للمدير بس'});
        }
        await delegate.exitKiosk();
        return await _json(request, 200, {'ok': true});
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
        if (action == 'answer') {
          final body = await _readJson(request);
          await delegate.answerCall(
            callId,
            body['by'] as String? ?? 'secretary',
          );
        } else {
          await delegate.cancelCall(callId);
        }
        return await _json(request, 200, {'ok': true});
      }
      return await _json(request, 404, {'error': 'مسار غير معروف: $path'});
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
    return await _json(request, 200, {
      'token': token,
      'device': delegate.device.toJson(),
    });
  }

  Future<void> _handleUpload(HttpRequest request) async {
    final file = request.uri.queryParameters['file'] ?? '';
    if (file.isEmpty || file.contains('/') || file.contains(r'\')) {
      return await _json(request, 400, {'error': 'اسم ملف غير صالح'});
    }
    await delegate.receiveUpload(file, request);
    return await _json(request, 200, {'ok': true, 'file': file});
  }

  Future<void> _handleApply(HttpRequest request) async {
    final body = await _readJson(request);
    final manifest = PlaylistManifest.fromJson(body);
    if (manifest.playlistId.isEmpty) {
      return await _json(request, 400, {'error': 'الملف التعريفي للعرض ناقص'});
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
      return;
    }
    final socket = await WebSocketTransformer.upgrade(request);
    _sockets.add(socket);
    _socketKinds[socket] = _clientKind(request);
    delegate.clientConnectionChanged(_clientCounts());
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
        delegate.clientConnectionChanged(_clientCounts());
      },
      onError: (_) {
        _sockets.remove(socket);
        _socketKinds.remove(socket);
        delegate.clientConnectionChanged(_clientCounts());
      },
    );
  }

  Map<String, int> _clientCounts() {
    final counts = <String, int>{};
    for (final kind in _socketKinds.values) {
      counts[kind] = (counts[kind] ?? 0) + 1;
    }
    return counts;
  }

  String _clientKind(HttpRequest request) {
    final header = request.headers.value(HttpHeaders.authorizationHeader) ?? '';
    if (header.startsWith('Bearer ')) {
      final kind = _tokenKinds[header.substring(7).trim()];
      if (kind != null) return kind;
    }
    final query = request.uri.queryParameters['token'];
    if (query != null) {
      final kind = _tokenKinds[query];
      if (kind != null) return kind;
    }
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
  }
}
