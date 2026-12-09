import 'dart:async';

import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../build_info.dart';
import '../health_line.dart';
import '../services/screen_service.dart';
import 'v2/design.dart';
import 'v2/fonts.dart';
import 'v2/reception_screen.dart';
import 'v2/screen_state.dart';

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
    final hasVideo = controller != null &&
        controller.value.isInitialized &&
        !playback.suspended;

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
          rotation: slot.spec.rotation,
        ),
    ];
    final slotSurfaces = <String, Widget>{
      for (final slot in playback.slots)
        if (!playback.suspended &&
            slot.video != null &&
            slot.video!.value.isInitialized)
          slot.spec.id: VideoPlayer(slot.video!),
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
      storageNote:
          service.media.usingFallback ? ScreenView.internalStorageNote : '',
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
            videoSurface: hasVideo ? VideoPlayer(controller) : null,
            slotSurfaces: slotSurfaces,
            passwordField: TextField(
              controller: _password,
              obscureText: true,
              autofocus: true,
              textDirection: TextDirection.ltr,
              style: KayanDesign.body,
              onSubmitted: (_) => unawaited(_submitKiosk()),
              decoration: const InputDecoration(
                isDense: true,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                border: OutlineInputBorder(),
              ),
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
