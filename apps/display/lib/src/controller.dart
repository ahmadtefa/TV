import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One file in the playlist being prepared.
class DraftItem {
  DraftItem({
    required this.path,
    required this.name,
    required this.kind,
    required this.bytes,
    String? title,
    this.durationMs = 5000,
  }) : title = title ?? _titleFromName(name);

  final String path;
  final String name;
  final MediaKind kind;
  final int bytes;
  String title;
  int durationMs;

  String get file => name;

  static String _titleFromName(String name) {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  MediaItem toMediaItem() => MediaItem(
        file: file,
        kind: kind,
        title: title,
        durationMs: durationMs,
        bytes: bytes,
      );
}

/// Everything the display program does: find the screen, keep the playlist,
/// send it, and remember what was sent.
class DisplayController extends ChangeNotifier {
  static const Set<String> imageExtensions = {
    '.jpg', '.jpeg', '.png', '.webp', '.bmp',
  };
  static const Set<String> videoExtensions = {
    '.mp4', '.webm', '.mkv', '.mov',
  };
  static const int maxImageBytes = 25 * 1024 * 1024;
  static const int maxVideoBytes = 2 * 1024 * 1024 * 1024;

  SharedPreferences? _prefs;
  Timer? _scanTimer;
  Timer? _statusTimer;
  ScreenApi? _api;
  bool _disposed = false;

  List<KayanDevice> screens = [];
  KayanDevice? screen;
  ScreenStatus? status;
  String message = '';
  String pairingError = '';
  bool busy = false;
  double progress = 0;
  String progressLabel = '';

  List<DraftItem> items = [];
  LayoutSpec layout = LayoutSpec.presets[5];
  TickerConfig ticker = const TickerConfig(enabled: true, text: '');
  List<ScheduleSlot> schedule = [];
  PowerSchedule power = const PowerSchedule();
  List<SendLogEntry> log = [];
  String senderName = 'السكرتيرة';

  bool get connected => status != null;
  bool get paired => _api?.token != null;
  List<DraftItem> get images => items.where((item) => item.kind == MediaKind.image).toList();
  List<DraftItem> get videos => items.where((item) => item.kind == MediaKind.video).toList();

  Future<void> start() async {
    _prefs = await SharedPreferences.getInstance();
    senderName = _prefs?.getString('sender') ?? 'السكرتيرة';
    layout = LayoutSpec.presets.firstWhere(
      (preset) => preset.id == (_prefs?.getString('layout') ?? ''),
      orElse: () => LayoutSpec.presets[5],
    );
    final rawLog = _prefs?.getString('send_log');
    if (rawLog != null) {
      try {
        final decoded = jsonDecode(rawLog);
        if (decoded is List) {
          log = decoded
              .whereType<Map<Object?, Object?>>()
              .map((entry) => SendLogEntry.fromJson(entry.cast<String, Object?>()))
              .toList();
        }
      } on FormatException {
        log = [];
      }
    }
    await scan();
    _scanTimer = Timer.periodic(const Duration(seconds: 6), (_) => scan());
  }

  /// Looks for screens on the local network.
  Future<void> scan() async {
    final found = await KayanDiscovery.findScreen(
      timeout: const Duration(seconds: 2),
    );
    if (found == null || _disposed) return;
    final known = screens.any((existing) => existing.id == found.id);
    if (!known) {
      screens = [...screens, found];
      notifyListeners();
    }
    if (screen == null) {
      await selectScreen(found);
    }
  }

  Future<void> selectScreen(KayanDevice device) async {
    screen = device.copyWith(ip: device.ip);
    status = null;
    message = 'بجرّب أوصل للشاشة…';
    final token = _prefs?.getString('token_${device.id}');
    _api = ScreenApi(baseUri: device.baseUri, token: token);
    notifyListeners();
    _statusTimer?.cancel();
    _statusTimer = Timer.periodic(const Duration(seconds: 3), (_) => refreshStatus());
    await refreshStatus();
  }

  Future<void> refreshStatus() async {
    final api = _api;
    if (api == null) return;
    try {
      final fresh = await api.status();
      status = fresh;
      message = '';
    } on Object catch (error) {
      status = null;
      message = error is KayanProtocolException
          ? error.message
          : 'الشاشة مش بترد — اتأكد إنها على نفس الشبكة';
    }
    if (!_disposed) notifyListeners();
  }

  /// Pairs with the screen using the PIN shown on it.
  Future<bool> pair(String pin) async {
    final api = _api;
    final device = screen;
    if (api == null || device == null) return false;
    pairingError = '';
    try {
      final token = await api.pair(
        pin: pin,
        client: 'display',
        name: 'برنامج العرض',
      );
      await _prefs?.setString('token_${device.id}', token);
      await refreshStatus();
      notifyListeners();
      return true;
    } on KayanProtocolException catch (error) {
      pairingError = error.message;
      notifyListeners();
      return false;
    } on Object {
      pairingError = 'مش قادر أوصل للشاشة';
      notifyListeners();
      return false;
    }
  }

  /// Adds picked files, refusing what the screen cannot play.
  String addFiles(List<String> paths) {
    final refused = <String>[];
    for (final path in paths) {
      final name = path.split(Platform.pathSeparator).last;
      final extension = _extensionOf(name);
      final kind = imageExtensions.contains(extension)
          ? MediaKind.image
          : videoExtensions.contains(extension)
              ? MediaKind.video
              : null;
      if (kind == null) {
        refused.add('$name (صيغة مش مدعومة)');
        continue;
      }
      final file = File(path);
      final size = file.existsSync() ? file.lengthSync() : 0;
      if (kind == MediaKind.image && size > maxImageBytes) {
        refused.add('$name (أكبر من 25 ميجا)');
        continue;
      }
      if (kind == MediaKind.video && size > maxVideoBytes) {
        refused.add('$name (أكبر من 2 جيجا)');
        continue;
      }
      items = [
        ...items,
        DraftItem(path: path, name: name, kind: kind, bytes: size),
      ];
    }
    notifyListeners();
    return refused.isEmpty ? '' : 'مش هيتضاف: ${refused.join('، ')}';
  }

  static String _extensionOf(String name) {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot).toLowerCase();
  }

  void removeAt(int index) {
    if (index < 0 || index >= items.length) return;
    items = [...items]..removeAt(index);
    notifyListeners();
  }

  /// Moves a row where the list dropped it; [newIndex] is already adjusted.
  void moveItem(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= items.length) return;
    final copy = [...items];
    final moved = copy.removeAt(oldIndex);
    copy.insert(newIndex.clamp(0, copy.length), moved);
    items = copy;
    notifyListeners();
  }

  void reorder(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= items.length) return;
    final target = newIndex > oldIndex ? newIndex - 1 : newIndex;
    final copy = [...items];
    final moved = copy.removeAt(oldIndex);
    copy.insert(target.clamp(0, copy.length), moved);
    items = copy;
    notifyListeners();
  }

  void setDuration(int index, int milliseconds) {
    if (index < 0 || index >= items.length) return;
    items[index].durationMs = milliseconds.clamp(1000, 120000);
    notifyListeners();
  }

  void setTitle(int index, String title) {
    if (index < 0 || index >= items.length) return;
    items[index].title = title;
    notifyListeners();
  }

  void setLayout(LayoutSpec spec) {
    layout = spec;
    _prefs?.setString('layout', spec.id);
    notifyListeners();
  }

  void setTicker(String text) {
    ticker = TickerConfig(enabled: text.trim().isNotEmpty, text: text);
    notifyListeners();
  }

  void setSender(String name) {
    senderName = name.trim().isEmpty ? 'السكرتيرة' : name.trim();
    _prefs?.setString('sender', senderName);
    notifyListeners();
  }

  void setPower({bool? enabled, String? onTime, String? offTime}) {
    power = PowerSchedule(
      enabled: enabled ?? power.enabled,
      onTime: onTime ?? power.onTime,
      offTime: offTime ?? power.offTime,
      days: power.days,
    );
    notifyListeners();
  }

  void addScheduleSlot(ScheduleSlot slot) {
    schedule = [...schedule, slot];
    notifyListeners();
  }

  void removeScheduleSlot(String id) {
    schedule = schedule.where((slot) => slot.id != id).toList();
    notifyListeners();
  }

  PlaylistManifest buildManifest() {
    final now = DateTime.now();
    return PlaylistManifest(
      playlistId: 'pl-${now.millisecondsSinceEpoch}',
      mode: layout.mode,
      layout: layout,
      images: images.map((item) => item.toMediaItem()).toList(),
      videos: videos.map((item) => item.toMediaItem()).toList(),
      ticker: ticker,
      schedule: schedule,
      power: power,
      sentBy: senderName,
      sentAt: now,
    );
  }

  /// Uploads every file and applies the playlist. Returns an Arabic message
  /// for the user.
  Future<String> send() async {
    final api = _api;
    if (api == null) return 'مفيش شاشة متوصلة';
    if (!paired) return 'اربط الشاشة الأول بكود الـPIN';
    if (items.isEmpty) return 'ضيف صور أو فيديو الأول';
    if (layout.imageSlots > 0 && images.isEmpty) {
      return 'القالب المختار فيه صور، ومفيش صور في القائمة';
    }
    if (layout.videoSlots > 0 && videos.isEmpty) {
      return 'القالب المختار فيه فيديو، ومفيش فيديو في القائمة';
    }
    busy = true;
    progress = 0;
    message = '';
    notifyListeners();
    try {
      final total = items.fold<int>(0, (sum, item) => sum + item.bytes);
      var done = 0;
      for (final item in items) {
        progressLabel = 'ببعت ${item.name}';
        notifyListeners();
        final file = File(item.path);
        await api.uploadFile(item.name, file, onProgress: (sent, length) {
          final current = done + sent;
          progress = total == 0 ? 0 : current / total;
          notifyListeners();
        });
        done += item.bytes;
      }
      progressLabel = 'بطبّق العرض على الشاشة';
      notifyListeners();
      final result = await api.apply(buildManifest());
      await refreshStatus();
      _addLog(SendLogEntry(
        at: DateTime.now(),
        by: senderName,
        summary: 'أرسل ${items.length} ملف (${layout.label.isEmpty ? layout.id : layout.label})',
        ok: true,
        detail: 'مراجعة ${result.revision}',
      ));
      busy = false;
      progress = 1;
      progressLabel = '';
      notifyListeners();
      return 'تم الإرسال — الشاشة بتعرض الجديد';
    } on Object catch (error) {
      busy = false;
      progress = 0;
      progressLabel = '';
      final text = error is KayanProtocolException
          ? error.message
          : 'الإرسال وقف: $error';
      _addLog(SendLogEntry(
        at: DateTime.now(),
        by: senderName,
        summary: 'فشل إرسال',
        ok: false,
        detail: text,
      ));
      notifyListeners();
      return text;
    }
  }

  void _addLog(SendLogEntry entry) {
    log = [entry, ...log].take(50).toList();
    _prefs?.setString(
      'send_log',
      jsonEncode(log.map((item) => item.toJson()).toList()),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _scanTimer?.cancel();
    _statusTimer?.cancel();
    _api?.close();
    super.dispose();
  }
}
