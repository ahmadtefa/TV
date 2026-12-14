import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'slot_player.dart';
import 'video_engine.dart';

/// Runs the parts of the screen. Every part is a [SlotPlayer] with its own
/// files and its own clock; the controller only keeps them together, freezes
/// them for a manager call, and answers "what is on screen now".
class PlaybackController extends ChangeNotifier {
  PlaybackController({required this.fileFor});

  /// Where a media file name lives on the flash drive.
  final File Function(String name) fileFor;

  PlaylistManifest _manifest = PlaylistManifest.empty;
  List<SlotPlayer> _slots = const [];
  Timer? _ticker;
  bool _suspended = false;
  String _error = '';

  /// Moves with the clip, for the thin bar over the video.
  ///
  /// Deliberately not [notifyListeners]: a tick redraws one line instead of
  /// rebuilding the whole screen. Rebuilding four times a second took the
  /// processor the software decoder needed and showed up as a stuttering
  /// picture on the box.
  final ValueNotifier<double> progressTick = ValueNotifier<double>(0);

  PlaylistManifest get manifest => _manifest;
  List<SlotPlayer> get slots => _slots;
  bool get suspended => _suspended;
  String get error => _error;

  /// The manifest's own lists, kept for the older panes and the display app.
  List<MediaItem> get images => _manifest.images;
  List<MediaItem> get videos => _manifest.videos;

  bool get showImages => _manifest.mode != PlayMode.video;
  bool get showVideo => _manifest.mode != PlayMode.images;

  SlotPlayer? get firstVideoSlot {
    for (final slot in _slots) {
      if (slot.spec.kind == SlotKind.video) return slot;
    }
    return null;
  }

  VideoController? get videoController => firstVideoSlot?.controller;

  int get imageWindowStart => 0;

  MediaItem? get currentImage => images.isEmpty ? null : images.first;

  MediaItem? get currentVideo {
    final slot = firstVideoSlot;
    final name = slot?.file;
    if (name == null) return null;
    for (final item in videos) {
      if (item.file == name) return item;
    }
    return MediaItem(file: name, kind: MediaKind.video);
  }

  /// What is playing now, for the status bar and the display app.
  String get nowTitle {
    if (_suspended) return 'العرض متوقف مؤقتاً';
    for (final slot in _slots) {
      final name = slot.file;
      if (name == null || name.isEmpty) continue;
      for (final item in [...images, ...videos]) {
        if (item.file == name && item.title.isNotEmpty) return item.title;
      }
      return name;
    }
    return 'مفيش ملفات على الشاشة';
  }

  String get nextTitle {
    final slot = _slots.isEmpty ? null : _slots.first;
    if (slot == null || slot.spec.files.length < 2) return '';
    final next = slot.spec.files[(slot.index + 1) % slot.spec.files.length];
    return next;
  }

  MediaKind get nowKind {
    for (final slot in _slots) {
      if (slot.file != null) return slot.spec.kind == SlotKind.video ? MediaKind.video : MediaKind.image;
    }
    return MediaKind.image;
  }

  /// 0..1 through the item that is showing, for the progress line.
  double get progress {
    final slot = _slots.isEmpty ? null : _slots.first;
    if (slot == null) return 0;
    if (slot.spec.kind == SlotKind.video) {
      final video = slot.video;
      if (video == null) return 0;
      final total = video.duration.inMilliseconds;
      if (total <= 0) return 0;
      return (video.position.inMilliseconds / total).clamp(0.0, 1.0);
    }
    final total = slot.spec.intervalMs;
    if (total <= 0) return 0;
    return (slot.positionMs / total).clamp(0.0, 1.0);
  }

  /// The manager's title for a file, or null when it sent none.
  String? titleOf(String file) {
    for (final item in [...images, ...videos]) {
      if (item.file == file && item.title.isNotEmpty) return item.title;
    }
    return null;
  }

  /// Every file the parts could not play, once each, for the line on screen.
  List<String> get brokenFiles {
    final out = <String>{};
    for (final slot in _slots) {
      out.addAll(slot.brokenFiles);
    }
    return out.toList();
  }

  /// The first file a part is supposed to show that is not on the flash
  /// drive. That part stays black, so the status line names the file instead
  /// of leaving a black rectangle without a word.
  String? get missingFile {
    for (final slot in _slots) {
      if (!slot.missing) continue;
      final name = slot.file;
      if (name != null && name.isNotEmpty) return name;
    }
    return null;
  }

  /// The newest video problem in any part: file, the player's text, when.
  /// Null when nothing has gone wrong.
  ({String file, String reason, DateTime at})? get lastPlayerError {
    ({String file, String reason, DateTime at})? best;
    for (final slot in _slots) {
      final at = slot.lastErrorAt;
      if (at == null) continue;
      if (best == null || at.isAfter(best.at)) {
        best = (file: slot.lastErrorFile, reason: slot.lastErrorReason, at: at);
      }
    }
    return best;
  }

  /// Why each broken file failed, the player's own text, once per file.
  Map<String, String> get brokenReasons {
    final out = <String, String>{};
    for (final slot in _slots) {
      slot.brokenReasons.forEach((name, reason) {
        if (reason.isNotEmpty || !out.containsKey(name)) out[name] = reason;
      });
    }
    return out;
  }

  /// Every part, for the status the manager reads.
  List<SlotNowPlaying> nowPlaying() => [
        for (final slot in _slots)
          if (!slot.isEmpty) slot.nowPlaying(),
      ];

  Future<void> applyManifest(PlaylistManifest manifest) async {
    _manifest = manifest;
    // Before anything opens: the clips that follow this manifest come up with
    // the manager's mute setting, and the ones already on screen follow it.
    await EngineVideo.applyMuted(manifest.muteVideo);
    _error = '';
    await _restart();
  }

  Future<void> _restart() async {
    await _closeSlots();
    final specs = _manifest.effectiveSlots;
    // The first video part in the manager's order carries the sound switch;
    // every other video part is silent, so two clips never talk at once.
    final next = <SlotPlayer>[];
    var videoTaken = false;
    for (final spec in specs) {
      final firstVideo = spec.kind == SlotKind.video && !videoTaken;
      if (spec.kind == SlotKind.video) videoTaken = true;
      next.add(SlotPlayer(
        spec: spec,
        fileFor: fileFor,
        onNeedsRedraw: notifyListeners,
        followsManagerMute: firstVideo,
      ));
    }
    _slots = next;
    _ticker?.cancel();
    _ticker = Timer.periodic(
        const Duration(milliseconds: 250), (_) => progressTick.value = progress);
    for (final slot in _slots) {
      if (_suspended) continue;
      await slot.start();
    }
    notifyListeners();
  }

  /// Called when a manager calls: every part freezes where it is.
  Future<void> suspend() async {
    if (_suspended) return;
    _suspended = true;
    for (final slot in _slots) {
      await slot.pause();
    }
    notifyListeners();
  }

  /// Back to normal after the call is answered or times out.
  Future<void> resume() async {
    if (!_suspended) return;
    _suspended = false;
    for (final slot in _slots) {
      await slot.resume();
    }
    notifyListeners();
  }

  Future<void> _closeSlots() async {
    final old = _slots;
    _slots = const [];
    for (final slot in old) {
      slot.dispose();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    progressTick.dispose();
    for (final slot in _slots) {
      slot.dispose();
    }
    _slots = const [];
    super.dispose();
  }
}
