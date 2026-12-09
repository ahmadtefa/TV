import 'dart:async';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// One video, opened by libmpv through media_kit.
///
/// The screen decodes in software on purpose. The box's own decoder refused a
/// plain H.264 MP4 in its own player, so playback must not depend on it: mpv
/// brings its own decoders and plays whatever the file is.
class EngineVideo {
  EngineVideo._(this.player, this.controller, this.path, this.name);

  final Player player;
  final VideoController controller;
  final String path;
  final String name;

  /// What mpv says the file is, read from mpv itself rather than from
  /// media_kit's track list, which can still be empty when the first picture
  /// arrives.
  String _mpvCodec = '';
  String _mpvContainer = '';
  StreamSubscription<void>? _paramsWatch;
  Timer? _poll;

  /// The engine's name and version, for the line on screen.
  static const String engineName = 'libmpv (media_kit 1.2.6)';

  static Future<EngineVideo> open(
    String path,
    String name, {
    required bool loop,
  }) async {
    final player = Player(
      configuration: const PlayerConfiguration(
        title: 'Kayan TV',
        // No on-screen controls: the screen is a shop window, not a player.
        osc: false,
        logLevel: MPVLogLevel.error,
        bufferSize: 8 * 1024 * 1024,
      ),
    );
    final controller = VideoController(player);
    final video = EngineVideo._(player, controller, path, name);
    final native = player.platform;
    if (native is NativePlayer) {
      // Software decoding, always: this is the whole point of the engine.
      await native.setProperty('hwdec', 'no');
      // A weak CPU: the cheapest scaler mpv has, and no frame interpolation.
      await native.setProperty('scale', 'bilinear');
      await native.setProperty('dscale', 'bilinear');
      await native.setProperty('correct-downscaling', 'no');
      await native.setProperty('interpolation', 'no');
    }
    if (loop) await player.setPlaylistMode(PlaylistMode.loop);
    await player.open(Media(path), play: true);
    video._watchMpvNames(native is NativePlayer ? native : null);
    return video;
  }

  Stream<String> get errors => player.stream.error;

  Stream<bool> get completed => player.stream.completed;

  Duration get position => player.state.position;

  Duration get duration => player.state.duration;

  bool get playing => player.state.playing;

  bool get finished => player.state.completed;

  /// What mpv says it is decoding: codec, decoder, size and frame rate. Null
  /// fields mean mpv has not reported them yet.
  VideoTrack? get track => player.state.track.video;

  /// The picture the decoder actually produced, once it has one.
  int? get width => player.state.videoParams.w ?? track?.w;

  int? get height => player.state.videoParams.h ?? track?.h;

  /// The codec, from the track list when media_kit has it and otherwise from
  /// mpv's own `video-codec` property, which reads like
  /// `h264 (H.264 / AVC / MPEG-4 AVC / MPEG-4 part 10)`: the first word is the
  /// name people know.
  String get codec {
    final fromTrack = track?.codec ?? '';
    if (fromTrack.isNotEmpty) return fromTrack;
    final at = _mpvCodec.indexOf(' (');
    return at > 0 ? _mpvCodec.substring(0, at).trim() : _mpvCodec;
  }

  /// The container mpv reports (`mov,mp4,m4a,3gp,3g2,mj2` for an mp4), in the
  /// name people use.
  String get container {
    final raw = _mpvContainer;
    if (raw.isEmpty) return '';
    if (raw.contains('mp4')) return 'mp4';
    if (raw.contains('matroska')) return 'mkv';
    if (raw.contains('webm')) return 'webm';
    if (raw.contains('mpegts')) return 'ts';
    final comma = raw.indexOf(',');
    return comma > 0 ? raw.substring(0, comma) : raw;
  }

  /// What goes where the codec is printed: the codec when mpv names one, and
  /// otherwise the container with the pixel format. Empty only when mpv has
  /// said nothing at all yet, so the line can say it does not know instead of
  /// printing a wrong name.
  String get codecLabel {
    final name = codec;
    if (name.isNotEmpty) return name;
    return [container, pixelFormat].where((part) => part.isNotEmpty).join(' · ');
  }

  String get decoder => track?.decoder ?? '';

  String get pixelFormat => player.state.videoParams.pixelformat ?? '';

  /// Asks mpv for the codec and the container until it answers: whenever the
  /// decoder reports frame parameters, and on a short timer for the first
  /// seconds after opening, because mpv fills them in a moment later.
  void _watchMpvNames(NativePlayer? native) {
    if (native == null) return;
    Future<void> read() async {
      if (_mpvCodec.isNotEmpty && _mpvContainer.isNotEmpty) return;
      try {
        if (_mpvCodec.isEmpty) {
          final codec = await native.getProperty('video-codec');
          if (codec.isNotEmpty) _mpvCodec = codec;
        }
        if (_mpvContainer.isEmpty) {
          final format = await native.getProperty('file-format');
          if (format.isNotEmpty) _mpvContainer = format;
        }
      } on Object {
        // mpv is not answering yet; the next tick tries again.
      }
    }

    _paramsWatch = player.stream.videoParams.listen((_) => unawaited(read()));
    var ticks = 0;
    _poll = Timer.periodic(const Duration(milliseconds: 700), (timer) {
      ticks++;
      unawaited(read());
      if (ticks >= 20 || (_mpvCodec.isNotEmpty && _mpvContainer.isNotEmpty)) {
        timer.cancel();
      }
    });
  }

  Future<void> dispose() async {
    _poll?.cancel();
    await _paramsWatch?.cancel();
    await player.dispose();
  }
}
