import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';
import 'package:path_provider/path_provider.dart';

import 'device_channel.dart';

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

  /// True while the screen runs on the device's own storage because no flash
  /// drive is plugged in.
  bool get usingFallback => _fallback;

  bool get usbPresent => _root != null && !_fallback;
  String? get root => _root;
  int get freeBytes => _freeBytes;
  int get totalBytes => _totalBytes;
  String get error => _error;
  String get volumeLabel => _volume?.label ?? '';

  bool get spaceLow => _totalBytes > 0 && _freeBytes / _totalBytes < 0.1;

  Directory? get mediaDir => _root == null ? null : Directory('$_root/media');
  Directory? get incomingDir => _root == null ? null : Directory('$_root/incoming');

  /// Picks the flash drive: a removable volume with room on it, largest free
  /// space first. Falls back to the first volume that accepts writes.
  Future<void> refresh() async {
    final volumes = await _channel.volumes();
    StorageVolume? best;
    for (final volume in volumes) {
      if (volume.totalBytes <= 0) continue;
      final better = best == null ||
          (volume.removable && !best.removable) ||
          (volume.removable == best.removable && volume.freeBytes > best.freeBytes);
      if (better) best = volume;
    }
    if (best == null) {
      await _useFallback('الفلاشة مش راكبة — الشاشة شغالة على الذاكرة الداخلية');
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

  /// Keeps the screen working with its own storage when the flash drive is
  /// pulled out or the device refuses to mount it.
  Future<void> _useFallback(String reason) async {
    try {
      final base = await getApplicationSupportDirectory();
      final root = Directory('${base.path}/KayanTV');
      await Directory('${root.path}/media').create(recursive: true);
      await Directory('${root.path}/incoming').create(recursive: true);
      _root = root.path;
      _volume = null;
      _fallback = true;
      _freeBytes = 0;
      _totalBytes = 0;
      _error = reason;
    } on Object catch (error) {
      _root = null;
      _volume = null;
      _fallback = false;
      _freeBytes = 0;
      _totalBytes = 0;
      _error = 'مفيش مكان أكتب عليه: $error';
    }
    notifyListeners();
  }

  File fileFor(String name) => File('${_root ?? ''}/media/$name');

  /// Writes one upload to the incoming folder. The file only moves into
  /// `media/` when a manifest that names it is applied.
  Future<void> saveUpload(String name, Stream<List<int>> data) async {
    final incoming = incomingDir;
    if (incoming == null) {
      throw StateError('الفلاشة مش راكبة');
    }
    await incoming.create(recursive: true);
    final partial = File('${incoming.path}/$name.part');
    final sink = partial.openWrite();
    try {
      await sink.addStream(data);
    } finally {
      await sink.close();
    }
    await partial.rename('${incoming.path}/$name');
  }

  /// Applies a manifest: files it names move to `media/`, anything else on
  /// the flash drive is deleted, and the free space is read again.
  Future<PushResult> apply(PlaylistManifest manifest) async {
    final media = mediaDir;
    final incoming = incomingDir;
    if (media == null || incoming == null) {
      throw StateError('الفلاشة مش راكبة');
    }
    final wanted = manifest.allItems.map((item) => item.file).toSet();
    final saved = <String>[];
    final deleted = <String>[];

    for (final item in manifest.allItems) {
      final target = File('${media.path}/${item.file}');
      final source = File('${incoming.path}/${item.file}');
      if (await source.exists()) {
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
