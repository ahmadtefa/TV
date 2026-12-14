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

  /// The last uploads the screen refused, by name, and why. Bounded so a
  /// screen that runs for months does not grow a list of every bad file.
  final Map<String, String> _rejected = {};
  static const int _rejectedKept = 20;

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

  /// A flash drive that is in the port but cannot be written to. The screen
  /// used to say «مفيش فلاشة» for this too, which sent the person looking for a
  /// drive that was already plugged in.
  StorageVolume? get blockedFlash {
    for (final volume in _scanned) {
      if (!volume.removable) continue;
      if (!volume.writable || volume.path.isEmpty) return volume;
    }
    return null;
  }

  /// One line about the storage that is not a failure, for the status bar and
  /// the manager. Empty when there is nothing worth saying.
  String get storageNote {
    final blocked = blockedFlash;
    if (blocked == null) return '';
    final label = blocked.label.isEmpty ? blocked.uuid : blocked.label;
    return 'الفلاشة ${_ltr(label)} راكبة بس مش قادرة أكتب عليها';
  }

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
    if (dir == null) {
      throw const ScreenRejection(
        error: 'مفيش مكان تخزين على الشاشة تكتب عليه الشعار دلوقتي.',
        fix: 'تركيب فلاشة في مدخل الشاشة ثم إعادة إرسال الشعار.',
      );
    }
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
    final usable = [
      for (final volume in volumes)
        if (!volume.removable && volume.writable && volume.path.isNotEmpty)
          volume,
    ];
    if (usable.isEmpty) return null;
    // The screen's own storage is always the same folder. Android does not
    // promise an order for the volumes it reports, so the shortest path wins:
    // otherwise two scans can answer with two folders and the content moves
    // out from under a push that is in flight.
    usable.sort((a, b) => a.path.length != b.path.length
        ? a.path.length.compareTo(b.path.length)
        : a.path.compareTo(b.path));
    return usable.first;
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
      final blocked = blockedFlash;
      await _useFallback(blocked == null
          ? noStorageReason
          : 'الفلاشة راكبة في الشاشة بس مش قادرة أكتب عليها، '
              'ومفيش مكان تخزين تاني.');
      return;
    }
    // The folder the screen is already on stays, as long as the first choice
    // is still the same kind of place: a scan that lists the same volumes in
    // another order must not move the content while the manager is sending it.
    // A flash drive that came in or went out is a real change and still wins.
    if (_root != null) {
      final wanted = candidates.first.fallback;
      final here = candidates.indexWhere(
          (c) => c.fallback == wanted && '${c.volume.path}/KayanTV' == _root);
      if (here > 0) candidates.insert(0, candidates.removeAt(here));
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

  /// The panel is 1280×720. A bigger clip is played and may stutter, so the
  /// manager is told its real size instead of the screen refusing it.
  static String? oversizeWarning(String file, int? width, int? height) {
    if (width == null || height == null) return null;
    if (width <= 0 || height <= 0) return null;
    if (width * height <= 1280 * 720) return null;
    return 'الفيديو $file مقاسه $width×$height وممكن يتقطع على الشاشة. '
        'المقاس اللي بيشتغل بسلاسة 1280×720.';
  }

  /// How long an upload the show did not name is kept in `incoming/` before it
  /// is cleared away. Long enough for a manager that edits the playlist after
  /// sending, short enough that a forgotten upload does not sit on the drive
  /// for ever.
  static const Duration staleUploadAge = Duration(hours: 6);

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

  /// Every folder the screen could have written an upload to, other than the
  /// one it is on now.
  List<String> get _otherRoots {
    final roots = <String>[];
    for (final volume in _scanned) {
      if (volume.path.isEmpty) continue;
      final root = '${volume.path}/KayanTV';
      if (root == _root || roots.contains(root)) continue;
      roots.add(root);
    }
    return roots;
  }

  /// An upload that landed on the other storage before the screen moved, or
  /// under the name the manager sent it with when the show names it with a
  /// suffix added.
  Future<File?> _findUpload(String name) async {
    for (final root in _otherRoots) {
      for (final folder in const ['incoming', 'media']) {
        final file = File('$root/$folder/$name');
        if (await file.exists()) return file;
      }
    }
    return await _sameFileOtherName(name);
  }

  /// The name with every invisible formatting character taken out: the bidi
  /// marks and isolates, zero-width characters and soft hyphens, and the
  /// whitespace around it.
  ///
  /// The manager builds a file name inside an Arabic sentence, and an RTL mark
  /// that travels with it leaves a name that looks identical on screen while
  /// the file on the card carries no such mark. The screen then answers that a
  /// file it is holding is missing, which is what happened with
  /// `IMG_2221.MOV-1797085366746290`: the very name in the refusal was in the
  /// list the same refusal printed.
  static String cleanName(String name) {
    final buffer = StringBuffer();
    for (final rune in name.runes) {
      final invisible = (rune >= 0x200B && rune <= 0x200F) ||
          (rune >= 0x202A && rune <= 0x202E) ||
          (rune >= 0x2066 && rune <= 0x2069) ||
          rune == 0xFEFF ||
          rune == 0x00AD;
      if (invisible) continue;
      buffer.writeCharCode(rune);
    }
    return buffer.toString().trim();
  }

  /// A file name without the send stamp the manager puts on it, such as
  /// `IMG_2221.MOV-1797085366746290`. The stamp is the send time in
  /// microseconds, so the same file can arrive under a different name on every
  /// attempt while the show keeps the name it was given.
  static String baseName(String name) =>
      cleanName(name).replaceFirst(RegExp(r'-\d{6,}$'), '');

  /// The same file under a name with another send stamp, or under a name that
  /// carries an invisible character the show's name does not. The manager
  /// uploads `IMG_2221.MOV-1797085366746290` and a show can name it with the
  /// stamp of its own attempt; the two names are one file.
  ///
  /// Only a single candidate is accepted. Two files that differ only in their
  /// stamp would be a guess between two videos, and the screen says it does not
  /// have the file instead of playing the wrong one.
  Future<File?> _sameFileOtherName(String name) async {
    final wanted = baseName(name);
    final matches = <File>[];
    Future<void> scan(Directory dir) async {
      if (!await dir.exists()) return;
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final other = entity.uri.pathSegments.last;
        if (other == name || other.endsWith('.part')) continue;
        final cleaned = cleanName(other);
        if (cleaned != name && baseName(cleaned) != wanted) continue;
        if (matches.any((file) => file.path == entity.path)) continue;
        matches.add(entity);
      }
    }

    for (final dir in [incomingDir, mediaDir]) {
      if (dir != null) await scan(dir);
    }
    for (final root in _otherRoots) {
      for (final folder in const ['incoming', 'media']) {
        await scan(Directory('$root/$folder'));
      }
    }
    if (matches.length != 1) return null;
    return matches.first;
  }

  /// What to do about a file the show names and the screen does not have, said
  /// with the names the screen does have so the mismatch is visible instead of
  /// being guessed at.
  Future<String> _missingFix(String name) async {
    final have = <String>[];
    for (final dir in [incomingDir, mediaDir]) {
      if (dir == null || !await dir.exists()) continue;
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final file = entity.uri.pathSegments.last;
        if (file.endsWith('.part')) continue;
        if (!have.contains(file)) have.add(file);
      }
    }
    final where = _ltr(_root ?? 'مفيش مكان تخزين');
    final why = _rejectedWhy(name);
    final hint = _videoHint(name);
    final hidden = _hiddenNameNote(name, have);
    if (have.isEmpty) {
      return 'الشاشة مفيهاش أي ملف في $where. '
          'ابعت الملف $name تاني من «برنامج المدير» وبعدها ابعت العرض.'
          '$hidden$why$hint';
    }
    return 'الشاشة عندها في $where: ${have.join('، ')}. '
        'ابعت العرض بأسماء الملفات دي، أو ابعت $name تاني وبعدها ابعت العرض.'
        '$hidden$why$hint';
  }

  /// Says it out loud when the name the show asked for matches files the
  /// screen holds once the send stamp and the invisible characters are gone:
  /// the names look the same, and the reason none was chosen is that more than
  /// one matched.
  String _hiddenNameNote(String name, List<String> have) {
    final wanted = baseName(name);
    final same = <String>[];
    for (final other in have) {
      if (other == name) continue;
      if (baseName(other) != wanted) continue;
      same.add(other);
    }
    if (same.isEmpty) return '';
    final hidden = same.any((other) => cleanName(other) != other);
    final why = hidden
        ? 'والفرق إن فيهم حروف مخفية (علامة اتجاه أو مسافة)'
        : 'ونفس الاسم بعد شيل لاحقة الإرسال';
    final names = same.map((other) => '«$other»').join('، ');
    return ' وفيه على الشاشة $names — $why، وأكتر من ملف فالشاشة مااختارتش '
        'واحد فيهم لوحدها. امسح الملفات الزيادة أو ابعت العرض بالاسم الصح.';
  }

  /// The reason the screen refused this very file when it arrived, if it did.
  /// A video the screen cannot decode never lands, so the show that names it
  /// would otherwise be told only that the file is missing.
  String _rejectedWhy(String name) {
    final wanted = baseName(name);
    for (final entry in _rejected.entries) {
      if (entry.key == name || baseName(entry.key) == wanted) {
        return ' والرفع اترفض قبل كده: ${entry.value}';
      }
    }
    return '';
  }

  /// The reminder a video needs when nothing was refused here: the screen
  /// plays H.264 only, so a phone video is the usual reason it never arrives.
  String _videoHint(String name) {
    if (kindFromName(name) != MediaKind.video) return '';
    return ' ولو الفيديو من موبايل (HEVC أو H.265) لازم يتحوّل H.264 '
        '‏8 بت بمقاس 1280×720 قبل الإرسال.';
  }

  /// Every file the screen holds: the ones a show plays and the ones the
  /// manager sent that no show names yet.
  ///
  /// The manager confirms an upload by reading this list, so an upload that
  /// arrived has to appear here at once. Listing only `media/` is what made a
  /// push stop with «الشاشة مش شايفة الملف» after the file had been received:
  /// an upload lands in `incoming/` and only moves to `media/` when a show
  /// names it.
  Future<List<MediaFileInfo>> listFiles(
      [Map<String, MediaKind> known = const {}]) async {
    final out = <MediaFileInfo>[];
    final seen = <String>{};
    for (final dir in [mediaDir, incomingDir]) {
      if (dir == null || !await dir.exists()) continue;
      final pending = dir.path == incomingDir?.path;
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (name.endsWith('.part')) continue;
        if (!seen.add(name)) continue;
        try {
          final stat = await entity.stat();
          out.add(MediaFileInfo(
            file: name,
            bytes: stat.size,
            kind: known[name] ?? kindFromName(name),
            pending: pending,
          ));
        } on FileSystemException {
          // A file that vanished mid-listing is simply not there any more.
        }
      }
    }
    out.sort((a, b) => a.file.compareTo(b.file));
    return out;
  }

  /// The kind a file name implies, for a file no show has named yet. The send
  /// stamp comes off first, or a video sent as `IMG_2221.MOV-1797…` would be
  /// listed as a picture.
  static MediaKind kindFromName(String name) {
    final lower = baseName(name).toLowerCase();
    const videoEndings = ['.mp4', '.mov', '.m4v', '.mkv', '.webm', '.avi'];
    return videoEndings.any(lower.endsWith) ? MediaKind.video : MediaKind.image;
  }

  File fileFor(String name) => File('${_root ?? ''}/media/$name');

  /// Writes one upload to the incoming folder. The file only moves into
  /// `media/` when a manifest that names it is applied.
  Future<void> saveUpload(String rawName, Stream<List<int>> data) async {
    // A name that arrives with a bidi mark or a stray space is stored without
    // it, so the file on the card can always be found by its plain name.
    final name = cleanName(rawName);
    final incoming = incomingDir;
    if (incoming == null) {
      throw ScreenRejection(
        error: noStorageReason,
        fix: 'تركيب فلاشة في مدخل الشاشة ثم إعادة الإرسال.',
      );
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
    } on MediaRejected catch (rejected) {
      await partial.delete();
      // Kept so a show that names this file afterwards can say why the screen
      // refused it, instead of only that it is not there.
      _rejected[name] = rejected.reason;
      while (_rejected.length > _rejectedKept) {
        _rejected.remove(_rejected.keys.first);
      }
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
      throw ScreenRejection(
        error: noStorageReason,
        fix: 'تركيب فلاشة في مدخل الشاشة ثم إعادة إرسال العرض.',
      );
    }
    final wanted =
        manifest.allItems.map((item) => cleanName(item.file)).toSet();
    final saved = <String>[];
    final deleted = <String>[];
    final warnings = <String>[];

    for (final item in manifest.allItems) {
      // The name the file is stored under, with the invisible characters the
      // show's name may carry taken out.
      final file = cleanName(item.file);
      final target = File('${media.path}/$file');
      var source = File('${incoming.path}/$file');
      if (!await source.exists()) {
        // The screen can move between the flash drive and its own storage
        // between the upload and the show. The file the manager just sent is
        // still there, in the same folder on the other place, so the show is
        // carried out instead of being refused for a file that is present.
        source = await _findUpload(file) ?? source;
      }
      if (await source.exists()) {
        await VideoCheck.check(source, file);
        // A clip bigger than the panel plays and may stutter. Said, never
        // refused: the person sending it decides.
        final info = await VideoCheck.read(source);
        final warning = oversizeWarning(file, info?.width, info?.height);
        if (warning != null) warnings.add(warning);
        if (await target.exists()) await target.delete();
        try {
          await source.rename(target.path);
        } on FileSystemException {
          // Two volumes cannot be renamed across; the file is copied instead.
          await source.copy(target.path);
          await source.delete();
        }
        saved.add(item.file);
      } else if (!await target.exists()) {
        throw ScreenRejection(
          error: 'الملف ${item.file} مش موجود على الشاشة.',
          fix: await _missingFix(item.file),
        );
      }
    }

    await for (final entity in media.list()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (wanted.contains(name)) continue;
      await entity.delete();
      deleted.add(name);
    }
    // An upload the show does not name is kept for a while instead of being
    // deleted at once: a manager that sends its files first and then edits the
    // playlist applies a show that names some of them, and the next show names
    // the rest. Deleting the rest here is what made the second show fail with
    // «الملف … مش موجود على الشاشة» for a file the screen had just taken.
    final cutoff = DateTime.now().subtract(staleUploadAge);
    await for (final entity in incoming.list()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (wanted.contains(name)) continue;
      try {
        if ((await entity.stat()).modified.isAfter(cutoff)) continue;
      } on FileSystemException {
        continue;
      }
      await entity.delete();
    }

    await refresh();
    return PushResult(
      revision: manifest.revision,
      appliedAt: DateTime.now(),
      savedFiles: saved,
      deletedFiles: deleted,
      freeBytes: _freeBytes,
      warnings: warnings,
    );
  }
}
