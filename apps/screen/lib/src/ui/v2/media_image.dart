import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

/// One picture from the flash drive, decoded at the size it is drawn.
///
/// Two things keep a slow box from showing black between two pictures: the
/// picture is decoded at the size of its part (a 12 MP photo drawn in a 900 px
/// pane decodes to 900 px, not 4000, which is a few MB of memory instead of
/// fifty and a fraction of the decode time), and the picture that comes next is
/// decoded while this one is still on screen, so the swap needs no wait.
///
/// The decode size is only ever lowered, never raised: the width and height are
/// read from the file's own header first, and a picture that is already smaller
/// than its part is decoded at its own size.
class MediaImage extends StatefulWidget {
  const MediaImage({
    super.key,
    required this.path,
    this.nextPath,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.cacheWidth,
  });

  /// The picture on screen now.
  final String path;

  /// The picture that comes after it, decoded ahead of time when there is one.
  final String? nextPath;

  final BoxFit fit;
  final Alignment alignment;

  /// The width of the part in device pixels. The picture is decoded to this
  /// width when it is wider, and left alone when it is not.
  final int? cacheWidth;

  @override
  State<MediaImage> createState() => _MediaImageState();
}

class _MediaImageState extends State<MediaImage> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _precacheNext();
  }

  @override
  void didUpdateWidget(MediaImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        oldWidget.nextPath != widget.nextPath ||
        oldWidget.cacheWidth != widget.cacheWidth) {
      _precacheNext();
    }
  }

  /// Decodes the picture after this one into the image cache, so the swap
  /// later is a paint and not a decode.
  void _precacheNext() {
    final next = widget.nextPath;
    if (next == null || next.isEmpty || next == widget.path) return;
    if (!File(next).existsSync()) return;
    // Fire and forget: a picture that will not decode is skipped by its part.
    unawaited(
      precacheImage(_provider(next, widget.cacheWidth), context)
          .catchError((Object _) {}),
    );
  }

  @override
  Widget build(BuildContext context) => Image(
        image: _provider(widget.path, widget.cacheWidth),
        fit: widget.fit,
        alignment: widget.alignment,
        // Keep the picture already on screen while the next one decodes,
        // instead of dropping it and showing the black behind the part.
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (context, error, stack) => const SizedBox.shrink(),
      );
}

/// The provider for one file: resized down to [cacheWidth] when the file is
/// wider than that, and the plain file when it is not (or when its header
/// cannot be read).
ImageProvider _provider(String path, int? cacheWidth) {
  final file = File(path);
  final provider = FileImage(file);
  final target = cacheWidth;
  if (target == null || target <= 0) return provider;
  final size = ImageSize.of(file);
  if (size != null && size.width <= target) return provider;
  return ResizeImage.resizeIfNeeded(target, null, provider);
}

/// The width and height in a picture file's header, without decoding it.
///
/// Only the few bytes at the front of the file are read, so this costs nothing
/// next to a decode. PNG and JPEG cover everything the manager sends; anything
/// else returns null and is decoded at its own size.
class ImageSize {
  const ImageSize(this.width, this.height);

  final int width;
  final int height;

  static final Map<String, ImageSize?> _cache = {};

  static ImageSize? of(File file) {
    final path = file.path;
    if (_cache.containsKey(path)) return _cache[path];
    ImageSize? size;
    try {
      final bytes = _head(file);
      size = _png(bytes) ?? _jpeg(bytes);
    } on Object {
      size = null;
    }
    _cache[path] = size;
    return size;
  }

  static Uint8List _head(File file) {
    final handle = file.openSync();
    try {
      return handle.readSync(64 * 1024);
    } finally {
      handle.closeSync();
    }
  }

  static ImageSize? _png(Uint8List bytes) {
    if (bytes.length < 24) return null;
    const signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    for (var index = 0; index < signature.length; index++) {
      if (bytes[index] != signature[index]) return null;
    }
    final data = ByteData.sublistView(bytes);
    // The IHDR chunk sits right after the signature: length, type, then the
    // width and height as big-endian 32-bit numbers.
    return ImageSize(data.getUint32(16), data.getUint32(20));
  }

  static ImageSize? _jpeg(Uint8List bytes) {
    if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) return null;
    var index = 2;
    while (index + 9 < bytes.length) {
      if (bytes[index] != 0xFF) {
        index++;
        continue;
      }
      final marker = bytes[index + 1];
      // Start of frame markers carry the picture's size.
      final isFrame = marker >= 0xC0 &&
          marker <= 0xCF &&
          marker != 0xC4 &&
          marker != 0xC8 &&
          marker != 0xCC;
      final length = (bytes[index + 2] << 8) | bytes[index + 3];
      if (isFrame) {
        final height = (bytes[index + 5] << 8) | bytes[index + 6];
        final width = (bytes[index + 7] << 8) | bytes[index + 8];
        if (width > 0 && height > 0) return ImageSize(width, height);
        return null;
      }
      if (length < 2) return null;
      index += 2 + length;
    }
    return null;
  }
}
