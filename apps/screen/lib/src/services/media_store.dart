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

  /// Where the content lives right now, in the one value the manager reads
  /// instead of inferring it from [usbPresent].
  StorageMode get storageMode {
    if (_root == null) return StorageMode.none;
    return _fallback ? StorageMode.internal : StorageMode.flash;
  }

  /// Why the screen has nowhere to write, in Arabic. Empty in every state but
  /// [StorageMode.none].
  String get storageReason => _root == null ? _error : '';

  /// True while the content lives on the screen's own storage because no flash
  /// drive is plugged in. The screen plays from here exactly as it plays from
  /// the drive, with no red box and no message of its own.
  bool get onDeviceStorage => _root != null && _fallback;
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

  /// A short line for the status bar: where the content is, and how many places
  /// the screen can see.
  String get volumeSummary {
    if (_root == null) return 'مفيش مكان تخزين';
    final where = _fallback ? 'من ذاكرة الشاشة' : 'من الفلاشة';
    return '$where · شايفة ${_scanned.length} مكان تخزين';
  }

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

  /// Where the content is right now, in one line for the status bar.
  String get storageLine => switch (true) {
        _ when _root == null => 'مفيش مكان تخزين',
        _ when !_fallback => 'المحتوى على الفلاشة',
        _ => 'المحتوى على ذاكرة الشاشة',
      };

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

  /// The device's own storage: the volume Android keeps for the app, used while
  /// no flash drive is plugged in.
  static StorageVolume? pickDevice(List<StorageVolume> volumes) {
    for (final volume in volumes) {
      if (volume.removable) continue;
      if (!volume.writable || volume.path.isEmpty) continue;
      return volume;
    }
    return null;
  }

  /// Chooses where the content lives: the flash drive when one is plugged in
  /// and accepts writes, otherwise the screen's own storage. A drive that is
  /// mounted but read-only is passed over for the next candidate instead of
  /// stopping the screen.
  Future<void> refresh() async {
    final volumes = await _channel.volumes();
    _scanned = volumes;
    final flash = pickBest(volumes);
    final device = pickDevice(volumes);
    final candidates = <({StorageVolume volume, bool fallback})>[
      if (flash != null) (volume: flash, fallback: false),
      if (device != null && device.path != flash?.path)
        (volume: device, fallback: true),
    ];
    if (candidates.isEmpty) {
      await _useFallback(noStorageReason);
      return;
    }
    String lastError = '';
    for (final candidate in candidates) {
      final root = Directory('${candidate.volume.path}/KayanTV');
      try {
        await Directory('${root.path}/media').create(recursive: true);
        await Directory('${root.path}/incoming').create(recursive: true);
      } on FileSystemException catch (error) {
        lastError = error.osError?.message ?? '';
        continue;
      }
      _volume = candidate.volume;
      _root = root.path;
      _fallback = candidate.fallback;
      final (free, total) = await _channel.spaceOf(candidate.volume.path);
      _freeBytes = free;
      _totalBytes = total;
      _error = '';
      notifyListeners();
      return;
    }
    await _useFallback(
        'مش قادر أكتب على أي مكان تخزين${lastError.isEmpty ? '' : ': $lastError'}');
  }

  /// What the screen says when neither the flash drive nor the device storage
  /// accepts writes.
  static const String noStorageReason =
      'مفيش مكان تخزين الشاشة قادرة تكتب عليه';

  /// Nowhere to write at all. The screen says so plainly instead of failing
  /// silently.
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
      throw StateError(noStorageReason);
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
      throw StateError(noStorageReason);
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
