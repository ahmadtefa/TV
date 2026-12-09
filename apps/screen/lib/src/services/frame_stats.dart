import 'dart:collection';
import 'dart:io';

import 'package:flutter/scheduler.dart';

/// How the screen is really drawing, measured on the device instead of guessed.
///
/// Flutter hands over the timing of every finished frame: how long its build
/// and its raster took. This keeps the last minute of them and answers three
/// questions: how many frames a second the screen is really drawing, how many
/// frames missed their slot, and how long the worst one took. The numbers are
/// printed in the kiosk window so a slow box can be measured where it stands.
///
/// It is deliberately not a [ChangeNotifier]: counting frames must never make
/// the screen rebuild, or the measurement would cause the stutter it reports.
class FrameStats {
  FrameStats({this.window = const Duration(seconds: 60)});

  /// How far back the numbers reach.
  final Duration window;

  /// One frame at 60 Hz. A frame over this missed its slot on screen.
  static const Duration budget = Duration(microseconds: 16667);

  final ListQueue<_FrameSample> _samples = ListQueue<_FrameSample>();
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void stop() {
    if (!_started) return;
    _started = false;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
  }

  void _onTimings(List<FrameTiming> timings) {
    final now = DateTime.now();
    for (final timing in timings) {
      _samples.add(_FrameSample(
        at: now,
        total: timing.buildDuration + timing.rasterDuration,
      ));
    }
    _trim(now);
  }

  void _trim(DateTime now) {
    final oldest = now.subtract(window);
    while (_samples.isNotEmpty && _samples.first.at.isBefore(oldest)) {
      _samples.removeFirst();
    }
  }

  int get frameCount => _samples.length;

  /// Frames a second over the window, from the timestamps of the frames
  /// themselves. Zero until there are enough of them to mean something.
  double get fps {
    if (_samples.length < 2) return 0;
    final span = _samples.last.at.difference(_samples.first.at).inMicroseconds;
    if (span <= 0) return 0;
    return (_samples.length - 1) * 1000000 / span;
  }

  /// Frames that took longer than their slot in the last window.
  int get janky {
    var count = 0;
    for (final sample in _samples) {
      if (sample.total > budget) count++;
    }
    return count;
  }

  /// The slowest frame in the window, in milliseconds.
  double get worstMs {
    var worst = Duration.zero;
    for (final sample in _samples) {
      if (sample.total > worst) worst = sample.total;
    }
    return worst.inMicroseconds / 1000;
  }

  /// The memory the app is holding, in megabytes.
  int get memoryMb => ProcessInfo.currentRss ~/ (1024 * 1024);

  /// The line the kiosk window prints.
  String get line {
    final memory = 'ذاكرة: $memoryMb ميجا';
    if (_samples.length < 2) return 'قياس الإطارات: لسه مفيش — $memory';
    return 'إطارات: ${fps.toStringAsFixed(0)}/ث — '
        '$janky ساقطة آخر دقيقة — '
        'أسوأ فريم ${worstMs.toStringAsFixed(0)} مللي — '
        '$memory';
  }
}

class _FrameSample {
  const _FrameSample({required this.at, required this.total});

  final DateTime at;
  final Duration total;
}
