import 'dart:io';
import 'dart:typed_data';

import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

/// What the header of an MP4 says about its first video track.
class VideoInfo {
  const VideoInfo({
    required this.codec,
    required this.width,
    required this.height,
    this.profile,
  });

  /// The sample entry name: `avc1`, `hvc1`, `av01`, `vp09` and so on.
  final String codec;
  final int width;
  final int height;

  /// The H.264 profile number (66 baseline, 77 main, 100 high, 110 high 10).
  final int? profile;
}

/// Reads an MP4 header and refuses a video the screen cannot play, naming the
/// reason, before the file is ever applied. Only the header is read, so the
/// check costs a few kilobytes however big the file is.
class VideoCheck {
  const VideoCheck._();

  static const _containers = {'moov', 'trak', 'mdia', 'minf', 'stbl'};
  static const _mp4Endings = ['.mp4', '.m4v', '.mov'];
  static const _otherEndings = ['.mkv', '.webm', '.avi'];

  /// The biggest picture the screen decodes smoothly, in pixels.
  static const maxPixels = 1920 * 1088;

  /// Throws [MediaRejected] when [file] is a video the screen will not play.
  /// Pictures and files that are not videos pass.
  static Future<void> check(File file, String name) async {
    final lower = name.toLowerCase();
    if (_otherEndings.any(lower.endsWith)) {
      throw MediaRejected(
        file: name,
        code: 'container',
        reason: 'الفيديو $name صيغته غير مدعومة (mkv/webm/avi). '
            'الشاشة بتشغّل MP4 بس.',
        fix: 'حوّله إلى MP4 بكودك H.264 وبروفايل High أو Main، 8 بت، '
            'بمقاس 1280×720. شاشة العرض 720p، فأي مقاس أكبر بيتصغّر عليها '
            'وبياخد مجهود زيادة من المعالج.',
      );
    }
    if (!_mp4Endings.any(lower.endsWith)) return;
    final VideoInfo? info;
    try {
      info = await read(file);
    } on FileSystemException {
      throw MediaRejected(
        file: name,
        code: 'unreadable',
        reason: 'الفيديو $name ماقدرتش أقراه من الفلاشة.',
        fix: 'ابعته تاني.',
      );
    }
    if (info == null) {
      throw MediaRejected(
        file: name,
        code: 'unreadable',
        reason: 'الفيديو $name ملف MP4 ناقص أو تالف (مفيش بيانات فيديو '
            'في الهيدر).',
        fix: 'حوّله إلى MP4 بكودك H.264 وابعته تاني.',
      );
    }
    const fix = 'حوّله إلى H.264 بروفايل High، 8 بت، بمقاس 1280×720، '
        'مع faststart. شاشة العرض 720p، فأي مقاس أكبر بيتصغّر عليها وبياخد '
        'مجهود زيادة من المعالج.';
    final isAvc = info.codec == 'avc1' || info.codec == 'avc3';
    if (!isAvc) {
      final label = switch (info.codec) {
        'hvc1' || 'hev1' => 'HEVC (H.265)',
        'av01' => 'AV1',
        'vp09' => 'VP9',
        _ => info.codec,
      };
      throw MediaRejected(
        file: name,
        code: 'codec',
        reason: 'الفيديو $name بكودك $label والشاشة بتشغّل H.264 بس.',
        fix: fix,
      );
    }
    final profile = info.profile;
    if (profile != null && profile > 100) {
      throw MediaRejected(
        file: name,
        code: 'tenBit',
        reason: 'الفيديو $name H.264 بروفايل $profile (10 بت أو 4:2:2) '
            'والشاشة بتشغّل 8 بت بس.',
        fix: fix,
      );
    }
    if (info.width * info.height > maxPixels) {
      throw MediaRejected(
        file: name,
        code: 'size',
        reason: 'الفيديو $name مقاسه ${info.width}×${info.height} '
            'وده أكبر من 1920×1080.',
        fix: fix,
      );
    }
  }

  /// Reads the first video track, or null when the header has none.
  static Future<VideoInfo?> read(File file) async {
    final raf = await file.open();
    try {
      final length = await raf.length();
      final info = await _walk(raf, 0, length, 0);
      return info;
    } finally {
      await raf.close();
    }
  }

  static Future<VideoInfo?> _walk(
    RandomAccessFile raf,
    int start,
    int end,
    int depth,
  ) async {
    var pos = start;
    while (pos + 8 <= end) {
      await raf.setPosition(pos);
      final head = await raf.read(16);
      if (head.length < 8) return null;
      final data = ByteData.sublistView(Uint8List.fromList(head));
      var size = data.getUint32(0);
      final type = String.fromCharCodes(head.sublist(4, 8));
      var headerSize = 8;
      if (size == 1 && head.length >= 16) {
        size = data.getUint64(8);
        headerSize = 16;
      } else if (size == 0) {
        size = end - pos;
      }
      if (size < headerSize) return null;
      final boxEnd = pos + size > end ? end : pos + size;
      if (_containers.contains(type) && depth < 6) {
        final found = await _walk(raf, pos + headerSize, boxEnd, depth + 1);
        if (found != null) return found;
      } else if (type == 'stsd') {
        final found = await _sampleEntry(raf, pos + headerSize, boxEnd);
        if (found != null) return found;
      }
      pos = boxEnd;
    }
    return null;
  }

  /// The `stsd` box: 4 bytes of version, 4 of count, then sample entries.
  static Future<VideoInfo?> _sampleEntry(
    RandomAccessFile raf,
    int start,
    int end,
  ) async {
    final entry = start + 8;
    if (entry + 86 > end) return null;
    await raf.setPosition(entry);
    final bytes = await raf.read(end - entry > 4096 ? 4096 : end - entry);
    if (bytes.length < 86) return null;
    final data = ByteData.sublistView(Uint8List.fromList(bytes));
    final codec = String.fromCharCodes(bytes.sublist(4, 8));
    const video = {'avc1', 'avc3', 'hvc1', 'hev1', 'av01', 'vp09', 'mp4v',
        'vp08', 'dvh1', 'dvhe', 'apch', 'apcn'};
    if (!video.contains(codec)) return null;
    final width = data.getUint16(32);
    final height = data.getUint16(34);
    int? profile;
    for (var i = 86; i + 5 < bytes.length; i++) {
      if (bytes[i] == 0x61 &&
          bytes[i + 1] == 0x76 &&
          bytes[i + 2] == 0x63 &&
          bytes[i + 3] == 0x43 &&
          i + 5 < bytes.length) {
        profile = bytes[i + 5];
        break;
      }
    }
    return VideoInfo(
      codec: codec,
      width: width,
      height: height,
      profile: profile,
    );
  }
}
