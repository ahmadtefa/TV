import 'dart:convert';

/// Version of the wire protocol. Bumped only on breaking changes.
const int kProtocolVersion = 1;

/// Default TCP port of the screen's HTTP + WebSocket server.
const int kDefaultHttpPort = 47800;

/// Default UDP port used for discovery broadcasts.
const int kDefaultDiscoveryPort = 47801;

/// Broadcast magic string that marks a packet as ours.
const String kDiscoveryMagic = 'tv';

/// Default on-screen name of the reception screen.
const String kDefaultScreenName = 'سكرتاريا كيان';

/// What the screen shows: images only, video only, or both side by side.
enum PlayMode {
  images('images'),
  video('video'),
  both('both');

  const PlayMode(this.wire);

  /// Value used in JSON.
  final String wire;

  static PlayMode fromWire(String? value) => switch (value) {
        'images' => PlayMode.images,
        'video' => PlayMode.video,
        _ => PlayMode.both,
      };

  /// Arabic label used in both apps.
  String get labelAr => switch (this) {
        PlayMode.images => 'صور',
        PlayMode.video => 'فيديو',
        PlayMode.both => 'الاتنين',
      };
}

/// Kind of a media file.
enum MediaKind {
  image('image'),
  video('video');

  const MediaKind(this.wire);

  final String wire;

  static MediaKind fromWire(String? value) =>
      value == 'video' ? MediaKind.video : MediaKind.image;
}

/// A command the screen cannot carry out, said the way the manager shows it:
/// the Arabic cause and what to do about it.
///
/// Thrown instead of a bare `StateError`, because the manager prints the
/// exception's own text and a screen that answers `Bad state: ...` tells the
/// person in front of it nothing.
class ScreenRejection implements Exception {
  const ScreenRejection({required this.error, this.fix = ''});

  /// What went wrong, in Arabic, ready to show.
  final String error;

  /// What to do about it, in Arabic. Empty when there is nothing to do.
  final String fix;

  Map<String, Object?> toJson() =>
      {'ok': false, 'error': error, 'fix': fix};

  @override
  String toString() => error;
}

/// Where the screen keeps the content it plays right now.
///
/// `usbPresent` alone cannot answer this: a screen with no flash drive that is
/// playing from its own memory and a screen with nowhere to write are both
/// `usbPresent: false`. The manager reads this instead of guessing.
enum StorageMode {
  /// The flash drive that stays plugged into the screen.
  flash('flash'),

  /// The screen's own storage, used while no flash drive is plugged in. The
  /// screen takes new content here exactly as it does on the drive.
  internal('internal'),

  /// No writable place at all: the screen cannot take new content, and
  /// `storageReason` says why.
  none('none');

  const StorageMode(this.wire);

  /// Value used in JSON.
  final String wire;

  static StorageMode fromWire(String? value) => switch (value) {
        'flash' => StorageMode.flash,
        'internal' => StorageMode.internal,
        _ => StorageMode.none,
      };

  /// Arabic label used in both apps.
  String get labelAr => switch (this) {
        StorageMode.flash => 'الفلاشة',
        StorageMode.internal => 'ذاكرة الشاشة',
        StorageMode.none => 'مفيش مكان تخزين',
      };
}

/// A device on the LAN (screen, display app, manager app, secretary app).
class KayanDevice {
  const KayanDevice({
    required this.id,
    required this.name,
    this.role = 'screen',
    this.protocol = kProtocolVersion,
    this.version = '',
    this.ip = '',
    this.port = kDefaultHttpPort,
    this.model = '',
  });

  final String id;
  final String name;
  final String role;
  final int protocol;
  final String version;
  final String ip;
  final int port;
  final String model;

  bool get isScreen => role == 'screen';

  Uri get baseUri => Uri.parse('http://$ip:$port');

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'role': role,
        'protocol': protocol,
        'version': version,
        'ip': ip,
        'port': port,
        'model': model,
      };

  factory KayanDevice.fromJson(Map<String, Object?> json) => KayanDevice(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        role: json['role'] as String? ?? 'screen',
        protocol: (json['protocol'] as num?)?.toInt() ?? 0,
        version: json['version'] as String? ?? '',
        ip: json['ip'] as String? ?? '',
        port: (json['port'] as num?)?.toInt() ?? kDefaultHttpPort,
        model: json['model'] as String? ?? '',
      );

  KayanDevice copyWith({
    String? ip,
    int? port,
    String? name,
    String? version,
  }) =>
      KayanDevice(
        id: id,
        name: name ?? this.name,
        role: role,
        protocol: protocol,
        version: version ?? this.version,
        ip: ip ?? this.ip,
        port: port ?? this.port,
        model: model,
      );

  @override
  String toString() => 'KayanDevice($name, $ip:$port)';
}

/// What a slot of the layout shows: images or a video.
enum SlotKind {
  images('images'),
  video('video');

  const SlotKind(this.wire);

  final String wire;

  static SlotKind fromWire(String? value) =>
      value == 'video' ? SlotKind.video : SlotKind.images;
}

/// What a slot does when the current file's time is up.
enum SlotMode {
  /// Advance to the next file, wrapping to the first after the last one.
  next('next'),

  /// Stay on the first file and repeat it forever.
  repeat('repeat');

  const SlotMode(this.wire);

  final String wire;

  static SlotMode fromWire(String? value) =>
      value == 'repeat' ? SlotMode.repeat : SlotMode.next;
}

/// How a file fills its slot.
enum SlotFit {
  /// Fill the slot and crop what does not fit. No empty bands.
  cover('cover'),

  /// Show the whole file and leave the background visible.
  contain('contain');

  const SlotFit(this.wire);

  final String wire;

  static SlotFit fromWire(String? value) {
    // Case and spacing are the manager's business, not a reason to ignore the
    // choice: "Contain", " contain " and "CONTAIN" all mean the same thing.
    final clean = (value ?? '').trim().toLowerCase();
    return clean == 'contain' ? SlotFit.contain : SlotFit.cover;
  }
}

/// One part of the screen: its own files, its own order, its own behaviour.
///
/// The manager picks the parts; the screen never guesses how many pictures to
/// show at once. A slot with one file and [SlotMode.repeat] shows that one
/// picture and nothing else, which is what "صورة واحدة" means.
class SlotSpec {
  const SlotSpec({
    required this.id,
    this.kind = SlotKind.images,
    this.files = const [],
    this.play = SlotMode.next,
    this.intervalMs = kDefaultImageIntervalMs,
    this.fit = SlotFit.cover,
    this.fitGiven = true,
    this.rotation = 0,
  });

  /// Stable name the manager and the screen both use ("slot-1").
  final String id;
  final SlotKind kind;

  /// File names in play order. Never paths.
  final List<String> files;
  final SlotMode play;

  /// How long one image stays, in milliseconds.
  final int intervalMs;
  final SlotFit fit;

  /// True when the part named its own fit. A part that did not takes the
  /// layout's fit instead of quietly staying on cover.
  final bool fitGiven;

  /// Quarter turns clockwise for the pictures in this part: 0, 90, 180 or 270.
  final int rotation;

  static const List<int> rotations = [0, 90, 180, 270];

  bool get isEmpty => files.isEmpty;

  /// The file to show now, or null when the slot has nothing.
  String? fileAt(int index) {
    if (files.isEmpty) return null;
    if (play == SlotMode.repeat) return files.first;
    return files[index % files.length];
  }

  /// The index after [index], following [mode].
  int nextIndex(int index) {
    if (files.isEmpty) return 0;
    if (play == SlotMode.repeat) return 0;
    return (index + 1) % files.length;
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'kind': kind.wire,
        'files': files,
        'play': play.wire,
        'intervalMs': intervalMs,
        'fit': fit.wire,
        'rotation': rotation,
      };

  factory SlotSpec.fromJson(Map<String, Object?> json) => SlotSpec(
        id: json['id'] as String? ?? 'slot-1',
        kind: SlotKind.fromWire(json['kind'] as String?),
        files: [
          for (final file in (json['files'] as List<Object?>? ?? const []))
            if (file is String && file.isNotEmpty) file,
        ],
        // `mode` inside a slot is the old name of `play`; both are read.
        play: SlotMode.fromWire(
            (json['play'] ?? json['mode']) as String?),
        intervalMs: (json['intervalMs'] as num?)?.toInt() ??
            kDefaultImageIntervalMs,
        fit: SlotFit.fromWire(json['fit'] as String?),
        fitGiven: json.containsKey('fit'),
        rotation: (json['rotation'] as num?)?.toInt() ?? 0,
      );

  SlotSpec copyWith({
    String? id,
    SlotKind? kind,
    List<String>? files,
    SlotMode? play,
    int? intervalMs,
    SlotFit? fit,
    int? rotation,
  }) =>
      SlotSpec(
        id: id ?? this.id,
        kind: kind ?? this.kind,
        files: files ?? this.files,
        play: play ?? this.play,
        intervalMs: intervalMs ?? this.intervalMs,
        fit: fit ?? this.fit,
        fitGiven: fitGiven,
        rotation: rotation ?? this.rotation,
      );
}

/// Default time an image stays on screen, in milliseconds.
const int kDefaultImageIntervalMs = 5000;

/// Shortest and longest an image may stay.
const int kMinImageIntervalMs = 1000;
const int kMaxImageIntervalMs = 600000;

int clampImageInterval(int value) => value < kMinImageIntervalMs
    ? kMinImageIntervalMs
    : (value > kMaxImageIntervalMs ? kMaxImageIntervalMs : value);

/// Most parts a screen accepts.
const int kMaxSlots = 6;

/// Most parts the main-side arrangement can hold (one main + three aside).
const int kMaxMainSideSlots = 4;

/// Widest gap between parts, in logical pixels.
const int kMaxGap = 64;

/// Image extensions the screen plays, lower case.
const List<String> kImageExtensions = ['jpg', 'jpeg', 'png', 'webp', 'bmp'];

/// Video extensions the screen plays, lower case.
const List<String> kVideoExtensions = ['mp4', 'mov', 'm4v', 'mkv', 'webm', 'avi'];

/// Which kind a file name is, by its extension, ignoring case.
MediaKind mediaKindOfName(String name) {
  final dot = name.lastIndexOf('.');
  final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  return kVideoExtensions.contains(ext) ? MediaKind.video : MediaKind.image;
}

/// How the slots are placed on the screen.
enum Arrangement {
  single('single'),
  columns('columns'),
  rows('rows'),
  grid('grid'),
  mainSide('main-side');

  const Arrangement(this.wire);

  final String wire;

  static Arrangement fromWire(String? value) => switch (value) {
        'columns' => Arrangement.columns,
        'rows' => Arrangement.rows,
        'grid' => Arrangement.grid,
        'main-side' => Arrangement.mainSide,
        _ => Arrangement.single,
      };
}

/// One media file in a playlist, as stored on the screen's USB flash drive.
class MediaItem {
  const MediaItem({
    required this.file,
    required this.kind,
    this.title = '',
    this.durationMs = 5000,
    this.bytes = 0,
  });

  /// File name inside the screen's media folder. Never a path.
  final String file;
  final MediaKind kind;

  /// Title shown in the display app and in the screen's "next" line.
  final String title;

  /// How long an image stays on screen, in milliseconds. Videos use their
  /// own length.
  final int durationMs;
  final int bytes;

  Map<String, Object?> toJson() => {
        'file': file,
        'kind': kind.wire,
        'title': title,
        'durationMs': durationMs,
        'bytes': bytes,
      };

  factory MediaItem.fromJson(Map<String, Object?> json) => MediaItem(
        file: json['file'] as String? ?? '',
        kind: MediaKind.fromWire(json['kind'] as String?),
        title: json['title'] as String? ?? '',
        durationMs: (json['durationMs'] as num?)?.toInt() ?? 5000,
        bytes: (json['bytes'] as num?)?.toInt() ?? 0,
      );

  MediaItem copyWith({String? title, int? durationMs}) => MediaItem(
        file: file,
        kind: kind,
        title: title ?? this.title,
        durationMs: durationMs ?? this.durationMs,
        bytes: bytes,
      );
}

/// The scrolling announcements bar at the bottom of the screen.
/// Which way the ticker text travels.
enum TickerDirection {
  /// Right to left, the reading direction of Arabic. The default.
  rtl,

  /// Left to right.
  ltr;

  static TickerDirection fromJson(Object? value) =>
      value == 'ltr' ? TickerDirection.ltr : TickerDirection.rtl;

  String get json => name;
}

/// The scrolling line at the bottom of the screen.
///
/// Every field after [speed] is optional on the wire so an older manager
/// program that sends only `enabled`, `text` and `speed` keeps working: the
/// screen fills the rest from what it already has.
class TickerConfig {
  const TickerConfig({
    this.enabled = true,
    this.text = '',
    this.speed = 60,
    this.direction = TickerDirection.rtl,
    this.background = defaultBackground,
    this.color = defaultColor,
    this.fontFamily = defaultFontFamily,
    this.fontSize = defaultFontSize,
    this.bold = false,
    this.x = 0,
    this.y = 1,
    this.width = 1,
  });

  final bool enabled;
  final String text;

  /// Scroll speed in logical pixels per second.
  final int speed;

  /// Right to left (default) or left to right.
  final TickerDirection direction;

  /// `#RRGGBB`, `#AARRGGBB`, or `transparent` for no bar at all. A
  /// transparent ticker floats over the pictures and videos instead of taking
  /// its own strip, and its text carries a soft shadow so it stays readable on
  /// a light photo.
  final String background;

  /// Text colour as `#RRGGBB`.
  final String color;

  /// One of [fontFamilies]; `system` uses the device font.
  final String fontFamily;

  /// Text size in logical pixels, 18 to 60.
  final int fontSize;

  /// Heavier letterforms for the ticker line.
  final bool bold;

  /// Where the ticker sits, as fractions of the screen: [x] is the left edge
  /// (0 = left, 1 = right), [y] is the top edge, and [width] is how much of
  /// the screen it spans. The defaults are the full-width bar at the bottom,
  /// which is what the screen showed before the manager could move it.
  final double x;
  final double y;
  final double width;

  static const String defaultBackground = '#333333';
  static const String defaultColor = '#FFFFFF';
  static const String defaultFontFamily = 'Tajawal';
  static const int defaultFontSize = 48;

  static const String transparent = 'transparent';

  /// The fonts that ship inside the screen app.
  static const List<String> fontFamilies = [
    'Tajawal',
    'Almarai',
    'NotoSansArabic',
    'system',
  ];

  static const List<String> separators = ['•'];

  static const int minSpeed = 10;
  static const int maxSpeed = 400;

  /// Smallest ticker width, as a fraction of the screen.
  static const double minWidth = 0.05;
  static const int minFontSize = 24;
  static const int maxFontSize = 120;

  /// True when the manager asked for no bar behind the text.
  bool get transparentBackground {
    final value = background.trim().toLowerCase();
    return value.isEmpty || value == transparent || value == 'none';
  }

  Map<String, Object?> toJson() => {
        'enabled': enabled,
        'text': text,
        'speed': speed,
        'direction': direction.json,
        'tickerBackgroundColor': background,
        'tickerTextColor': color,
        'fontFamily': fontFamily,
        'tickerFontSize': fontSize,
        'tickerBold': bold,
        'x': x,
        'y': y,
        'width': width,
      };

  /// True when the ticker keeps the old full-width strip at the bottom of the
  /// screen instead of floating over the content at a chosen place.
  bool get isBottomBar => width >= 0.999 && y >= 0.999;

  /// Reads a ticker from the wire. Keys that are absent keep the value from
  /// [base], so a client can send `{"enabled": true, "text": "..."}` and the
  /// colours and font the manager set earlier survive.
  factory TickerConfig.fromJson(
    Map<String, Object?> json, {
    TickerConfig? base,
  }) {
    final current = base ?? const TickerConfig(enabled: false);
    final speed = (json['speed'] as num?)?.toInt() ?? current.speed;
    // `tickerFontSize` is the current name; `fontSize` is still read from a
    // manager built before the rename.
    final fontSize = (json['tickerFontSize'] as num?)?.toInt() ??
        (json['fontSize'] as num?)?.toInt() ??
        current.fontSize;
    final width =
        ((json['width'] as num?)?.toDouble() ?? current.width).clamp(minWidth, 1.0);
    final x = ((json['x'] as num?)?.toDouble() ?? current.x)
        .clamp(0.0, 1.0 - width)
        .toDouble();
    final y = ((json['y'] as num?)?.toDouble() ?? current.y).clamp(0.0, 1.0).toDouble();
    // The ticker endpoint calls it `fontFamily`; the show manifest calls the
    // same thing `font`. Both are read, so a family sent either way lands.
    final family = (json['fontFamily'] as String?) ??
        (json['font'] as String?) ??
        current.fontFamily;
    return TickerConfig(
      enabled: json.containsKey('enabled')
          ? (json['enabled'] as bool? ?? current.enabled)
          : current.enabled,
      text: (json['text'] as String?) ?? current.text,
      speed: speed.clamp(minSpeed, maxSpeed),
      direction: json.containsKey('direction')
          ? TickerDirection.fromJson(json['direction'])
          : current.direction,
      // The manager's current names; the old `background` and `color` are
      // still read so a program built before the rename keeps working.
      background: _validBackground(
        (json['tickerBackgroundColor'] as String?) ??
            (json['background'] as String?) ??
            current.background,
      ),
      color: _validColor(
        (json['tickerTextColor'] as String?) ??
            (json['color'] as String?) ??
            current.color,
      ),
      bold: json.containsKey('tickerBold')
          ? (json['tickerBold'] as bool? ?? current.bold)
          : current.bold,
      // A family the screen does not have is kept as sent: the screen decides
      // what it can draw, and the manager can see which name it asked for.
      fontFamily: family.trim().isEmpty ? defaultFontFamily : family.trim(),
      fontSize: fontSize.clamp(minFontSize, maxFontSize),
      x: x,
      y: y,
      width: width,
    );
  }

  TickerConfig copyWith({
    bool? enabled,
    String? text,
    int? speed,
    TickerDirection? direction,
    String? background,
    String? color,
    String? fontFamily,
    int? fontSize,
    bool? bold,
    double? x,
    double? y,
    double? width,
  }) =>
      TickerConfig(
        enabled: enabled ?? this.enabled,
        text: text ?? this.text,
        speed: speed ?? this.speed,
        direction: direction ?? this.direction,
        background: background ?? this.background,
        color: color ?? this.color,
        fontFamily: fontFamily ?? this.fontFamily,
        fontSize: fontSize ?? this.fontSize,
        bold: bold ?? this.bold,
        x: x ?? this.x,
        y: y ?? this.y,
        width: width ?? this.width,
      );

  static final RegExp _hex = RegExp(r'^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$');

  static String _validBackground(String value) {
    final trimmed = value.trim();
    final lower = trimmed.toLowerCase();
    if (lower == transparent || lower == 'none') return transparent;
    return _hex.hasMatch(trimmed) ? trimmed : defaultBackground;
  }

  static String _validColor(String value) {
    final trimmed = value.trim();
    return _hex.hasMatch(trimmed) ? trimmed : defaultColor;
  }

  /// Splits the raw text into lines for the marquee. Accepts `|` or newlines.
  List<String> get lines => text
      .split(RegExp(r'[|\n]'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList(growable: false);
}

/// A row in the playback schedule ("جدول التشغيل").
class ScheduleSlot {
  const ScheduleSlot({
    required this.id,
    required this.label,
    this.enabled = true,
    this.start = '09:00',
    this.end = '12:00',
    this.mode,
    this.days = const ['daily'],
  });

  final String id;
  final String label;
  final bool enabled;

  /// `HH:mm` in the screen's local time.
  final String start;

  /// `HH:mm`. May be earlier than [start] for a slot that runs past midnight.
  final String end;

  /// Play mode for this slot, or null to keep the current one.
  final PlayMode? mode;

  /// `daily` or weekday keys: mon tue wed thu fri sat sun.
  final List<String> days;

  Map<String, Object?> toJson() => {
        'id': id,
        'label': label,
        'enabled': enabled,
        'start': start,
        'end': end,
        'mode': mode?.wire,
        'days': days,
      };

  factory ScheduleSlot.fromJson(Map<String, Object?> json) => ScheduleSlot(
        id: json['id'] as String? ?? '',
        label: json['label'] as String? ?? '',
        enabled: json['enabled'] as bool? ?? true,
        start: json['start'] as String? ?? '09:00',
        end: json['end'] as String? ?? '12:00',
        mode: json['mode'] == null
            ? null
            : PlayMode.fromWire(json['mode'] as String?),
        days:
            (json['days'] as List<Object?>?)?.cast<String>() ?? const ['daily'],
      );
}

/// Automatic power on/off schedule for the screen.
class PowerSchedule {
  const PowerSchedule({
    this.enabled = false,
    this.onTime = '08:30',
    this.offTime = '23:00',
    this.days = const ['daily'],
  });

  final bool enabled;
  final String onTime;
  final String offTime;
  final List<String> days;

  Map<String, Object?> toJson() => {
        'enabled': enabled,
        'onTime': onTime,
        'offTime': offTime,
        'days': days,
      };

  factory PowerSchedule.fromJson(Map<String, Object?> json) => PowerSchedule(
        enabled: json['enabled'] as bool? ?? false,
        onTime: json['onTime'] as String? ?? '08:30',
        offTime: json['offTime'] as String? ?? '23:00',
        days:
            (json['days'] as List<Object?>?)?.cast<String>() ?? const ['daily'],
      );
}

/// How many items show at once on the screen. The display app offers these as
/// ready templates; the user can change the counts before sending.
class LayoutSpec {
  const LayoutSpec({
    required this.id,
    this.imageSlots = 4,
    this.videoSlots = 0,
    this.label = '',
    this.arrangement = Arrangement.single,
    this.gap = 12,
    this.slots = const [],
    this.explicitSlots = false,
    this.fit = SlotFit.cover,
  });

  final String id;

  /// How many product images are on screen together (0, 2, 4, 6 ...).
  final int imageSlots;

  /// 0 or 1 video pane.
  final int videoSlots;

  /// Arabic name of the template, shown in the display app.
  final String label;

  /// How the parts are placed. Only read when [slots] is not empty.
  final Arrangement arrangement;

  /// Space between parts, in logical pixels.
  final int gap;

  /// The parts themselves. Empty means an older client that only sends counts.
  final List<SlotSpec> slots;

  /// True when the message carried a `slots` key at all, even an empty list.
  /// That is what tells "this client speaks the new shape and sent nothing"
  /// apart from "this client only knows the old counts".
  final bool explicitSlots;

  /// How a picture fills its part when the part itself names no fit. `contain`
  /// keeps the whole picture and shows the black background around it.
  final SlotFit fit;

  /// The templates the display app offers.
  static const List<LayoutSpec> presets = [
    LayoutSpec(id: 'images_2', imageSlots: 2, label: 'صور بس — صورتين'),
    LayoutSpec(id: 'images_4', imageSlots: 4, label: 'صور بس — ٤ صور'),
    LayoutSpec(id: 'images_6', imageSlots: 6, label: 'صور بس — ٦ صور'),
    LayoutSpec(id: 'video', imageSlots: 0, videoSlots: 1, label: 'فيديو بس'),
    LayoutSpec(
        id: 'images_2_video',
        imageSlots: 2,
        videoSlots: 1,
        label: 'صورتين وفيديو'),
    LayoutSpec(
        id: 'images_4_video',
        imageSlots: 4,
        videoSlots: 1,
        label: '٤ صور وفيديو'),
    LayoutSpec(
        id: 'images_6_video',
        imageSlots: 6,
        videoSlots: 1,
        label: '٦ صور وفيديو'),
  ];

  /// The layout a mode implies, for clients that only send a mode.
  static LayoutSpec fromMode(PlayMode mode) => switch (mode) {
        PlayMode.images => const LayoutSpec(id: 'images_4', imageSlots: 4),
        PlayMode.video =>
          const LayoutSpec(id: 'video', imageSlots: 0, videoSlots: 1),
        PlayMode.both =>
          const LayoutSpec(id: 'images_4_video', imageSlots: 4, videoSlots: 1),
      };

  PlayMode get mode {
    if (videoSlots <= 0) return PlayMode.images;
    if (imageSlots <= 0) return PlayMode.video;
    return PlayMode.both;
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'imageSlots': imageSlots,
        'videoSlots': videoSlots,
        'label': label,
        'fit': fit.wire,
        if (slots.isNotEmpty || explicitSlots) 'arrangement': arrangement.wire,
        if (slots.isNotEmpty || explicitSlots) 'gap': gap,
        if (slots.isNotEmpty || explicitSlots)
          'slots': [for (final slot in slots) slot.toJson()],
      };

  factory LayoutSpec.fromJson(Map<String, Object?> json) => LayoutSpec(
        id: json['id'] as String? ?? 'images_4',
        imageSlots: (json['imageSlots'] as num?)?.toInt() ?? 4,
        videoSlots: (json['videoSlots'] as num?)?.toInt() ?? 0,
        label: json['label'] as String? ?? '',
        fit: SlotFit.fromWire(json['fit'] as String?),
        arrangement: Arrangement.fromWire(json['arrangement'] as String?),
        gap: (json['gap'] as num?)?.toInt() ?? 12,
        slots: [
          for (final slot in (json['slots'] as List<Object?>? ?? const []))
            if (slot is Map)
              SlotSpec.fromJson(Map<String, Object?>.from(slot)),
        ],
        explicitSlots: json.containsKey('slots'),
      );
}

/// A live mirror of the manager's screen or of one window, with its sound.
///
/// The manager offers a WebRTC peer connection; the screen answers it and
/// shows the stream in the video part of the layout until it stops.
class LiveRequest {
  const LiveRequest({
    required this.sessionId,
    this.kind = 'webrtc',
    this.title = '',
    this.offer = const {},
    this.from = '',
  });

  final String sessionId;

  /// Only `webrtc` for now.
  final String kind;
  final String title;

  /// SDP offer: `{"type": "offer", "sdp": "..."}`.
  final Map<String, Object?> offer;

  /// Who is streaming ("أ. أحمد القليتى").
  final String from;

  Map<String, Object?> toJson() => {
        'sessionId': sessionId,
        'kind': kind,
        'title': title,
        'offer': offer,
        'from': from,
      };

  factory LiveRequest.fromJson(Map<String, Object?> json) => LiveRequest(
        sessionId: json['sessionId'] as String? ?? '',
        kind: json['kind'] as String? ?? 'webrtc',
        title: json['title'] as String? ?? '',
        offer: (json['offer'] as Map?)?.cast<String, Object?>() ?? const {},
        from: json['from'] as String? ?? '',
      );
}

/// The screen's answer to a live request.
class LiveAnswer {
  const LiveAnswer({
    required this.sessionId,
    this.answer = const {},
    this.accepted = true,
    this.error = '',
  });

  final String sessionId;

  /// SDP answer: `{"type": "answer", "sdp": "..."}`.
  final Map<String, Object?> answer;
  final bool accepted;
  final String error;

  Map<String, Object?> toJson() => {
        'sessionId': sessionId,
        'accepted': accepted,
        'answer': answer,
        'error': error,
      };

  factory LiveAnswer.fromJson(Map<String, Object?> json) => LiveAnswer(
        sessionId: json['sessionId'] as String? ?? '',
        accepted: json['accepted'] as bool? ?? false,
        answer: (json['answer'] as Map?)?.cast<String, Object?>() ?? const {},
        error: json['error'] as String? ?? '',
      );
}

/// The full state the display app sends to the screen.
/// What the screen shows around the content.
class DisplayConfig {
  const DisplayConfig({this.headerVisible = true});

  /// The top bar (company logo and name) and the status bar. Hidden means the
  /// content fills the whole screen, which is what "ملء الشاشة" asks for.
  final bool headerVisible;

  Map<String, Object?> toJson() => {'headerVisible': headerVisible};

  factory DisplayConfig.fromJson(Map<String, Object?> json,
      {DisplayConfig? base}) {
    final current = base ?? const DisplayConfig();
    return DisplayConfig(
      headerVisible: json.containsKey('headerVisible')
          ? (json['headerVisible'] as bool? ?? current.headerVisible)
          : current.headerVisible,
    );
  }

  DisplayConfig copyWith({bool? headerVisible}) =>
      DisplayConfig(headerVisible: headerVisible ?? this.headerVisible);
}

/// The company name and logo shown on the screen. The manager program changes
/// them at any time and the screen keeps them across a power cut.
class BrandConfig {
  const BrandConfig({this.name = 'كيان', this.logoFile = ''});

  /// The name in the top bar. Empty keeps the default.
  final String name;

  /// The logo image on the flash drive under `brand/`, or empty to keep the
  /// logo that ships inside the app.
  final String logoFile;

  static const String defaultName = 'كيان';

  bool get hasLogo => logoFile.trim().isNotEmpty;

  String get displayName => name.trim().isEmpty ? defaultName : name.trim();

  Map<String, Object?> toJson() => {'name': name, 'logoFile': logoFile};

  /// Absent keys keep the value from [base], so a client can send only the
  /// name and leave the logo alone.
  factory BrandConfig.fromJson(Map<String, Object?> json, {BrandConfig? base}) {
    final current = base ?? const BrandConfig();
    final logo = (json['logoFile'] as String?) ?? current.logoFile;
    return BrandConfig(
      name: (json['name'] as String?) ?? current.name,
      logoFile: logo.contains('/') ? current.logoFile : logo,
    );
  }

  BrandConfig copyWith({String? name, String? logoFile}) => BrandConfig(
        name: name ?? this.name,
        logoFile: logoFile ?? this.logoFile,
      );
}

class PlaylistManifest {
  const PlaylistManifest({
    required this.playlistId,
    this.revision = 0,
    this.mode = PlayMode.both,
    this.layout,
    this.images = const [],
    this.videos = const [],
    this.ticker = const TickerConfig(enabled: false),
    this.ring = const RingConfig(),
    this.backgroundColor = defaultBackgroundColor,
    this.shadow = true,
    this.schedule = const [],
    this.power = const PowerSchedule(),
    this.font = '',
    this.sentBy = '',
    this.sentAt,
    this.muteVideo = false,
  });

  final String playlistId;
  final int revision;
  final PlayMode mode;

  /// Slots on screen. When absent, [mode] decides.
  final LayoutSpec? layout;
  final List<MediaItem> images;
  final List<MediaItem> videos;
  final TickerConfig ticker;

  /// How a manager call rings on this screen.
  final RingConfig ring;

  /// The screen's own background, behind the parts, in the margins and in the
  /// gap between them, as `#RRGGBB` or `#AARRGGBB`.
  final String backgroundColor;

  /// A soft shadow behind the ticker text and the panel titles, so light text
  /// stays readable over a bright picture.
  final bool shadow;

  static const String defaultBackgroundColor = '#FFFFFF';
  final List<ScheduleSlot> schedule;
  final PowerSchedule power;

  /// The family the show itself asks for, when the client sends `font` at the
  /// top of the manifest instead of inside the ticker. Empty means the ticker's
  /// own choice stands.
  final String font;

  /// The manager's switch for the video's sound: true mutes every video part,
  /// false plays it, and an absent field in the message means sound on. It
  /// travels with the manifest, so the screen keeps it across a restart until
  /// the manager sends another one.
  final bool muteVideo;

  /// Name of the person who sent it ("أحمد" / "السكرتيرة").
  final String sentBy;
  final DateTime? sentAt;

  /// Every file the screen must keep on the flash drive.
  ///
  /// Slot files count too: a client that sends only `layout.slots` leaves
  /// `images` and `videos` empty, and the files still have to move out of
  /// `incoming/` onto the screen.
  List<MediaItem> get allItems {
    final out = <MediaItem>[...images, ...videos];
    final seen = {for (final item in out) item.file};
    for (final slot in effectiveSlots) {
      for (final file in slot.files) {
        if (!seen.add(file)) continue;
        out.add(MediaItem(
          file: file,
          kind: mediaKindOfName(file),
          durationMs: slot.kind == SlotKind.images ? slot.intervalMs : 0,
        ));
      }
    }
    return out;
  }

  /// Slots actually used on screen.
  LayoutSpec get effectiveLayout => layout ?? LayoutSpec.fromMode(mode);

  /// Everything that stops this manifest from being applied, in the order the
  /// protocol checks it. Empty means it can go on the flash drive.
  ///
  /// A legacy manifest (no `layout`) never has problems: the old fields are
  /// converted, not validated.
  List<({String error, String fix})> get slotProblems {
    final spec = layout;
    if (spec == null) return const [];
    // A client that only sends the old counts is converted, not validated.
    if (!spec.explicitSlots) return const [];
    final problems = <({String error, String fix})>[];
    if (spec.slots.length > kMaxSlots) {
      return [
        (
          error: 'عدد الأجزاء أكتر من $kMaxSlots',
          fix: 'قلّل الأجزاء لـ$kMaxSlots أو أقل.',
        )
      ];
    }
    // An empty list is a real choice: the manager cleared the screen. It is
    // accepted, and the screen shows the waiting screen until content comes.
    if (spec.slots.isEmpty) return const [];
    final seen = <String>{};
    for (final slot in spec.slots) {
      if (slot.id.trim().isEmpty) {
        problems.add((
          error: 'فيه جزء من غير id',
          fix: 'اكتب id لكل جزء، أو سيب الحقل والشاشة هترقّمه slot-1, slot-2.',
        ));
      } else if (!seen.add(slot.id)) {
        problems.add((
          error: 'فيه جزء مكرر بالـid: ${slot.id}',
          fix: 'كل جزء لازم id مختلف، لأن الحالة والأحداث بترجع بالـid.',
        ));
      }
    }
    if (spec.arrangement == Arrangement.single && spec.slots.length > 1) {
      problems.add((
        error: 'التوزيع «جزء واحد» مع ${spec.slots.length} أجزاء',
        fix: 'اختار columns أو rows أو grid، أو ابعت جزء واحد بس.',
      ));
    }
    if (spec.arrangement == Arrangement.mainSide && spec.slots.length > kMaxMainSideSlots) {
      problems.add((
        error: 'التوزيع «جزء رئيسي وجانب» بياخد $kMaxMainSideSlots أجزاء كحد أقصى',
        fix: 'قلّل الأجزاء لـ$kMaxMainSideSlots أو استخدم grid.',
      ));
    }
    if (spec.gap < 0 || spec.gap > kMaxGap) {
      problems.add((
        error: 'المسافة بين الأجزاء لازم تكون من 0 لـ$kMaxGap بكسل',
        fix: 'ابعت gap رقم صحيح من 0 لـ$kMaxGap.',
      ));
    }
    for (final slot in spec.slots) {
      final label = slot.id.isEmpty ? 'جزء' : 'الجزء ${slot.id}';
      if (slot.kind == SlotKind.images &&
          (slot.intervalMs < kMinImageIntervalMs ||
              slot.intervalMs > kMaxImageIntervalMs)) {
        problems.add((
          error: '$label: مدة الصورة لازم تكون من $kMinImageIntervalMs لـ'
              '$kMaxImageIntervalMs مللي ثانية',
          fix: 'عدّل intervalMs، أو شيله والشاشة هتستخدم 5000.',
        ));
      }
      if (!SlotSpec.rotations.contains(slot.rotation)) {
        problems.add((
          error: '$label: قيمة الدوران ${slot.rotation} مش من 0 أو 90 أو 180 '
              'أو 270',
          fix: 'ابعت rotation واحدة من 0 أو 90 أو 180 أو 270.',
        ));
      }
      for (final file in slot.files) {
        final name = file.trim();
        if (name.isEmpty ||
            name.contains('/') ||
            name.contains(r'\') ||
            name.contains('..') ||
            name.startsWith('.')) {
          problems.add((
            error: '$label: اسم ملف غير صالح «$file»',
            fix: 'ابعت اسم الملف بس من غير مسار ومن غير نقاط في الأول.',
          ));
          continue;
        }
        final kind = mediaKindOfName(name);
        final expected =
            slot.kind == SlotKind.images ? MediaKind.image : MediaKind.video;
        if (kind != expected) {
          problems.add((
            error: '$label: الملف «$name» نوعه ${kind == MediaKind.image ? 'صورة' : 'فيديو'} '
                'والجزء ${slot.kind == SlotKind.images ? 'صور' : 'فيديو'}',
            fix: 'شيل الملف من الجزء ده أو غيّر نوع الجزء.',
          ));
        }
      }
    }
    return problems;
  }

  /// The parts the screen plays, newest shape first.
  ///
  /// A client that sends `slots` gets exactly those. A client that still sends
  /// only `imageSlots`/`videoSlots` with the two pools gets the same panes it
  /// always got: one video pane with every video, and the images spread over
  /// the image panes in order.
  List<SlotSpec> get effectiveSlots {
    final spec = effectiveLayout;
    if (spec.slots.isNotEmpty) {
      // A part that names no fit of its own takes the layout's: a manager that
      // says `contain` once, at the top of the layout, gets it on every part
      // instead of silently keeping cover.
      return [
        for (final slot in spec.slots)
          slot.fitGiven ? slot : slot.copyWith(fit: spec.fit),
      ];
    }
    // The client speaks the new shape and sent nothing on purpose: the screen
    // waits instead of falling back to the old counts.
    if (spec.explicitSlots) return const [];
    final out = <SlotSpec>[];
    if (spec.videoSlots > 0 && videos.isNotEmpty) {
      out.add(SlotSpec(
        id: 'slot-video',
        kind: SlotKind.video,
        files: [for (final item in videos) item.file],
        fit: spec.fit,
      ));
    }
    final panes = spec.imageSlots > 0 ? spec.imageSlots : (out.isEmpty ? 1 : 0);
    if (panes > 0 && images.isNotEmpty) {
      for (var pane = 0; pane < panes; pane++) {
        final files = <String>[];
        for (var i = pane; i < images.length; i += panes) {
          files.add(images[i].file);
        }
        out.add(SlotSpec(
          id: 'slot-image-${pane + 1}',
          kind: SlotKind.images,
          files: files,
          intervalMs: clampImageInterval(images[pane % images.length].durationMs),
          fit: spec.fit,
        ));
      }
    }
    return out;
  }

  Map<String, Object?> toJson() => {
        'playlistId': playlistId,
        'revision': revision,
        'mode': mode.wire,
        'layout': (layout ?? LayoutSpec.fromMode(mode)).toJson(),
        'images': images.map((item) => item.toJson()).toList(),
        'videos': videos.map((item) => item.toJson()).toList(),
        'ticker': ticker.toJson(),
        'ring': ring.toJson(),
        'backgroundColor': backgroundColor,
        'shadow': shadow,
        'schedule': schedule.map((slot) => slot.toJson()).toList(),
        'power': power.toJson(),
        'font': font,
        'sentBy': sentBy,
        'sentAt': sentAt?.toUtc().toIso8601String(),
        'muteVideo': muteVideo,
      };

  factory PlaylistManifest.fromJson(Map<String, Object?> json) =>
      PlaylistManifest(
        playlistId: json['playlistId'] as String? ?? '',
        revision: (json['revision'] as num?)?.toInt() ?? 0,
        mode: PlayMode.fromWire(json['mode'] as String?),
        layout: json['layout'] == null
            ? null
            : LayoutSpec.fromJson(
                (json['layout'] as Map).cast<String, Object?>()),
        images: (json['images'] as List<Object?>? ?? const [])
            .map((e) => MediaItem.fromJson((e as Map).cast<String, Object?>()))
            .toList(),
        videos: (json['videos'] as List<Object?>? ?? const [])
            .map((e) => MediaItem.fromJson((e as Map).cast<String, Object?>()))
            .toList(),
        font: (json['font'] as String?) ?? '',
        ticker: json['ticker'] == null
            ? const TickerConfig(enabled: false)
            : TickerConfig.fromJson(
                (json['ticker'] as Map).cast<String, Object?>(),
              ),
        ring: json['ring'] == null
            ? const RingConfig()
            : RingConfig.fromJson((json['ring'] as Map).cast<String, Object?>()),
        backgroundColor:
            (json['backgroundColor'] as String?) ?? defaultBackgroundColor,
        shadow: json['shadow'] as bool? ?? true,
        schedule: (json['schedule'] as List<Object?>? ?? const [])
            .map(
              (e) => ScheduleSlot.fromJson((e as Map).cast<String, Object?>()),
            )
            .toList(),
        power: json['power'] == null
            ? const PowerSchedule()
            : PowerSchedule.fromJson(
                (json['power'] as Map).cast<String, Object?>(),
              ),
        sentBy: json['sentBy'] as String? ?? '',
        sentAt: DateTime.tryParse(json['sentAt'] as String? ?? '')?.toLocal(),
        muteVideo: json['muteVideo'] as bool? ?? false,
      );

  PlaylistManifest copyWith({
    int? revision,
    PlayMode? mode,
    LayoutSpec? layout,
    List<MediaItem>? images,
    List<MediaItem>? videos,
    TickerConfig? ticker,
    List<ScheduleSlot>? schedule,
    PowerSchedule? power,
    RingConfig? ring,
    String? backgroundColor,
    bool? shadow,
    bool? muteVideo,
  }) =>
      PlaylistManifest(
        playlistId: playlistId,
        revision: revision ?? this.revision,
        mode: mode ?? this.mode,
        layout: layout ?? this.layout,
        images: images ?? this.images,
        videos: videos ?? this.videos,
        ticker: ticker ?? this.ticker,
        schedule: schedule ?? this.schedule,
        power: power ?? this.power,
        ring: ring ?? this.ring,
        backgroundColor: backgroundColor ?? this.backgroundColor,
        shadow: shadow ?? this.shadow,
        font: font,
        sentBy: sentBy,
        sentAt: sentAt,
        // Carried through on purpose: the screen applies a copy with the new
        // revision, and a flag left behind here is a flag the screen never saw.
        muteVideo: muteVideo ?? this.muteVideo,
      );

  static const PlaylistManifest empty = PlaylistManifest(playlistId: '');
}

/// What the screen is doing right now.
/// The panel brightness range the manager's slider moves through. Ten is the
/// lowest, so a slider dragged to the end never leaves the screen black by
/// accident while the office is open.
const int kMinBrightness = 10;
const int kMaxBrightness = 100;
const int kDefaultBrightness = 100;

/// Keeps a brightness value inside [kMinBrightness]..[kMaxBrightness].
int clampBrightness(int percent) =>
    percent < kMinBrightness ? kMinBrightness : (percent > kMaxBrightness ? kMaxBrightness : percent);

/// What one part of the screen is playing right now, for the manager's
/// status line. `startedAt` is UTC so the manager can work out how long the
/// item has been on without trusting the screen's clock format.
class SlotNowPlaying {
  const SlotNowPlaying({
    this.slotId = '',
    this.file = '',
    this.index = 0,
    this.count = 0,
    this.positionMs = 0,
    this.startedAt = '',
    this.missing = false,
  });

  final String slotId;
  final String file;
  final int index;
  final int count;
  final int positionMs;
  final String startedAt;

  /// True when the file this part should show is not on the flash drive. The
  /// part stays black and the manager sees which file is missing.
  final bool missing;

  Map<String, Object?> toJson() => {
        'slotId': slotId,
        'file': file,
        'index': index,
        'count': count,
        'positionMs': positionMs,
        'startedAt': startedAt,
        'missing': missing,
      };

  factory SlotNowPlaying.fromJson(Map<String, Object?> json) => SlotNowPlaying(
        slotId: json['slotId'] as String? ?? '',
        file: json['file'] as String? ?? '',
        index: (json['index'] as num?)?.toInt() ?? 0,
        count: (json['count'] as num?)?.toInt() ?? 0,
        positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
        startedAt: json['startedAt'] as String? ?? '',
        missing: json['missing'] as bool? ?? false,
      );
}

/// How a manager call rings on the screen.
///
/// The manager sets the switch and the level; the screen rings until someone
/// answers, the call ends, or [seconds] runs out.
class RingConfig {
  const RingConfig({
    this.enabled = true,
    this.volume = defaultVolume,
    this.seconds = defaultSeconds,
  });

  /// False keeps the call visual only, with no sound at all.
  final bool enabled;

  /// 0 to 100. Zero is silent even when [enabled] is true.
  final int volume;

  /// Longest ring, in seconds, whatever the call's own timeout says.
  final int seconds;

  static const int minVolume = 0;
  static const int maxVolume = 100;
  static const int minSeconds = 1;
  static const int maxSeconds = 120;
  static const int defaultVolume = 80;
  static const int defaultSeconds = 45;

  /// The same settings with every value inside its range, so a manager that
  /// sends 150 or 0 seconds still gets a ring that behaves.
  RingConfig get normalized => RingConfig(
        enabled: enabled,
        volume: volume.clamp(minVolume, maxVolume),
        seconds: seconds.clamp(minSeconds, maxSeconds),
      );

  Map<String, Object?> toJson() => {
        'enabled': enabled,
        'volume': volume,
        'seconds': seconds,
      };

  factory RingConfig.fromJson(Map<String, Object?> json) => RingConfig(
        enabled: json['enabled'] as bool? ?? true,
        volume: (json['volume'] as num?)?.toInt() ?? defaultVolume,
        seconds: (json['seconds'] as num?)?.toInt() ?? defaultSeconds,
      ).normalized;

  @override
  bool operator ==(Object other) =>
      other is RingConfig &&
      other.enabled == enabled &&
      other.volume == volume &&
      other.seconds == seconds;

  @override
  int get hashCode => Object.hash(enabled, volume, seconds);
}

class ScreenStatus {
  const ScreenStatus({
    this.mode = PlayMode.both,
    this.usbPresent = false,
    this.usbFreeBytes = 0,
    this.usbTotalBytes = 0,
    this.storageMode = StorageMode.none,
    this.storageReason = '',
    this.storageNote = '',
    this.playing = false,
    this.paused = false,
    this.nowTitle = '',
    this.nowKind = MediaKind.image,
    this.nextTitle = '',
    this.progress = 0,
    this.callId,
    this.revision = 0,
    this.ticker = const TickerConfig(enabled: false),
    this.error = '',
    this.liveTitle = '',
    this.liveFrom = '',
    this.brightness = kDefaultBrightness,
    this.updatedAt,
    this.nowPlaying = const [],
    this.ring = const RingConfig(),
    this.muteVideo = false,
  });

  final PlayMode mode;
  final bool usbPresent;
  final int usbFreeBytes;
  final int usbTotalBytes;

  /// Where the content lives right now. `usbPresent` is true only for
  /// [StorageMode.flash]; the manager asks this to tell a screen playing from
  /// its own memory from one that has nowhere to write.
  final StorageMode storageMode;

  /// Why the screen has nowhere to write, in Arabic. Empty unless
  /// [storageMode] is [StorageMode.none].
  final String storageReason;

  /// Something worth saying about the storage that is not a failure, in
  /// Arabic: a flash drive that is in the port but cannot be written to, for
  /// one. Empty when there is nothing to say.
  final String storageNote;
  final bool playing;

  /// True while a manager call is showing and playback is suspended.
  final bool paused;
  final String nowTitle;
  final MediaKind nowKind;
  final String nextTitle;

  /// 0..1 through the current image or video.
  final double progress;

  /// Set while a call is ringing.
  final String? callId;

  /// What the screen is doing about the video's sound right now, so the manager
  /// can check that its switch arrived instead of guessing.
  final bool muteVideo;
  final int revision;
  final TickerConfig ticker;
  final String error;

  /// Set while a live mirror is playing.
  final String liveTitle;
  final String liveFrom;

  /// The ring settings the screen is running with.
  final RingConfig ring;

  /// One entry per part that has something in it, in screen order.
  final List<SlotNowPlaying> nowPlaying;

  /// Panel brightness as a percentage, [kMinBrightness]..100.
  final int brightness;
  final DateTime? updatedAt;

  bool get live => liveTitle.isNotEmpty || liveFrom.isNotEmpty;

  bool get spaceLow => usbTotalBytes > 0 && usbFreeBytes / usbTotalBytes < 0.1;

  Map<String, Object?> toJson() => {
        'mode': mode.wire,
        'usbPresent': usbPresent,
        'usbFreeBytes': usbFreeBytes,
        'usbTotalBytes': usbTotalBytes,
        'storageMode': storageMode.wire,
        'storageReason': storageReason,
        'storageNote': storageNote,
        // The room left on the place the screen is actually writing to,
        // whatever that place is. The `usb*` names above stay for older
        // managers and always carry the same numbers.
        'freeBytes': usbFreeBytes,
        'totalBytes': usbTotalBytes,
        'playing': playing,
        'paused': paused,
        'nowTitle': nowTitle,
        'nowKind': nowKind.wire,
        'nextTitle': nextTitle,
        'progress': progress,
        'callId': callId,
        'revision': revision,
        'ticker': ticker.toJson(),
        'ring': ring.toJson(),
        'error': error,
        'liveTitle': liveTitle,
        'liveFrom': liveFrom,
        'nowPlaying': [for (final item in nowPlaying) item.toJson()],
        'brightness': brightness,
        'muteVideo': muteVideo,
        'updatedAt': (updatedAt ?? DateTime.now()).toUtc().toIso8601String(),
      };

  factory ScreenStatus.fromJson(Map<String, Object?> json) => ScreenStatus(
        mode: PlayMode.fromWire(json['mode'] as String?),
        usbPresent: json['usbPresent'] as bool? ?? false,
        usbFreeBytes: (json['usbFreeBytes'] as num?)?.toInt() ??
            (json['freeBytes'] as num?)?.toInt() ??
            0,
        usbTotalBytes: (json['usbTotalBytes'] as num?)?.toInt() ??
            (json['totalBytes'] as num?)?.toInt() ??
            0,
        // A screen that predates the field only says whether a flash drive is
        // in the port, so that is all it can be read as.
        storageMode: json['storageMode'] is String
            ? StorageMode.fromWire(json['storageMode'] as String?)
            : ((json['usbPresent'] as bool? ?? false)
                ? StorageMode.flash
                : StorageMode.none),
        storageReason: json['storageReason'] as String? ?? '',
        storageNote: json['storageNote'] as String? ?? '',
        playing: json['playing'] as bool? ?? false,
        paused: json['paused'] as bool? ?? false,
        nowTitle: json['nowTitle'] as String? ?? '',
        nowKind: MediaKind.fromWire(json['nowKind'] as String?),
        nextTitle: json['nextTitle'] as String? ?? '',
        progress: (json['progress'] as num?)?.toDouble() ?? 0,
        nowPlaying: [
          for (final item in (json['nowPlaying'] as List<Object?>? ?? const []))
            if (item is Map)
              SlotNowPlaying.fromJson(item.cast<String, Object?>()),
        ],
        callId: json['callId'] as String?,
        muteVideo: json['muteVideo'] as bool? ?? false,
        revision: (json['revision'] as num?)?.toInt() ?? 0,
        ticker: json['ticker'] == null
            ? const TickerConfig(enabled: false)
            : TickerConfig.fromJson(
                (json['ticker'] as Map).cast<String, Object?>(),
              ),
        ring: json['ring'] == null
            ? const RingConfig()
            : RingConfig.fromJson((json['ring'] as Map).cast<String, Object?>()),
        error: json['error'] as String? ?? '',
        brightness: clampBrightness(
          (json['brightness'] as num?)?.toInt() ?? kDefaultBrightness,
        ),
        updatedAt:
            DateTime.tryParse(json['updatedAt'] as String? ?? '')?.toLocal(),
      );
}

/// A manager call ("المدير بيسأل على السكرتيرة").
class CallRequest {
  const CallRequest({
    required this.callId,
    required this.from,
    this.role = 'المدير المسئول',
    this.timeoutSec = 45,
    this.answeredBy = '',
    this.at,
  });

  final String callId;

  /// Name shown on the screen and on the secretary app.
  final String from;
  final String role;

  /// The screen resumes playback by itself after this long.
  final int timeoutSec;

  /// Filled once somebody answered: 'secretary', 'manager' or 'timeout'.
  final String answeredBy;
  final DateTime? at;

  /// `id` is the wire key the manager app reads; `callId` stays next to it so
  /// a client that already stored the longer name keeps working.
  Map<String, Object?> toJson() => {
        'id': callId,
        'callId': callId,
        'from': from,
        'role': role,
        'timeoutSec': timeoutSec,
        'answeredBy': answeredBy,
        'at': (at ?? DateTime.now()).toUtc().toIso8601String(),
      };

  factory CallRequest.fromJson(Map<String, Object?> json) => CallRequest(
        callId: (json['id'] as String?) ??
            (json['callId'] as String?) ??
            '',
        from: json['from'] as String? ?? '',
        role: json['role'] as String? ?? 'المدير المسئول',
        timeoutSec: (json['timeoutSec'] as num?)?.toInt() ?? 45,
        answeredBy: json['answeredBy'] as String? ?? '',
        at: DateTime.tryParse(json['at'] as String? ?? '')?.toLocal(),
      );
}

/// Result of a push: what the screen actually applied.
class PushResult {
  const PushResult({
    required this.revision,
    this.appliedAt,
    this.savedFiles = const [],
    this.deletedFiles = const [],
    this.freeBytes = 0,
    this.warnings = const [],
  });

  final int revision;
  final DateTime? appliedAt;
  final List<String> savedFiles;
  final List<String> deletedFiles;
  final int freeBytes;

  /// What went through but is worth saying, in Arabic: a clip that is bigger
  /// than the panel will play and may stutter. Never a refusal.
  final List<String> warnings;

  Map<String, Object?> toJson() => {
        'revision': revision,
        'appliedAt': (appliedAt ?? DateTime.now()).toUtc().toIso8601String(),
        'savedFiles': savedFiles,
        'deletedFiles': deletedFiles,
        'freeBytes': freeBytes,
        'warnings': warnings,
      };

  factory PushResult.fromJson(Map<String, Object?> json) => PushResult(
        revision: (json['revision'] as num?)?.toInt() ?? 0,
        appliedAt:
            DateTime.tryParse(json['appliedAt'] as String? ?? '')?.toLocal(),
        savedFiles:
            (json['savedFiles'] as List<Object?>?)?.cast<String>() ?? const [],
        deletedFiles:
            (json['deletedFiles'] as List<Object?>?)?.cast<String>() ??
                const [],
        freeBytes: (json['freeBytes'] as num?)?.toInt() ?? 0,
        warnings:
            (json['warnings'] as List<Object?>?)?.cast<String>() ?? const [],
      );
}

/// One row in the display app's send log.
class SendLogEntry {
  const SendLogEntry({
    required this.at,
    required this.by,
    required this.summary,
    this.ok = true,
    this.detail = '',
  });

  final DateTime at;
  final String by;
  final String summary;
  final bool ok;
  final String detail;

  Map<String, Object?> toJson() => {
        'at': at.toUtc().toIso8601String(),
        'by': by,
        'summary': summary,
        'ok': ok,
        'detail': detail,
      };

  factory SendLogEntry.fromJson(Map<String, Object?> json) => SendLogEntry(
        at: DateTime.tryParse(json['at'] as String? ?? '')?.toLocal() ??
            DateTime.now(),
        by: json['by'] as String? ?? '',
        summary: json['summary'] as String? ?? '',
        ok: json['ok'] as bool? ?? true,
        detail: json['detail'] as String? ?? '',
      );
}

/// Live events pushed from the screen to every connected client.
class ScreenEvent {
  const ScreenEvent(this.type, [this.data = const {}]);

  final String type;
  final Map<String, Object?> data;

  static const String status = 'status';
  static const String callRinging = 'call.ringing';
  static const String callEnded = 'call.ended';
  static const String playlistApplied = 'playlist.applied';
  static const String usbChanged = 'usb.changed';
  static const String liveStarted = 'live.started';
  static const String liveStopped = 'live.stopped';
  static const String uploadProgress = 'upload.progress';
  static const String log = 'log';

  /// Payload keys sit at the top level next to `type`, so a client can read
  /// `event['call']` or the status fields directly.
  Map<String, Object?> toJson() => {'type': type, ...data};

  String encode() => jsonEncode(toJson());

  /// Reads an event the way the screen sends it: `type` plus the payload keys
  /// flattened next to it. A `data` object is still accepted for older
  /// clients and merged in.
  factory ScreenEvent.fromJson(Map<String, Object?> json) {
    final data = <String, Object?>{};
    json.forEach((key, value) {
      if (key != 'type') data[key] = value;
    });
    final nested = data['data'];
    if (nested is Map) {
      data.remove('data');
      data.addAll(nested.cast<String, Object?>());
    }
    return ScreenEvent(json['type'] as String? ?? '', data);
  }

  static ScreenEvent? tryParse(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?>) return ScreenEvent.fromJson(decoded);
      if (decoded is Map) {
        return ScreenEvent.fromJson(decoded.cast<String, Object?>());
      }
      return null;
    } on FormatException {
      return null;
    }
  }
}

/// One file on the flash drive, as `GET /api/v1/media` reports it.
class MediaFileInfo {
  const MediaFileInfo({
    required this.file,
    required this.bytes,
    this.kind = MediaKind.image,
    this.pending = false,
  });

  final String file;
  final int bytes;
  final MediaKind kind;

  /// True for a file the manager sent that no show names yet: it is on the
  /// screen, and it is not being played.
  final bool pending;

  factory MediaFileInfo.fromJson(Map<String, Object?> json) => MediaFileInfo(
        file: json['file'] as String? ?? '',
        bytes: (json['bytes'] as num?)?.toInt() ?? 0,
        kind: json['kind'] == MediaKind.video.wire
            ? MediaKind.video
            : MediaKind.image,
        pending: json['pending'] as bool? ?? false,
      );

  Map<String, Object?> toJson() => {
        'file': file,
        'bytes': bytes,
        'kind': kind.wire,
        'pending': pending,
      };
}

/// What `GET /api/v1/media` answers: the files on the flash drive and the
/// room left on it.
class MediaListing {
  const MediaListing({
    required this.usbPresent,
    required this.freeBytes,
    required this.totalBytes,
    this.storageMode = StorageMode.none,
    this.storageReason = '',
    this.files = const [],
  });

  final bool usbPresent;
  final int freeBytes;
  final int totalBytes;

  /// Where the files in this listing are: the flash drive, the screen's own
  /// storage, or nowhere (an empty listing the manager must not read as "the
  /// flash drive is missing").
  final StorageMode storageMode;
  final String storageReason;
  final List<MediaFileInfo> files;

  factory MediaListing.fromJson(Map<String, Object?> json) => MediaListing(
        usbPresent: json['usbPresent'] as bool? ?? false,
        freeBytes: (json['freeBytes'] as num?)?.toInt() ?? 0,
        totalBytes: (json['totalBytes'] as num?)?.toInt() ?? 0,
        storageMode: json['storageMode'] is String
            ? StorageMode.fromWire(json['storageMode'] as String?)
            : ((json['usbPresent'] as bool? ?? false)
                ? StorageMode.flash
                : StorageMode.none),
        storageReason: json['storageReason'] as String? ?? '',
        files: [
          for (final item in (json['media'] as List?) ?? const [])
            MediaFileInfo.fromJson((item as Map).cast<String, Object?>()),
        ],
      );
}

/// What `POST /api/v1/space/check` answers: whether the flash drive has room
/// for the content about to be sent, and the Arabic reason when it does not.
class SpaceCheck {
  const SpaceCheck({
    required this.ok,
    required this.freeBytes,
    this.storageMode = StorageMode.none,
    this.error = '',
  });

  final bool ok;
  final int freeBytes;

  /// Where the room being checked is: the flash drive, the screen's own
  /// storage, or nowhere.
  final StorageMode storageMode;
  final String error;

  factory SpaceCheck.fromJson(Map<String, Object?> json) => SpaceCheck(
        ok: json['ok'] as bool? ?? false,
        freeBytes: (json['freeBytes'] as num?)?.toInt() ?? 0,
        storageMode: json['storageMode'] is String
            ? StorageMode.fromWire(json['storageMode'] as String?)
            : StorageMode.none,
        error: json['error'] as String? ?? '',
      );
}

/// The screen's answer to `POST /api/v1/kiosk/exit`.
///
/// The screen answers with its state instead of an error code: it left kiosk
/// mode, it was not in it, or the caller is not the paired manager. [error]
/// always carries the Arabic cause and the fix, so the manager shows it as is.
class KioskExit {
  const KioskExit({required this.exited, this.error = ''});

  final bool exited;
  final String error;

  factory KioskExit.fromJson(Map<String, Object?> json) => KioskExit(
        exited: json['exited'] as bool? ?? false,
        error: json['error'] as String? ?? '',
      );

  Map<String, Object?> toJson() => {'exited': exited, 'error': error};
}

/// Raised when the screen answers with an error or is unreachable.
class KayanProtocolException implements Exception {
  KayanProtocolException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => 'KayanProtocolException($statusCode): $message';
}

/// Formats bytes for the status bars ("12.4 جيجا").
String formatBytes(int bytes) {
  const units = ['بايت', 'كيلو', 'ميجا', 'جيجا', 'تيرا'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = value >= 100 || unit == 0 ? 0 : 1;
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}
