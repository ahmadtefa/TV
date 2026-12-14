import 'dart:async';
import 'dart:io';

import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../build_flags.dart';
import '../build_info.dart';
import '../health_line.dart';
import '../services/playback.dart';
import '../services/screen_service.dart';
import '../services/video_engine.dart';
import 'v2/design.dart';
import 'v2/fonts.dart';
import 'v2/kiosk_keypad.dart';
import 'v2/reception_screen.dart';
import 'v2/screen_state.dart';
import 'v2/video_diagnostic.dart';

/// The one screen the reception sees, built from spec 709 v2.3.
///
/// Everything comes from the screen service: the saved playlist on the flash
/// drive, the connection to the manager program, the call, and the problems
/// that need the reception's attention. The widgets themselves live in
/// `ui/v2/` and are covered by the golden tests.
class ScreenPage extends StatefulWidget {
  const ScreenPage({super.key, required this.service});

  final ScreenService service;

  @override
  State<ScreenPage> createState() => _ScreenPageState();
}

class _ScreenPageState extends State<ScreenPage> {
  final TextEditingController _password = TextEditingController();
  bool _kioskOpen = false;
  bool _kioskError = false;
  bool _peek = false;
  Timer? _peekTimer;
  int _okPresses = 0;
  DateTime? _okWindow;

  @override
  void initState() {
    super.initState();
    widget.service.addListener(_refresh);
  }

  @override
  void dispose() {
    _peekTimer?.cancel();
    widget.service.removeListener(_refresh);
    _password.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _submitKiosk() async {
    final expected = widget.service.exitPassword;
    if (expected.isNotEmpty && _password.text == expected) {
      _password.clear();
      setState(() {
        _kioskOpen = false;
        _kioskError = false;
      });
      await widget.service.leaveKiosk();
    } else {
      setState(() => _kioskError = true);
    }
  }

  /// With the header hidden, a tap brings the diagnostics line back for ten
  /// seconds so the discovery signal and the storage lines are still reachable.
  void _peekDiagnostics() {
    if (widget.service.display.headerVisible) return;
    setState(() => _peek = true);
    _peekTimer?.cancel();
    _peekTimer = Timer(const Duration(seconds: 10), () {
      if (mounted) setState(() => _peek = false);
    });
  }

  /// A television remote has no touch screen: the OK button is a key press.
  /// Five presses inside three seconds open the same kiosk window a long press
  /// opens with a finger or a mouse, so the code, the address and the numbers
  /// are reachable with the remote alone.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final ok = <LogicalKeyboardKey>{
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.numpadEnter,
      LogicalKeyboardKey.select,
      LogicalKeyboardKey.gameButtonA,
      LogicalKeyboardKey.space,
    };
    if (!ok.contains(event.logicalKey)) return KeyEventResult.ignored;
    final now = DateTime.now();
    final window = _okWindow;
    if (window == null || now.difference(window) > const Duration(seconds: 3)) {
      _okWindow = now;
      _okPresses = 0;
    }
    _okPresses++;
    if (_okPresses >= 5) {
      _okPresses = 0;
      _okWindow = null;
      _openKiosk();
    }
    return KeyEventResult.handled;
  }

  void _openKiosk() {
    setState(() {
      _kioskOpen = true;
      _kioskError = false;
    });
  }

  /// The video diagnosis the screen prints over everything while the show has
  /// a video in it: the engine, the device, where it looked, what it found,
  /// what the decoder reported, and the exact error. It is what the screen is
  /// being asked about, so it stays until the video plays or the show changes.
  VideoDiagnostic? _videoDiagnostic(
    ScreenService service,
    PlaybackController playback,
    BuildContext context,
  ) {
    final videoSlots = [
      for (final slot in playback.slots)
        if (slot.spec.kind == SlotKind.video && slot.spec.files.isNotEmpty) slot,
    ];
    if (videoSlots.isEmpty && playback.videos.isEmpty) return null;

    final media = service.media;
    final lines = <String>[
      'المحرك: ${EngineVideo.engineName} — فك الترميز: سوفتوير (hwdec=no)',
      'النسخة: ${installedVersionCode()} — نسخة تشخيصية',
      ...service.deviceLines,
      'الشاشة: ${_displayLine(context)}',
      'مكان المحتوى: ${_dirLine(media.mediaDir)}',
      'المستلم: ${_dirLine(media.incomingDir)}',
    ];

    final slot = videoSlots.isEmpty ? null : videoSlots.first;
    if (slot == null) {
      lines.add('العرض: مفيهوش جزء فيديو، بس فيه '
          '${playback.videos.length} فيديو في القائمة');
      for (final item in playback.videos.take(3)) {
        lines.add(_fileLine(media.fileFor(item.file), item.file));
      }
    } else {
      final shown = slot.file ?? '';
      if (shown.isNotEmpty) {
        lines.add(_fileLine(media.fileFor(shown), shown));
      }
      lines.add('الجزء: ${slot.spec.id} · ${slot.spec.files.length} ملف · '
          'الملف رقم ${slot.index + 1}');
      final video = slot.video;
      if (video == null) {
        lines.add(slot.missing
            ? 'المشغل: مفتحش — الملف مش على الفلاشة'
            : 'المشغل: مفتحش لحد دلوقتي');
      } else {
        // The codec mpv names, or the container with the pixel format when it
        // names none: never a label the screen made up.
        final codec =
            video.codecLabel.isEmpty ? 'الكودك مش معروف' : video.codecLabel;
        lines.add('المشغل: فتح · $codec · ${video.width ?? '?'}×'
            '${video.height ?? '?'} · ${_clock(video.duration)} · '
            'الموضع ${_clock(video.position)}');
        final decoder = video.decoder.isEmpty ? 'مش معروف' : video.decoder;
        final pixel = video.pixelFormat.isEmpty ? '' : ' · ${video.pixelFormat}';
        lines.add('فك الترميز: $decoder$pixel');
      }
    }

    final error = playback.lastPlayerError;
    // The panel folds away as soon as a picture is actually moving, so it never
    // hides the video it is reporting on. It comes back on its own when
    // nothing plays, or when a failure is fresh.
    final moving = videoSlots.any((slot) {
      final video = slot.video;
      return video != null && video.position > Duration.zero;
    });
    final freshError = error != null &&
        DateTime.now().difference(error.at) < const Duration(seconds: 30);
    final playing = videoSlots.isEmpty ? null : videoSlots.first.video;
    final summary = playing == null
        ? 'الفيديو لسه مفتحش'
        : 'الفيديو شغال: ${playing.codecLabel.isEmpty ? 'كودك مش معروف' : playing.codecLabel}'
            ' · ${playing.width ?? '?'}×${playing.height ?? '?'}'
            ' · الموضع ${_clock(playing.position)}'
            ' · ${EngineVideo.engineName} سوفتوير';
    return VideoDiagnostic(
      lines: lines,
      errorLine: error == null
          ? ''
          : 'الخطأ: ${error.file} — ${error.reason}',
      collapsed: moving && !freshError,
      summary: summary,
    );
  }

  /// The panel's real size and refresh rate, as the system reports them.
  String _displayLine(BuildContext context) {
    final media = MediaQuery.maybeOf(context);
    final size = media?.size ?? const Size(1920, 1080);
    final ratio = media?.devicePixelRatio ?? 1;
    final pixels =
        '${(size.width * ratio).round()}×${(size.height * ratio).round()}';
    var hertz = '';
    try {
      final rate = View.maybeOf(context)?.display.refreshRate;
      if (rate != null && rate > 0) hertz = ' · ${rate.round()} هرتز';
    } on Object {
      hertz = '';
    }
    return '$pixels بكسل$hertz';
  }

  /// A folder the screen looks in, with its path, whether it is there and how
  /// many files it holds. The path is isolated left to right so the slashes do
  /// not jump to the wrong end of an Arabic line.
  String _dirLine(Directory? dir) {
    if (dir == null) return 'مفيش فلاشة — الشاشة مش لاقية مكان تخزين';
    final path = '\u202A${dir.path}\u202C';
    var exists = false;
    var count = 0;
    try {
      exists = dir.existsSync();
      if (exists) {
        count = dir.listSync().whereType<File>().length;
      }
    } on Object {
      return '$path — موجودة بس مش مقروءة';
    }
    return exists ? '$path — موجودة · $count ملف' : '$path — مش موجودة';
  }

  /// One video file: whether it is on the flash drive and how big it is.
  String _fileLine(File file, String name) {
    final path = '\u202A${file.path}\u202C';
    try {
      if (!file.existsSync()) return 'الملف: $name — ناقص ($path)';
      final mb = (file.lengthSync() / (1024 * 1024)).toStringAsFixed(1);
      return 'الملف: $name — موجود · $mb ميجا';
    } on Object {
      return 'الملف: $name — مش مقروء ($path)';
    }
  }

  /// `m:ss` for a duration, so a photo shows how far the clip got.
  String _clock(Duration value) {
    final minutes = value.inMinutes;
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.service;
    // The service reads its saved settings asynchronously; until that lands
    // there is nothing to draw and nothing to pair with, so the screen shows
    // the starting line instead of failing to build.
    if (!service.ready) {
      return ColoredBox(
        color: const Color(0xFFFFFFFF),
        child: Center(
          child: Text(ScreenView.startupLine, style: KayanDesign.body),
        ),
      );
    }
    final playback = service.playback;
    final manifest = playback.manifest;
    // The show's font covers every piece of text on the screen: the store name,
    // the part titles, the error lines and the ticker. A show that names no
    // font keeps the screen's own face.
    final showFont =
        KayanFonts.showFamily(manifest.font, manifest.ticker.fontFamily);
    KayanDesign.useFamily(showFont);
    final products = <ProductCard>[
      for (var index = 0; index < playback.images.length; index++)
        ProductCard(
          playback.images[index].title.isNotEmpty
              ? playback.images[index].title
              : playback.images[index].file,
          ScreenView.demoProducts[index % ScreenView.demoProducts.length].tone,
          ScreenView.demoProducts[index % ScreenView.demoProducts.length].icon,
          imagePath: _mediaPath(service, playback.images[index].file),
        ),
    ];

    final videos = <VideoCard>[
      for (final item in playback.videos)
        VideoCard(item.title.isNotEmpty ? item.title : item.file),
    ];

    final nowIndex = playback.currentVideo == null
        ? 0
        : playback.videos.indexWhere(
            (item) => item.file == playback.currentVideo!.file,
          );
    final controller = playback.videoController;
    final hasVideo = controller != null && !playback.suspended;

    final layout = manifest.effectiveLayout;
    final slotViews = <SlotView>[
      for (final slot in playback.slots)
        SlotView(
          id: slot.spec.id,
          title: slot.file == null
              ? ''
              : (playback.titleOf(slot.file!) ?? slot.file!),
          imagePath: slot.file == null ? null : _mediaPath(service, slot.file!),
          nextImagePath: slot.spec.kind != SlotKind.video
              ? _mediaPath(
                  service,
                  slot.spec.fileAt(slot.spec.nextIndex(slot.index)) ?? '',
                )
              : null,
          fit: slot.spec.fit,
          index: slot.index,
          count: slot.spec.files.length,
          hasVideo: slot.spec.kind == SlotKind.video,
          videoProblem: slot.videoFailed
              ? (slot.missing ? 'الملف مش موجود' : 'الفيديو مش شغال')
              : (slot.videoStalled ? 'الفيديو مش شغال' : ''),
          rotation: slot.spec.rotation,
        ),
    ];
    final slotSurfaces = <String, Widget>{
      for (final slot in playback.slots)
        if (!playback.suspended && slot.controller != null)
          slot.spec.id: Video(
            controller: slot.controller!,
            // Fill the part, always. A video kept whole inside a part of a
            // different shape leaves black bars around it, and on a shop
            // screen that reads as a broken picture. The clip is cropped at
            // its edges instead, never stretched.
            fit: BoxFit.cover,
            controls: NoVideoControls,
            wakelock: false,
          ),
    };

    final (problemTitle, problemFix) = _problem(service);

    final view = ScreenView(
      storeName: service.brand.displayName,
      brandLogoPath: _brandLogo(service),
      headerVisible: service.display.headerVisible,
      showDiagnosticsPeek: _peek,
      showDiagnostics: service.diagnosticsOpen,
      mode: switch (manifest.mode) {
        PlayMode.images => ScreenMode.images,
        PlayMode.video => ScreenMode.videos,
        PlayMode.both => ScreenMode.both,
      },
      online: service.managerConnected,
      backgroundColor: KayanDesign.colorFrom(
        manifest.backgroundColor,
        fallback: const Color(0xFFFFFFFF),
      ),
      shadow: manifest.shadow,
      products: products,
      videos: videos,
      nowVideo: nowIndex < 0 ? 0 : nowIndex,
      videoProgress: playback.progress,
      videoProgressTick: playback.progressTick,
      slots: slotViews,
      arrangement: layout.arrangement,
      gap: layout.gap,
      tickerEnabled:
          manifest.ticker.enabled && manifest.ticker.text.trim().isNotEmpty,
      tickerText: manifest.ticker.text,
      tickerLeftToRight: manifest.ticker.direction == TickerDirection.ltr,
      tickerBackground: manifest.ticker.background,
      tickerColor: manifest.ticker.color,
      // A ticker that names its own family keeps it; one that does not follows
      // the show's font like the rest of the screen.
      tickerFontFamily: _tickerFamily(manifest, showFont),
      tickerFontSize: manifest.ticker.fontSize,
      tickerBold: manifest.ticker.bold,
      tickerSpeed: manifest.ticker.speed,
      tickerX: manifest.ticker.x,
      tickerY: manifest.ticker.y,
      tickerWidth: manifest.ticker.width,
      callActive: service.call != null,
      callFrom: service.call?.from ?? '',
      startup: !service.started,
      waiting: layout.explicitSlots && layout.slots.isEmpty,
      empty: manifest.playlistId.isEmpty,
      problemTitle: problemTitle,
      problemFix: problemFix,
      kioskExit: _kioskOpen,
      kioskError: _kioskError,
      // A flash drive that is in the port but cannot be written to says so;
      // otherwise a screen playing from its own memory says there is no drive.
      storageNote: service.media.storageNote.isNotEmpty
          ? service.media.storageNote
          : (service.media.usingFallback
              ? ScreenView.internalStorageNote
              : ''),
      frameLine: service.frames.line,
      pin: service.pin,
      ipLine: '${service.localIp}:$kDefaultHttpPort',
      showPairing: !service.hasPairing,
      brokenFiles: playback.brokenFiles,
      brokenReasons: playback.brokenReasons,
      volumeSummary: service.media.volumeSummary,
      diagnostics: [
        ...service.media.diagnostics,
        if (service.callLine.isNotEmpty) service.callLine,
        ...service.recentCommands,
      ],
      healthLine: buildHealthLine(
        versionCode: installedVersionCode(),
        managerConnected: service.managerConnected,
        lastCommand: service.lastCommand,
      ),
      videoDiagnostic:
          kVideoDiagnostic ? _videoDiagnostic(service, playback, context) : null,
      healthAlarm: buildAlarmLine(
        lastCommand: service.lastCommand,
        playerError: playback.lastPlayerError,
        missingFile: playback.missingFile ?? '',
      ),
      beaconLine: service.beaconLine,
      beaconLog: service.beaconLog,
    );

    return Scaffold(
      backgroundColor: KayanDesign.colorFrom(
        manifest.backgroundColor,
        fallback: const Color(0xFFFFFFFF),
      ),
      body: Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        child: GestureDetector(
          // The kiosk exit window is the only input on the screen: a long press
          // anywhere opens it, and it needs the exit password.
          onTap: _peekDiagnostics,
          onLongPress: _openKiosk,
          child: ReceptionScreen(
            view: view,
            videoSurface: hasVideo
                ? Video(
                    controller: controller,
                    fit: BoxFit.cover,
                    controls: NoVideoControls,
                    wakelock: false,
                  )
                : null,
            slotSurfaces: slotSurfaces,
            // A television has no keyboard: the exit password is typed on a
            // pad the remote drives, so leaving kiosk needs no touch at all.
            kioskKeypad: KioskKeypad(
              length: _password.text.length,
              onDigit: (digit) => setState(() => _password.text =
                  _password.text + digit),
              onBackspace: () => setState(() {
                final text = _password.text;
                if (text.isNotEmpty) {
                  _password.text = text.substring(0, text.length - 1);
                }
              }),
              onSubmit: () => unawaited(_submitKiosk()),
            ),
            onKioskEnter: () => unawaited(_submitKiosk()),
            onKioskCancel: () => setState(() {
              _kioskOpen = false;
              _kioskError = false;
              _password.clear();
            }),
          ),
        ),
      ),
    );
  }

  /// The logo file the manager sent, when it is on the flash drive.
  String? _brandLogo(ScreenService service) {
    final file = service.brandLogo;
    if (file == null) return null;
    return file.path;
  }

  /// The full path of a media file on the flash drive, when it is there.
  String? _mediaPath(ScreenService service, String file) {
    final dir = service.media.mediaDir;
    if (dir == null) return null;
    final path = '${dir.path}/$file';
    return path;
  }

  /// Which of the three problem boxes the screen shows, if any. The text is
  /// the official text from spec 709 v2.3, section 9.
  /// The family the ticker line draws with: its own when it names one, else the
  /// show's. [KayanFonts.system] means the device font.
  String _tickerFamily(PlaylistManifest manifest, String showFont) {
    final own = manifest.ticker.fontFamily == TickerConfig.defaultFontFamily
        ? null
        : KayanFonts.resolve(manifest.ticker.fontFamily);
    final chosen = own ?? showFont;
    return chosen.isEmpty ? KayanFonts.system : chosen;
  }

  (String, String) _problem(ScreenService service) {
    final media = service.media;
    // No flash drive is not a problem: the screen keeps working on its own
    // storage and says so quietly in the status bar. The red box is for the
    // case where there is nowhere to write at all.
    if (media.mediaDir == null) {
      return (ScreenView.usbMissingTitle, ScreenView.usbMissingFix);
    }
    // A storage that is nearly full says so on the screen itself: a show that
    // stops halfway through a send is worse than a plain warning.
    if (media.spaceLow) {
      return (ScreenView.storageFullTitle, ScreenView.storageFullFix);
    }
    final error = playbackErrorOf(service);
    if (error.contains('مساحة')) {
      return (ScreenView.usbFullTitle, ScreenView.usbFullFix);
    }
    if (error.isNotEmpty) {
      return (ScreenView.failedTitle, ScreenView.failedFix);
    }
    return ('', '');
  }
}

/// The error the screen would report, from the flash drive or the player.
String playbackErrorOf(ScreenService service) => service.media.error.isNotEmpty
    ? service.media.error
    : service.playback.error;
