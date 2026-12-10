import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'video_engine.dart';

/// One part of the screen playing its own files on its own clock.
///
/// Every slot is independent: a slot that is told to repeat stays on its first
/// file, a slot that is told to advance moves to the next file when its time is
/// up, and no slot waits for another. Nothing here ever stops on its own: a
/// missing file is skipped, a broken one is skipped after a short attempt, and a
/// slot with nothing to show keeps its place empty.
class SlotPlayer extends ChangeNotifier {
  SlotPlayer({
    required this.spec,
    required this.fileFor,
    this.onNeedsRedraw,
    this.followsManagerMute = true,
  });

  final SlotSpec spec;

  /// Where a media file name lives on the flash drive.
  final File Function(String name) fileFor;

  /// Called when the file on show changes, so the screen can rebuild.
  final VoidCallback? onNeedsRedraw;

  /// True for the one video part that carries the manager's sound switch. Every
  /// other video part on the screen stays silent.
  final bool followsManagerMute;

  int _index = 0;
  DateTime? _startedAt;
  Timer? _imageTimer;
  EngineVideo? _video;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  bool _disposed = false;
  final Set<String> _skipped = {};

  /// The player's own error text for each file that failed, as it came.
  final Map<String, String> _errors = {};
  bool _missing = false;

  /// The newest thing that went wrong with a video in this part: which file,
  /// the player's own text, and when. Empty until something does.
  String lastErrorFile = '';
  String lastErrorReason = '';
  DateTime? lastErrorAt;
  Timer? _stallTimer;
  DateTime? _stallAt;

  void _noteError(String file, String reason) {
    lastErrorFile = file;
    lastErrorReason = reason.trim().isEmpty ? 'السبب مش معروف' : reason;
    lastErrorAt = DateTime.now();
    onNeedsRedraw?.call();
    notifyListeners();
  }

  int get index => _index;
  DateTime? get startedAt => _startedAt;
  /// The engine's video output for this part, for the widget that draws it.
  VideoController? get controller => _video?.controller;

  /// The video open in this part, or null when it shows a picture.
  EngineVideo? get video => _video;
  bool get isEmpty => spec.files.isEmpty;

  /// True when the file this part should be showing is not on the flash drive.
  /// The part stays black and the other parts keep playing.
  bool get missing => _missing;
  String? get file => spec.fileAt(_index);

  /// True when the current file is a video that the player accepted.
  bool get hasVideo => _video != null;

  /// Files this part gave up on: the player refused them, or they broke while
  /// playing. The screen names them instead of staying silently black.
  List<String> get brokenFiles => _skipped.toList();

  /// True when this video part has tried and has nothing to show: the file is
  /// not on the flash drive, or every file in it was refused. The screen writes
  /// the file name on the part instead of leaving it black.
  /// True when the clip is open but has not drawn a single frame eight seconds
  /// after it started. The part says so over the black instead of staying
  /// silent, and the clip keeps trying: the text goes away the moment it moves.
  bool get videoStalled {
    final video = _video;
    final at = _stallAt;
    if (video == null || at == null) return false;
    if (video.position > Duration.zero) return false;
    return DateTime.now().difference(at) >= const Duration(seconds: 8);
  }

  bool get videoFailed =>
      spec.kind == SlotKind.video &&
      !isEmpty &&
      _video == null &&
      (_missing || _skipped.length >= spec.files.length);

  /// Why each broken file failed: the real exception text, whole. A file with
  /// no text (an older failure path) maps to an empty string.
  Map<String, String> get brokenReasons =>
      {for (final name in _skipped) name: _errors[name] ?? ''};

  /// How far the current item got, in milliseconds.
  int get positionMs {
    final video = _video;
    if (video != null) {
      return video.position.inMilliseconds;
    }
    final at = _startedAt;
    if (at == null) return 0;
    return DateTime.now().difference(at).inMilliseconds;
  }

  /// Starts the clock. Safe to call more than once.
  Future<void> start() async {
    if (_disposed || isEmpty) return;
    await _openCurrent();
  }

  /// Stops everything, for a manager call or a live session.
  Future<void> pause() async {
    _imageTimer?.cancel();
    _imageTimer = null;
    await _video?.player.pause();
  }

  /// Carries on from where it stopped.
  Future<void> resume() async {
    if (_disposed) return;
    final video = _video;
    if (video != null) {
      await video.player.play();
      _startedAt = DateTime.now();
      return;
    }
    _startCurrentImageTimer();
  }

  Future<void> _openCurrent() async {
    final name = file;
    if (name == null) return;
    _imageTimer?.cancel();
    _videoWatchdog?.cancel();
    if (_disposed) return;
    // A missing file leaves the part black instead of moving it on: the
    // manager is told which file is missing and the rest of the screen is
    // unaffected.
    if (!fileFor(name).existsSync()) {
      await _closeVideo();
      if (_disposed) return;
      _missing = true;
      _startedAt = DateTime.now();
      onNeedsRedraw?.call();
      notifyListeners();
      return;
    }
    _missing = false;
    _startedAt = DateTime.now();
    if (spec.kind == SlotKind.video) {
      // The video is opened without touching the one on screen: the part keeps
      // showing the old clip until the new one is ready (see [_openVideo]).
      await _openVideo(name);
    } else {
      await _closeVideo();
      if (_disposed) return;
      _startCurrentImageTimer();
    }
    onNeedsRedraw?.call();
    notifyListeners();
  }

  void _startCurrentImageTimer() {
    _imageTimer?.cancel();
    _imageTimer = Timer(Duration(milliseconds: spec.intervalMs), _advance);
  }

  Future<void> _openVideo(String name) async {
    final file = fileFor(name);
    await _closeVideo();
    if (_disposed) return;
    EngineVideo next;
    try {
      next = await EngineVideo.open(
        file.path,
        name,
        loop: spec.play == SlotMode.repeat,
        followsManagerMute: followsManagerMute,
      );
    } on Object catch (error) {
      final reason = describePlayerError(error);
      debugPrint('video $name failed: $reason');
      _skipBroken(name, reason);
      return;
    }
    if (_disposed) {
      await next.dispose();
      return;
    }
    _video = next;
    _stallAt = DateTime.now();
    // mpv reports what went wrong on its own stream: the text is kept whole
    // for the line on the screen, and a clip that never produced a picture is
    // dropped by the stall timer below.
    _subscriptions.add(next.errors.listen((message) {
      if (!identical(_video, next)) return;
      final text = message.trim();
      _noteError(name, text.isEmpty ? 'mpv: خطأ من غير نص' : text);
    }));
    _subscriptions.add(next.completed.listen((done) {
      if (!done || !identical(_video, next)) return;
      if (spec.play == SlotMode.repeat) return;
      _advance();
    }));
    // A clip that opens and never draws a frame throws nothing. Eight seconds
    // after play, a clip that has not moved is written down, so the screen says
    // so instead of staying black without a word.
    _stallTimer?.cancel();
    _stallTimer = Timer(const Duration(seconds: 8), () {
      if (_disposed || !identical(_video, next)) return;
      if (next.position == Duration.zero && !next.finished) {
        _noteError(name, 'المشغّل فتح الملف بس ماعرضش ولا فريم بعد 8 ثواني');
      }
    });
    // A clip that ends is the slot's own cue to move on. The watchdog covers a
    // player that never reports the end.
    _videoWatchdog?.cancel();
    if (spec.play != SlotMode.repeat) {
      final length = next.duration;
      _videoWatchdog = Timer(
        (length == Duration.zero ? const Duration(seconds: 60) : length) +
            const Duration(seconds: 5),
        _advance,
      );
    }
    onNeedsRedraw?.call();
    notifyListeners();
  }

  Future<void> _closeVideo() async {
    _stallTimer?.cancel();
    _stallTimer = null;
    _stallAt = null;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    final video = _video;
    _video = null;
    if (video == null) return;
    await video.dispose();
  }

  Timer? _videoWatchdog;

  void _advance() {
    if (_disposed) return;
    _imageTimer?.cancel();
    _videoWatchdog?.cancel();
    _index = spec.nextIndex(_index);
    unawaited(_openCurrent());
  }

  void _skipBroken(String name, [String reason = '']) {
    if (name.isNotEmpty && reason.isNotEmpty) _errors[name] = reason;
    if (name.isNotEmpty) _noteError(name, reason);
    _skip(name);
  }

  /// Drops a file that will not play and moves to the next one, without ever
  /// spinning on the same broken file.
  void _skip(String name) {
    if (name.isEmpty) return;
    _skipped.add(name);
    if (_skipped.length >= spec.files.length) {
      // Everything in this slot failed: keep the place empty instead of
      // looping on files that do not work.
      _index = 0;
      _imageTimer?.cancel();
      onNeedsRedraw?.call();
      notifyListeners();
      return;
    }
    _advance();
  }

  /// What the manager sees in `nowPlaying`.
  SlotNowPlaying nowPlaying() => SlotNowPlaying(
        slotId: spec.id,
        file: file ?? '',
        index: _index,
        count: spec.files.length,
        positionMs: positionMs,
        startedAt: _startedAt?.toUtc().toIso8601String() ?? '',
        missing: _missing,
      );

  @override
  void dispose() {
    _disposed = true;
    _stallTimer?.cancel();
    _imageTimer?.cancel();
    _videoWatchdog?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    final video = _video;
    _video = null;
    if (video != null) unawaited(video.dispose());
    super.dispose();
  }
}

/// The player's error as text: a platform error keeps its code and message,
/// anything else keeps its own description. Whole, never cut.
String describePlayerError(Object error) {
  if (error is PlatformException) {
    final message = error.message ?? '';
    final details = error.details == null ? '' : '\n${error.details}';
    return '${error.code}: $message$details'.trim();
  }
  final text = error.toString().trim();
  return text.isEmpty ? error.runtimeType.toString() : text;
}

/// One short line for the red bar. A known failure gets a plain name; an
/// unknown one gets its error code, or its first line when that line is short.
/// The whole text is always in the diagnostics window, so nothing is lost.
String shortPlayerError(String reason) {
  final lower = reason.toLowerCase();
  if (lower.trim().isEmpty) return '';
  if (lower.contains('hevc') || lower.contains('h265')) {
    return 'HEVC مش مدعوم';
  }
  if (lower.contains('exceeds_capabilities')) {
    return 'أكبر من قدرة الشاشة';
  }
  if (lower.contains('unsupported') || lower.contains('unrecognized')) {
    return 'صيغة غير مدعومة';
  }
  if (lower.contains('audio') && lower.contains('decoder')) {
    return 'الصوت مش مدعوم';
  }
  if (lower.contains('filenotfound') || lower.contains('source error')) {
    return 'الملف مش مقروء';
  }
  if (lower.contains('decoder') || lower.contains('mediacodec')) {
    return 'الشاشة مش قادرة تفك الفيديو';
  }
  for (final line in reason.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    if (trimmed.length <= 60) return trimmed;
    final colon = trimmed.indexOf(':');
    return colon > 0 && colon <= 40 ? trimmed.substring(0, colon) : 'فشل التشغيل';
  }
  return '';
}
