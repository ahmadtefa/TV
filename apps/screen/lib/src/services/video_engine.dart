import 'dart:async';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// One video, opened by libmpv through media_kit.
///
/// The screen decodes in software on purpose. The box's own decoder refused a
/// plain H.264 MP4 in its own player, so playback must not depend on it: mpv
/// brings its own decoders and plays whatever the file is.
class EngineVideo {
  EngineVideo._(
    this.player,
    this.controller,
    this.path,
    this.name, {
    required this.followsManagerMute,
  });

  final Player player;
  final VideoController controller;
  final String path;
  final String name;

  /// Whether the manager's mute switch reaches this clip. The first video part
  /// follows it; every other video part on the screen is silent whatever the
  /// switch says, so two clips never play sound over each other.
  final bool followsManagerMute;

  /// What mpv says the file is, read from mpv itself rather than from
  /// media_kit's track list, which can still be empty when the first picture
  /// arrives.
  NativePlayer? _native;
  String _mpvCodec = '';
  String _mpvContainer = '';
  StreamSubscription<void>? _paramsWatch;
  Timer? _poll;

  /// The engine's name and version, for the line on screen.
  static const String engineName = 'libmpv (media_kit 1.2.6)';

  /// What mpv is told before a file is opened. Software decoding stays: the
  /// box's own decoder refused a plain H.264 MP4, so the processor does the
  /// work and the settings are the ones that keep it alive on four weak cores.
  ///
  /// `framedrop=decoder` drops a frame the decoder is too slow for instead of
  /// letting the picture fall behind and jump; `vd-lavc-threads=2` leaves a
  /// core to the interface; `vd-lavc-fast` and `skiploopfilter=all` take the
  /// cheapest decode path; the two scalers stay bilinear and interpolation is
  /// off; and a file that is already on the card is not cached again.
  static const Map<String, String> lowPowerTuning = {
    'hwdec': 'no',
    'scale': 'bilinear',
    'dscale': 'bilinear',
    'correct-downscaling': 'no',
    'interpolation': 'no',
    'framedrop': 'decoder',
    'vd-lavc-threads': '2',
    'vd-lavc-fast': 'yes',
    'vd-lavc-skiploopfilter': 'all',
    'cache': 'no',
  };

  /// The manager's mute switch, for the whole screen: a new clip opens muted
  /// and every clip already open follows it, so the setting outlives a clip
  /// change without anyone re-sending it.
  static bool muted = false;

  static final List<EngineVideo> _open = [];

  /// Mutes or unmutes every clip on the screen, now and for the next one.
  static Future<void> applyMuted(bool value) async {
    muted = value;
    for (final video in _open.toList()) {
      await video._applyMute();
    }
  }

  static Future<EngineVideo> open(
    String path,
    String name, {
    required bool loop,
    bool followsManagerMute = true,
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
    final video = EngineVideo._(player, controller, path, name,
        followsManagerMute: followsManagerMute);
    final native = player.platform;
    video._native = native is NativePlayer ? native : null;
    _open.add(video);
    if (native is NativePlayer) {
      for (final entry in lowPowerTuning.entries) {
        await native.setProperty(entry.key, entry.value);
      }
    }
    await video._applyMute();
    if (loop) await player.setPlaylistMode(PlaylistMode.loop);
    await player.open(Media(path), play: true);
    // Again after the file is open: the picture must come up silent without
    // waiting for anyone to re-send the switch.
    await video._applyMute();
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

  /// Mute, not pause: the picture keeps moving and only the sound goes.
  Future<void> _applyMute() async {
    final native = _native;
    if (native == null) return;
    try {
      await native.setProperty(
          'mute', (followsManagerMute && muted) ? 'yes' : 'no');
    } on Object {
      // A player that is going away cannot be muted; the next one opens muted.
    }
  }

  Future<void> dispose() async {
    _open.remove(this);
    _poll?.cancel();
    await _paramsWatch?.cancel();
    await player.dispose();
  }
}
