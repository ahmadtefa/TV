import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';
import 'package:video_player/video_player.dart';

/// Runs the two channels of the screen: the images on the right and the video
/// on the left. They loop for ever and never stop between items; a manager
/// call is the only thing that pauses them.
class PlaybackController extends ChangeNotifier {
  PlaybackController({required this.fileFor});

  /// Where a media file name lives on the flash drive.
  final File Function(String name) fileFor;

  PlaylistManifest _manifest = PlaylistManifest.empty;
  VideoPlayerController? _video;
  Timer? _imageTimer;
  Timer? _ticker;
  int _imageIndex = 0;
  int _videoIndex = 0;
  bool _suspended = false;
  DateTime _imageStarted = DateTime.now();
  String _error = '';

  PlaylistManifest get manifest => _manifest;
  List<MediaItem> get images => _manifest.images;
  List<MediaItem> get videos => _manifest.videos;
  bool get suspended => _suspended;
  String get error => _error;
  VideoPlayerController? get videoController => _video;

  bool get showImages => _manifest.mode != PlayMode.video;
  bool get showVideo => _manifest.mode != PlayMode.images;

  /// Where the visible window of images starts.
  int get imageWindowStart => _imageIndex;

  MediaItem? get currentImage =>
      images.isEmpty ? null : images[_imageIndex % images.length];

  MediaItem? get currentVideo =>
      videos.isEmpty ? null : videos[_videoIndex % videos.length];

  /// What is playing now, for the status bar and the display app.
  String get nowTitle {
    if (_suspended) return 'العرض متوقف مؤقتاً';
    if (showVideo && currentVideo != null) {
      return currentVideo!.title.isNotEmpty ? currentVideo!.title : currentVideo!.file;
    }
    if (showImages && currentImage != null) {
      return currentImage!.title.isNotEmpty ? currentImage!.title : currentImage!.file;
    }
    return 'مفيش ملفات على الشاشة';
  }

  String get nextTitle {
    if (!showVideo || videos.length < 2) return '';
    final next = videos[(_videoIndex + 1) % videos.length];
    return next.title.isNotEmpty ? next.title : next.file;
  }

  MediaKind get nowKind =>
      showVideo && currentVideo != null ? MediaKind.video : MediaKind.image;

  /// 0..1 through the item that is showing.
  double get progress {
    if (showVideo && _video != null && _video!.value.isInitialized) {
      final total = _video!.value.duration.inMilliseconds;
      if (total > 0) {
        return (_video!.value.position.inMilliseconds / total).clamp(0.0, 1.0);
      }
    }
    final image = currentImage;
    if (showImages && image != null && image.durationMs > 0) {
      final elapsed = DateTime.now().difference(_imageStarted).inMilliseconds;
      return (elapsed / image.durationMs).clamp(0.0, 1.0);
    }
    return 0;
  }

  Future<void> applyManifest(PlaylistManifest manifest) async {
    _manifest = manifest;
    _imageIndex = 0;
    _videoIndex = 0;
    _error = '';
    await _restart();
  }

  /// Starts (or restarts) both channels from the first item.
  Future<void> _restart() async {
    await _closeVideo();
    _imageTimer?.cancel();
    _ticker?.cancel();
    _imageIndex = 0;
    _videoIndex = 0;
    _imageStarted = DateTime.now();
    if (showVideo && videos.isNotEmpty) {
      await _openVideo(_videoIndex);
    }
    _scheduleImage();
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) => notifyListeners());
    notifyListeners();
  }

  Future<void> _openVideo(int index) async {
    if (videos.isEmpty) return;
    final item = videos[index % videos.length];
    final file = fileFor(item.file);
    if (!await file.exists()) {
      _error = 'ملف الفيديو ${item.file} مش موجود على الفلاشة';
      notifyListeners();
      return;
    }
    final controller = VideoPlayerController.file(file);
    try {
      await controller.initialize();
    } on Exception {
      _error = 'مش قادر أشغل الفيديو ${item.file}';
      await controller.dispose();
      notifyListeners();
      return;
    }
    await controller.setLooping(videos.length == 1);
    controller.addListener(_onVideoTick);
    _video = controller;
    _error = '';
    if (!_suspended) await controller.play();
    notifyListeners();
  }

  void _onVideoTick() {
    final controller = _video;
    if (controller == null || !controller.value.isInitialized) return;
    if (_suspended) return;
    if (videos.length <= 1) return;
    final value = controller.value;
    final total = value.duration.inMilliseconds;
    if (total <= 0) return;
    if (value.position.inMilliseconds >= total - 250 && !value.isPlaying) {
      unawaited(_nextVideo());
    }
  }

  Future<void> _nextVideo() async {
    if (videos.isEmpty) return;
    _videoIndex = (_videoIndex + 1) % videos.length;
    await _closeVideo();
    await _openVideo(_videoIndex);
  }

  void _scheduleImage() {
    _imageTimer?.cancel();
    final item = currentImage;
    if (!showImages || item == null || _suspended) return;
    _imageStarted = DateTime.now();
    final duration = Duration(milliseconds: item.durationMs.clamp(1000, 600000));
    _imageTimer = Timer(duration, () {
      _imageIndex = (_imageIndex + 1) % images.length;
      _imageStarted = DateTime.now();
      _scheduleImage();
      notifyListeners();
    });
  }

  /// Called when a manager calls: both channels freeze where they are.
  Future<void> suspend() async {
    if (_suspended) return;
    _suspended = true;
    _imageTimer?.cancel();
    await _video?.pause();
    notifyListeners();
  }

  /// Back to normal after the call is answered or times out.
  Future<void> resume() async {
    if (!_suspended) return;
    _suspended = false;
    if (showVideo && _video != null) {
      await _video!.play();
    }
    _scheduleImage();
    notifyListeners();
  }

  Future<void> _closeVideo() async {
    final controller = _video;
    _video = null;
    if (controller == null) return;
    controller.removeListener(_onVideoTick);
    await controller.dispose();
  }

  @override
  void dispose() {
    _imageTimer?.cancel();
    _ticker?.cancel();
    unawaited(_closeVideo());
    super.dispose();
  }
}
