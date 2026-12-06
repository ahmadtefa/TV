import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

/// Plays a live mirror of the manager's screen or window, with its sound.
///
/// The manager sends a WebRTC offer over the normal protocol; the screen
/// answers it and shows the stream in the video part of the layout until it
/// stops or the connection drops.
class LiveService extends ChangeNotifier {
  LiveService({this.onEnded});

  /// Called when the stream stops by itself (the manager closed it, or the
  /// network dropped), so the screen can go back to the playlist.
  final void Function(String reason)? onEnded;

  RTCVideoRenderer? _renderer;
  RTCPeerConnection? _peer;
  bool _active = false;
  String _title = '';
  String _from = '';
  String _error = '';

  bool get active => _active;
  String get title => _title;
  String get from => _from;
  String get error => _error;
  RTCVideoRenderer? get renderer => _renderer;

  Future<LiveAnswer> start(LiveRequest request) async {
    await stop(notify: false);
    final sdp = request.offer['sdp'] as String? ?? '';
    final type = request.offer['type'] as String? ?? 'offer';
    if (sdp.isEmpty) {
      _error = 'الطلب وصل من غير عرض WebRTC';
      notifyListeners();
      return LiveAnswer(
        sessionId: request.sessionId,
        accepted: false,
        error: _error,
      );
    }
    try {
      final peer = await createPeerConnection(const {
        'iceServers': <Object>[],
        'sdpSemantics': 'unified-plan',
      });
      _peer = peer;
      final renderer = RTCVideoRenderer();
      await renderer.initialize();
      _renderer = renderer;

      peer.onTrack = (RTCTrackEvent event) {
        if (event.streams.isNotEmpty) {
          renderer.srcObject = event.streams.first;
          notifyListeners();
        }
      };
      peer.onConnectionState = (RTCPeerConnectionState state) {
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
            state == RTCPeerConnectionState.RTCPeerConnectionStateClosed ||
            state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
          unawaited(stop(reason: 'اتصال البث اتقطع'));
        }
      };

      await peer.setRemoteDescription(RTCSessionDescription(sdp, type));
      final answer = await peer.createAnswer();
      await peer.setLocalDescription(answer);
      final local = await _gatheredSdp(peer);

      _active = true;
      _title = request.title.isEmpty ? 'بث حي' : request.title;
      _from = request.from;
      _error = '';
      notifyListeners();
      return LiveAnswer(
        sessionId: request.sessionId,
        answer: {'type': 'answer', 'sdp': local},
      );
    } on Object catch (error) {
      _error = 'مش قادر أبدأ البث: $error';
      await stop(notify: false);
      notifyListeners();
      return LiveAnswer(
        sessionId: request.sessionId,
        accepted: false,
        error: _error,
      );
    }
  }

  /// Waits a moment for the ICE candidates so the answer carries them.
  Future<String> _gatheredSdp(RTCPeerConnection peer) async {
    for (var attempt = 0; attempt < 15; attempt++) {
      final description = await peer.getLocalDescription();
      final sdp = description?.sdp ?? '';
      if (sdp.contains('a=end-of-candidates') || attempt == 14) return sdp;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return (await peer.getLocalDescription())?.sdp ?? '';
  }

  Future<void> stop({bool notify = true, String reason = ''}) async {
    final wasActive = _active;
    _active = false;
    _title = '';
    _from = '';
    final peer = _peer;
    _peer = null;
    final renderer = _renderer;
    _renderer = null;
    if (peer != null) {
      peer.onTrack = null;
      peer.onConnectionState = null;
      await peer.close();
    }
    if (renderer != null) {
      renderer.srcObject = null;
      await renderer.dispose();
    }
    if (notify) notifyListeners();
    if (wasActive && reason.isNotEmpty) onEnded?.call(reason);
  }

  @override
  void dispose() {
    unawaited(stop(notify: false));
    super.dispose();
  }
}
