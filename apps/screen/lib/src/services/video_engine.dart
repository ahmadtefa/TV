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

  String get codec => track?.codec ?? '';

  String get decoder => track?.decoder ?? '';

  String get pixelFormat => player.state.videoParams.pixelformat ?? '';

  Future<void> dispose() => player.dispose();
}
