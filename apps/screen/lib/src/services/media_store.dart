import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

import 'device_channel.dart';
import 'video_check.dart';

/// Keeps the media on the USB flash drive that stays plugged into the screen.
///
/// Layout inside the chosen volume:
/// `KayanTV/media/<file>`   the files the screen plays
/// `KayanTV/incoming/<file>`  uploads that arrived and are not applied yet
class MediaStore extends ChangeNotifier {
  MediaStore(this._channel);

  final DeviceChannel _channel;

  StorageVolume? _volume;
  String? _root;
  int _freeBytes = 0;
  int _totalBytes = 0;
  String _error = '';

  bool _fallback = false;
  List<StorageVolume> _scanned = const [];

  /// True while the screen runs on the device's own storage because no flash
  /// drive is plugged in.
  bool get usingFallback => _fallback;

  bool get usbPresent => _root != null && !_fallback;
  String? get root => _root;
  int get freeBytes => _freeBytes;
  int get totalBytes => _totalBytes;
  String get error => _error;
  String get volumeLabel => _volume?.label ?? '';

  /// Every storage volume the Android side reported on the last scan, writable
  /// or not. This is what the diagnostics panel prints, so a flash drive the
  /// system mounts but the app cannot write to is visible instead of silent.
  List<StorageVolume> get scanned => _scanned;

  /// One line per volume, for the diagnostics panel behind the kiosk window.
  List<String> get diagnostics => diagnosticsFor(_scanned, _root);

  /// The lines the diagnostics panel prints: the folder the content is in, then
  /// every volume Android reported with its path and whether it can be written
  /// to. A drive that is mounted read-only says so here instead of failing
  /// silently.
  static List<String> diagnosticsFor(List<StorageVolume> volumes, String? root) {
    final lines = <String>['مكان المحتوى الحالي: ${_ltr(root ?? '—')}'];
    if (volumes.isEmpty) {
      lines.add('الشاشة مش شايفة أي مكان تخزين.');
      return lines;
    }
    for (final volume in volumes) {
      final kind = volume.removable ? 'فلاشة' : 'ذاكرة الجهاز';
      final access = volume.writable ? 'قابلة للكتابة' : 'مش قابلة للكتابة';
      final label = volume.label.isEmpty ? volume.uuid : volume.label;
      lines.add('$kind ${_ltr(label)} — ${_ltr(volume.displayPath)} — $access');
    }
    return lines;
  }

  /// A path is written left to right even inside an Arabic line, or the
  /// leading slash jumps to the wrong end of it.
  static String _ltr(String value) => '\u202A$value\u202C';

  /// A short line for the status bar: how many places the screen can see.
  String get volumeSummary =>
      _scanned.isEmpty ? 'مش شايفة أي مكان تخزين' : 'شايفة ${_scanned.length} مكان تخزين';

  /// Picks the flash drive: a writable removable volume with room on it,
  /// largest free space first. The screen's own memory is never chosen, even
  /// when it is the only writable place: everything the manager sends belongs
  /// on the flash drive that stays in the screen, and a file that quietly
  /// landed inside the device would be invisible to whoever swaps the drive.
  static StorageVolume? pickBest(List<StorageVolume> volumes) {
    StorageVolume? best;
    for (final volume in volumes) {
      if (!volume.removable) continue;
      if (!volume.writable || volume.path.isEmpty) continue;
      if (volume.totalBytes <= 0) continue;
      final better = best == null || volume.freeBytes > best.freeBytes;
      if (better) best = volume;
    }
    return best;
  }

  bool get spaceLow => _totalBytes > 0 && _freeBytes / _totalBytes < 0.1;

  Directory? get mediaDir => _root == null ? null : Directory('$_root/media');
  Directory? get incomingDir => _root == null ? null : Directory('$_root/incoming');

  /// Where the company logo the manager sends lives. It sits outside `media/`
  /// so applying a playlist never deletes it.
  Directory? get brandDir => _root == null ? null : Directory('$_root/brand');

  /// The logo file the manager sent, or null when the screen keeps the logo
  /// that ships inside the app.
  File? brandLogo(String file) {
    if (file.trim().isEmpty) return null;
    final dir = brandDir;
    if (dir == null) return null;
    return File('${dir.path}/$file');
  }

  /// Saves a logo image the manager sent and returns its file name.
  Future<String> saveBrandLogo(String name, Stream<List<int>> data) async {
    final dir = brandDir;
    if (dir == null) throw StateError('الفلاشة مش راكبة');
    await dir.create(recursive: true);
    final file = File('${dir.path}/$name');
    final sink = file.openWrite();
    try {
      await sink.addStream(data);
    } finally {
      await sink.close();
    }
    return name;
  }

  /// Picks the flash drive: a removable volume with room on it, largest free
  /// space first. Falls back to the first volume that accepts writes.
  Future<void> refresh() async {
    final volumes = await _channel.volumes();
    _scanned = volumes;
    final best = pickBest(volumes);
    if (best == null) {
      await _useFallback(noFlashReason);
      return;
    }
    final root = Directory('${best.path}/KayanTV');
    try {
      await Directory('${root.path}/media').create(recursive: true);
      await Directory('${root.path}/incoming').create(recursive: true);
    } on FileSystemException catch (error) {
      await _useFallback('مش قادر أكتب على الفلاشة: ${error.osError?.message ?? ''}');
      return;
    }
    _volume = best;
    _root = root.path;
    _fallback = false;
    final (free, total) = await _channel.spaceOf(best.path);
    _freeBytes = free;
    _totalBytes = total;
    _error = '';
    notifyListeners();
  }

  /// What the screen says when there is no flash drive to write to.
  static const String noFlashReason =
      'الفلاشة مش راكبة — الشاشة مش بتخزن على الذاكرة الداخلية';

  /// No flash drive means no storage. The screen says so plainly instead of
  /// quietly keeping the manager's files inside the device.
  Future<void> _useFallback(String reason) async {
    _root = null;
    _volume = null;
    _fallback = true;
    _freeBytes = 0;
    _totalBytes = 0;
    _error = reason;
    notifyListeners();
  }

  File fileFor(String name) => File('${_root ?? ''}/media/$name');

  /// Writes one upload to the incoming folder. The file only moves into
  /// `media/` when a manifest that names it is applied.
  Future<void> saveUpload(String name, Stream<List<int>> data) async {
    final incoming = incomingDir;
    if (incoming == null) {
      throw StateError(noFlashReason);
    }
    await incoming.create(recursive: true);
    final partial = File('${incoming.path}/$name.part');
    final sink = partial.openWrite();
    try {
      await sink.addStream(data);
    } finally {
      await sink.close();
    }
    try {
      await VideoCheck.check(partial, name);
    } on MediaRejected {
      await partial.delete();
      rethrow;
    }
    await partial.rename('${incoming.path}/$name');
  }

  /// Applies a manifest: files it names move to `media/`, anything else on
  /// the flash drive is deleted, and the free space is read again.
  Future<PushResult> apply(PlaylistManifest manifest) async {
    final media = mediaDir;
    final incoming = incomingDir;
    if (media == null || incoming == null) {
      throw StateError(noFlashReason);
    }
    final wanted = manifest.allItems.map((item) => item.file).toSet();
    final saved = <String>[];
    final deleted = <String>[];

    for (final item in manifest.allItems) {
      final target = File('${media.path}/${item.file}');
      final source = File('${incoming.path}/${item.file}');
      if (await source.exists()) {
        await VideoCheck.check(source, item.file);
        if (await target.exists()) await target.delete();
        await source.rename(target.path);
        saved.add(item.file);
      } else if (!await target.exists()) {
        throw StateError('الملف ${item.file} مش موجود على الشاشة');
      }
    }

    await for (final entity in media.list()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (wanted.contains(name)) continue;
      await entity.delete();
      deleted.add(name);
    }
    await for (final entity in incoming.list()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (wanted.contains(name)) continue;
      await entity.delete();
    }

    await refresh();
    return PushResult(
      revision: manifest.revision,
      appliedAt: DateTime.now(),
      savedFiles: saved,
      deletedFiles: deleted,
      freeBytes: _freeBytes,
    );
  }
}
