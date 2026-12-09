import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import 'models.dart';

/// Client for the screen's HTTP API. Used by the display app and by the
/// manager app.
class ScreenApi {
  ScreenApi({required this.baseUri, this.token, http.Client? client})
      : _client = client ?? http.Client();

  final Uri baseUri;
  String? token;
  final http.Client _client;

  Map<String, String> get _headers => {
        'content-type': 'application/json; charset=utf-8',
        if (token != null) 'authorization': 'Bearer $token',
      };

  Uri _uri(String path, [Map<String, String>? query]) =>
      baseUri.replace(path: path, queryParameters: query);

  /// Device identity. Works without a token; this is what fills the device
  /// list in the manager app.
  Future<KayanDevice> info() async {
    final response = await _client
        .get(_uri('/api/v1/info'))
        .timeout(const Duration(seconds: 5));
    final body = _decode(response);
    final device = body['device'];
    if (device is! Map) {
      throw KayanProtocolException(
        'رد غير مفهوم من الشاشة',
        statusCode: response.statusCode,
      );
    }
    return KayanDevice.fromJson(device.cast<String, Object?>());
  }

  /// Exchanges the PIN shown on the screen for a long-lived token.
  Future<String> pair({
    required String pin,
    required String client,
    required String name,
  }) async {
    final response = await _client
        .post(
          _uri('/api/v1/pair'),
          headers: {'content-type': 'application/json; charset=utf-8'},
          body: jsonEncode({'pin': pin, 'client': client, 'name': name}),
        )
        .timeout(const Duration(seconds: 10));
    final body = _decode(response);
    final issued = body['token'] as String?;
    if (issued == null || issued.isEmpty) {
      throw KayanProtocolException(
        'الشاشة رفضت الربط',
        statusCode: response.statusCode,
      );
    }
    token = issued;
    return issued;
  }

  /// Forgets every program paired with this screen and returns the fresh PIN
  /// it now shows. Only a manager token may do it, and this client's own token
  /// stops working, so it is dropped here.
  Future<String> resetPairing() async {
    final response = await _client
        .post(
          _uri('/api/v1/pair/reset'),
          headers: {
            ..._headers,
            'content-type': 'application/json; charset=utf-8',
          },
          body: '{}',
        )
        .timeout(const Duration(seconds: 10));
    final body = _decode(response);
    token = null;
    return body['pin'] as String? ?? '';
  }

  /// The screen's own numbers: frames a second, dropped frames, memory and
  /// where the content is stored.
  Future<Map<String, Object?>> diagnostics() async {
    final response = await _client
        .get(_uri('/api/v1/diagnostics'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    final body = _decode(response);
    final report = body['diagnostics'];
    return report is Map
        ? report.cast<String, Object?>()
        : <String, Object?>{};
  }

  /// Shows the diagnostics panel on the screen itself for [seconds].
  Future<void> showDiagnostics(int seconds) async {
    final response = await _client
        .post(
          _uri('/api/v1/diagnostics/show'),
          headers: {
            ..._headers,
            'content-type': 'application/json; charset=utf-8',
          },
          body: jsonEncode({'seconds': seconds}),
        )
        .timeout(const Duration(seconds: 10));
    _decode(response);
  }

  Future<ScreenStatus> status() async {
    final response = await _client
        .get(_uri('/api/v1/status'), headers: _headers)
        .timeout(const Duration(seconds: 5));
    return ScreenStatus.fromJson(_decode(response));
  }

  /// Uploads one file to the screen's flash drive. The name must match the
  /// [MediaItem.file] in the manifest.
  /// The playlist the screen is playing now, or null when nothing is stored.
  Future<PlaylistManifest?> playlist() async {
    final response = await _client
        .get(_uri('/api/v1/playlist'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    final body = _decode(response);
    final saved = body['playlist'];
    if (saved is! Map) return null;
    return PlaylistManifest.fromJson(saved.cast<String, Object?>());
  }

  /// Every file on the flash drive, with the room left on it.
  Future<MediaListing> media() async {
    final response = await _client
        .get(_uri('/api/v1/media'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    return MediaListing.fromJson(_decode(response));
  }

  /// Asks before sending anything whether the flash drive has room for
  /// [bytes]. The screen answers with the Arabic reason when it does not.
  Future<SpaceCheck> checkSpace(int bytes) async {
    final response = await _client
        .post(
          _uri('/api/v1/space/check'),
          headers: _headers,
          body: jsonEncode({'bytes': bytes}),
        )
        .timeout(const Duration(seconds: 10));
    final body = _body(response);
    if (response.statusCode == 200 || response.statusCode == 409) {
      return SpaceCheck.fromJson(body);
    }
    throw KayanProtocolException(
      body['error'] as String? ?? 'خطأ من الشاشة (${response.statusCode})',
      statusCode: response.statusCode,
    );
  }

  Future<void> uploadFile(
    String name,
    File file, {
    void Function(int sent, int total)? onProgress,
  }) async {
    final length = await file.length();
    final request = http.StreamedRequest(
      'POST',
      _uri('/api/v1/upload', {'file': name}),
    );
    request.headers.addAll({
      'content-type': 'application/octet-stream',
      'content-length': '$length',
      if (token != null) 'authorization': 'Bearer $token',
    });
    var sent = 0;
    final stream = file.openRead().transform(
      StreamTransformer<List<int>, List<int>>.fromHandlers(
        handleData: (chunk, sink) {
          sent += chunk.length;
          onProgress?.call(sent, length);
          sink.add(chunk);
        },
      ),
    );
    unawaited(request.sink.addStream(stream).then((_) => request.sink.close()));
    final streamed =
        await _client.send(request).timeout(const Duration(minutes: 30));
    final response = await http.Response.fromStream(streamed);
    _decode(response);
  }

  /// Applies the manifest: mode, order, durations, ticker, schedules. The
  /// screen deletes any file on the flash drive that is not in it.
  Future<PushResult> apply(PlaylistManifest manifest) async {
    final response = await _client
        .post(
          _uri('/api/v1/apply'),
          headers: _headers,
          body: jsonEncode(manifest.toJson()),
        )
        .timeout(const Duration(seconds: 30));
    return PushResult.fromJson(_decode(response));
  }

  Future<CallRequest> ring(CallRequest request) async {
    final response = await _client
        .post(
          _uri('/api/v1/call'),
          headers: _headers,
          body: jsonEncode(request.toJson()),
        )
        .timeout(const Duration(seconds: 10));
    final body = _decode(response);
    final call = body['call'];
    return CallRequest.fromJson(
      call is Map ? call.cast<String, Object?>() : body,
    );
  }

  Future<void> answer(String callId, {String by = 'secretary'}) async {
    final response = await _client
        .post(
          _uri('/api/v1/call/$callId/answer'),
          headers: _headers,
          body: jsonEncode({'by': by}),
        )
        .timeout(const Duration(seconds: 10));
    _decode(response);
  }

  Future<void> cancel(String callId) async {
    final response = await _client
        .post(
          _uri('/api/v1/call/$callId/cancel'),
          headers: _headers,
          body: '{}',
        )
        .timeout(const Duration(seconds: 10));
    _decode(response);
  }

  Future<void> setTicker(TickerConfig ticker) async {
    final response = await _client
        .post(
          _uri('/api/v1/ticker'),
          headers: _headers,
          body: jsonEncode(ticker.toJson()),
        )
        .timeout(const Duration(seconds: 10));
    _decode(response);
  }

  /// Starts a live mirror on the screen. [offer] is the WebRTC SDP offer.
  Future<LiveAnswer> startLive({
    required String sessionId,
    required Map<String, Object?> offer,
    String title = '',
    String from = '',
  }) async {
    final response = await _client
        .post(
          _uri('/api/v1/live/start'),
          headers: _headers,
          body: jsonEncode(LiveRequest(
            sessionId: sessionId,
            title: title,
            offer: offer,
            from: from,
          ).toJson()),
        )
        .timeout(const Duration(seconds: 20));
    return LiveAnswer.fromJson(_decode(response));
  }

  Future<void> stopLive() async {
    final response = await _client
        .post(_uri('/api/v1/live/stop'), headers: _headers, body: '{}')
        .timeout(const Duration(seconds: 10));
    _decode(response);
  }

  /// Leaves kiosk mode. The screen only accepts this from the manager app.
  ///
  /// The screen answers with its own state rather than a bare error code, so
  /// all three answers (left kiosk, not in kiosk, not the paired manager) come
  /// back as a [KioskExit] with the Arabic reason to show.
  Future<KioskExit> exitKiosk() async {
    final response = await _client
        .post(_uri('/api/v1/kiosk/exit'), headers: _headers, body: '{}')
        .timeout(const Duration(seconds: 10));
    final body = _body(response);
    if (response.statusCode == 200 ||
        response.statusCode == 409 ||
        response.statusCode == 401) {
      return KioskExit.fromJson(body);
    }
    throw KayanProtocolException(
      body['error'] as String? ?? 'خطأ من الشاشة (${response.statusCode})',
      statusCode: response.statusCode,
    );
  }

  /// Sets the panel brightness (10..100). The screen clamps and keeps it.
  Future<int> setBrightness(int percent) async {
    final response = await _client
        .post(
          _uri('/api/v1/brightness'),
          headers: _headers,
          body: jsonEncode({'percent': percent}),
        )
        .timeout(const Duration(seconds: 10));
    final body = _decode(response);
    return (body['percent'] as num?)?.toInt() ?? clampBrightness(percent);
  }

  Future<void> setMode(PlayMode mode) async {
    final response = await _client
        .post(
          _uri('/api/v1/mode'),
          headers: _headers,
          body: jsonEncode({'mode': mode.wire}),
        )
        .timeout(const Duration(seconds: 10));
    _decode(response);
  }

  /// Live events: status, call.ringing, call.ended, playlist.applied.
  Stream<ScreenEvent> events() {
    final scheme = baseUri.scheme == 'https' ? 'wss' : 'ws';
    final uri = Uri(
      scheme: scheme,
      host: baseUri.host,
      port: baseUri.port,
      path: '/ws',
      queryParameters: {if (token != null) 'token': token!},
    );
    final channel = WebSocketChannel.connect(uri);
    return channel.stream
        .map((message) => ScreenEvent.tryParse(message as String? ?? ''))
        .where((event) => event != null)
        .cast<ScreenEvent>();
  }

  void close() => _client.close();

  Map<String, Object?> _body(http.Response response) {
    if (response.body.isEmpty) return const {};
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map) return decoded.cast<String, Object?>();
    } on FormatException {
      return const {};
    }
    return const {};
  }

  Map<String, Object?> _decode(http.Response response) {
    final body = _body(response);
    if (response.statusCode >= 400) {
      throw KayanProtocolException(
        body['error'] as String? ?? 'خطأ من الشاشة (${response.statusCode})',
        statusCode: response.statusCode,
      );
    }
    return body;
  }
}
