import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_screen/src/ui/v2/media_image.dart';

/// What one picture costs to put on the screen, measured, not guessed.
///
/// Run it by hand:
///   flutter test tool/decode_bench_test.dart
///
/// The "full" number is what the screen did before: decode the camera file at
/// its own size. The "display" number decodes the same file at the width of the
/// part it is drawn in.
void main() {
  test('decode cost of one picture', () async {
    final file = File(Platform.environment['KAYAN_BENCH_PHOTO'] ?? '/tmp/photo-4000.jpg');
    if (!file.existsSync()) {
      // ignore: avoid_print
      print('BENCH no photo at ${file.path}');
      return;
    }
    final bytes = file.readAsBytesSync();

    final header = Stopwatch()..start();
    final size = ImageSize.of(file);
    header.stop();

    Future<double> decode(int? width) async {
      final runs = <double>[];
      for (var round = 0; round < 3; round++) {
        final watch = Stopwatch()..start();
        final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
        final codec = width == null
            ? await ui.instantiateImageCodecWithSize(buffer)
            : await ui.instantiateImageCodecWithSize(
                buffer,
                getTargetSize: (int w, int h) => ui.TargetImageSize(width: width),
              );
        final frame = await codec.getNextFrame();
        watch.stop();
        runs.add(watch.elapsedMicroseconds / 1000);
        frame.image.dispose();
        codec.dispose();
      }
      runs.sort();
      return runs[1];
    }

    Future<double> coldThenWarm() async {
      final provider = ResizeImage.resizeIfNeeded(960, null, FileImage(file));
      Future<void> once() {
        final watch = Stopwatch()..start();
        final done = Completer<void>();
        final stream = provider.resolve(ImageConfiguration.empty);
        late final ImageStreamListener listener;
        listener = ImageStreamListener((info, _) {
          watch.stop();
          stream.removeListener(listener);
          if (!done.isCompleted) done.complete();
        }, onError: (Object error, StackTrace? stack) {
          if (!done.isCompleted) done.complete();
        });
        stream.addListener(listener);
        return done.future;
      }

      final coldWatch = Stopwatch()..start();
      await once();
      coldWatch.stop();
      final warmWatch = Stopwatch()..start();
      await once();
      warmWatch.stop();
      // ignore: avoid_print
      print('BENCH swap_cold_ms=${coldWatch.elapsedMicroseconds / 1000} '
          'swap_warm_ms=${warmWatch.elapsedMicroseconds / 1000}');
      return 0;
    }

    await coldThenWarm();
    final full = await decode(null);
    final display = await decode(960);
    final source = size ?? const ImageSize(0, 0);
    final fullMb = source.width * source.height * 4 / (1024 * 1024);
    final displayMb = 960 * (source.height * 960 / source.width) * 4 / (1024 * 1024);

    // ignore: avoid_print
    print('BENCH file=${file.path} bytes=${bytes.length} '
        'size=${source.width}x${source.height} header_us=${header.elapsedMicroseconds}');
    // ignore: avoid_print
    print('BENCH full_decode_ms=${full.toStringAsFixed(1)} '
        'display_decode_ms=${display.toStringAsFixed(1)} '
        'full_ram_mb=${fullMb.toStringAsFixed(1)} display_ram_mb=${displayMb.toStringAsFixed(1)}');
  });
}
