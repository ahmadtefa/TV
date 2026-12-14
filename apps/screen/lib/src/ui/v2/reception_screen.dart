import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../services/slot_player.dart' show shortPlayerError;
import 'design.dart';
import 'screen_state.dart';
import 'video_diagnostic.dart';
import 'media_image.dart';
import 'slots_panel.dart';
import 'package:flutter/scheduler.dart';

/// The reception screen exactly as spec 709 v2.3 describes it: a top bar, a
/// one-section status bar, the image and video panels, the ticker, and the
/// overlay states (call, receiving, problems, startup, kiosk exit).
///
/// It is a pure widget: it takes a [ScreenView] and paints it. The live page
/// feeds it from the screen service, and the golden tests feed it the twelve
/// states from section 9.
class ReceptionScreen extends StatelessWidget {
  const ReceptionScreen({
    super.key,
    required this.view,
    this.passwordField,
    this.kioskKeypad,
    this.onKioskEnter,
    this.onKioskCancel,
    this.videoSurface,
    this.slotSurfaces,
  });

  final ScreenView view;

  /// The password input for the kiosk exit window; the golden tests pass a
  /// static stand-in, the app passes a real field.
  final Widget? passwordField;

  /// The exit password pad drawn for a television remote. When it is set it
  /// replaces the text field, so the window needs neither keyboard nor touch.
  final Widget? kioskKeypad;
  final VoidCallback? onKioskEnter;
  final VoidCallback? onKioskCancel;

  /// The live video surface, when the app has one playing.
  final Widget? videoSurface;

  /// A video surface per slot id, for the parts layout.
  final Map<String, Widget>? slotSurfaces;

  @override
  Widget build(BuildContext context) {
    final showTicker = view.tickerEnabled &&
        !view.callActive &&
        !view.startup &&
        !view.kioskExit &&
        !view.receiving &&
        !view.hasProblem;

    // Parts fill the screen edge to edge: the white shows only in the thin
    // gap between them, never as a frame around them.
    final fullBleed = !view.startup &&
        !view.waiting &&
        !view.empty &&
        (view.slots.isNotEmpty || view.mode == ScreenMode.videos);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: ColoredBox(
        color: const Color(0xFFFFFFFF),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (view.headerVisible) ...[
              _TopBar(storeName: view.storeName, logoPath: view.brandLogoPath),
              _StatusBar(
                online: view.online,
                note: view.storageNote,
                summary: view.volumeSummary,
                beacon: view.beaconLine,
              ),
            ],
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Padding(
                    padding: fullBleed
                        ? EdgeInsets.zero
                        : EdgeInsets.fromLTRB(
                            KayanDesign.sideMargin,
                            24,
                            KayanDesign.sideMargin,
                            // The status line sits in the margin's place, so a
                            // show that filled the screen keeps its height.
                            view.healthLine.isEmpty
                                ? KayanDesign.bottomMargin
                                : 16,
                          ),
                    child: _body(),
                  ),
                  if (view.callActive) _CallOverlay(title: view.callTitle),
                  if (view.receiving)
                    _ReceivingOverlay(progress: view.receiveProgress),
                  if (view.hasProblem)
                    _ProblemOverlay(
                        title: view.problemTitle, fix: view.problemFix),
                  if (view.showDiagnosticsPeek && !view.headerVisible)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      child: _DiagnosticsPeek(
                        beacon: view.beaconLine,
                        volumes: view.volumeSummary,
                        address: view.ipLine,
                        pin: view.pin,
                      ),
                    ),
                  if (showTicker && view.tickerFloating)
                    Positioned.fill(child: _floatingTicker(view)),
                  // The video diagnosis sits over everything: it is what the
                  // screen is being asked about, and it must be photographable.
                  if (view.videoDiagnostic != null)
                    VideoDiagnosticPanel(diagnostic: view.videoDiagnostic!),
                  if (view.showDiagnostics)
                    _DiagnosticsWindow(
                      frameLine: view.frameLine,
                      diagnostics: view.diagnostics,
                      brokenReasons: view.brokenReasons,
                      volumeSummary: view.volumeSummary,
                      storageNote: view.storageNote,
                      address: view.ipLine,
                      pin: view.pin,
                    ),
                  if (view.kioskExit)
                    _KioskExitWindow(
                      passwordField: passwordField,
                      kioskKeypad: kioskKeypad,
                      error: view.kioskError,
                      pin: view.pin,
                      address: view.ipLine,
                      diagnostics: view.diagnostics,
                      frameLine: view.frameLine,
                      beaconLog: view.beaconLog,
                      onEnter: onKioskEnter,
                      onCancel: onKioskCancel,
                    ),
                ],
              ),
            ),
            if (view.brokenFiles.isNotEmpty)
              _BrokenStrip(
                  files: view.brokenFiles, reasons: view.brokenReasons),
            if (view.showPairing)
              _PairingStrip(pin: view.pin, address: view.ipLine),
            if (view.healthLine.isNotEmpty)
              _HealthStrip(line: view.healthLine, alarm: view.healthAlarm),
            if (showTicker && !view.tickerFloating) _ticker(view),
          ],
        ),
      ),
    );
  }

  /// The ticker as the manager configured it: direction, colours, font, size,
  /// speed and place.
  Widget _ticker(ScreenView view) => _Ticker(
        text: view.tickerText,
        leftToRight: view.tickerLeftToRight,
        background: view.tickerBackground,
        color: view.tickerColor,
        fontFamily: view.tickerFontFamily,
        fontSize: view.tickerFontSize,
        speed: view.tickerSpeed,
        bold: view.tickerBold,
        shadow: view.shadow,
        transparent: view.tickerTransparent,
      );

  /// The ticker at a chosen place on the screen, for a manager that moved it
  /// off the bottom strip. Fractions of the screen become pixels here, and the
  /// box is kept inside the screen whatever the size or orientation.
  Widget _floatingTicker(ScreenView view) => LayoutBuilder(
        builder: (context, constraints) {
          final height = KayanDesign.tickerBarHeight(view.tickerFontSize);
          final width = constraints.maxWidth * view.tickerWidth;
          final left = (constraints.maxWidth * view.tickerX)
              .clamp(0.0, constraints.maxWidth - width);
          final top = view.tickerY >= 0.999
              ? constraints.maxHeight - height
              : (constraints.maxHeight * view.tickerY)
                  .clamp(0.0, constraints.maxHeight - height);
          return Stack(
            children: [
              Positioned(
                left: left,
                top: top,
                width: width,
                child: _ticker(view),
              ),
            ],
          );
        },
      );

  Widget _body() {
    if (view.startup) {
      return _Startup(logoPath: view.brandLogoPath, storeName: view.storeName);
    }
    if (view.waiting) {
      return _Waiting(logoPath: view.brandLogoPath, storeName: view.storeName);
    }
    if (view.empty) return _EmptyContent(mode: view.mode);
    if (view.slots.isNotEmpty) {
      return SlotsPanel(view: view, surfaces: slotSurfaces ?? const {});
    }
    switch (view.mode) {
      case ScreenMode.both:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _ImagesPanel(
                products: view.products.take(6).toList(),
                columns: 3,
              ),
            ),
            const SizedBox(width: 24),
            Expanded(
              child: _VideosPanel(
                view: view,
                compact: true,
                surface: videoSurface,
              ),
            ),
          ],
        );
      case ScreenMode.images:
        return _ImagesPanel(products: view.products, columns: 4);
      case ScreenMode.videos:
        return _VideosPanel(view: view, compact: false, surface: videoSurface);
    }
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({this.storeName = 'كيان', this.logoPath});

  final String storeName;
  final String? logoPath;

  @override
  Widget build(BuildContext context) => Container(
        height: KayanDesign.topBarHeight,
        color: KayanDesign.bar,
        padding: const EdgeInsets.symmetric(horizontal: KayanDesign.sideMargin),
        child: Row(
          children: [
            // The Kayan lockup (mark + word) in place of the store name; the
            // "Integrated Solutions" line of the full logo is too small to read
            // from across the room, so the short lockup is used here.
            // The logo the manager sent when there is one, otherwise the
            // lockup that ships inside the app.
            if (logoPath != null)
              Image.file(
                File(logoPath!),
                height: 54,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stack) => Image.asset(
                  'assets/brand/kayan-wordmark.png',
                  height: 54,
                  fit: BoxFit.contain,
                ),
              )
            else
              Image.asset(
                'assets/brand/kayan-wordmark.png',
                height: 54,
                fit: BoxFit.contain,
              ),
            const Spacer(),
            Text(ScreenView.screenName, style: KayanDesign.screenName),
          ],
        ),
      );
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({
    required this.online,
    this.note = '',
    this.summary = '',
    this.beacon = '',
  });

  final bool online;
  final String note;

  /// How many storage places the screen can see.
  final String summary;

  /// Proof the discovery signal is going out, with this screen's address and
  /// the time of the last one.
  final String beacon;

  @override
  Widget build(BuildContext context) {
    final color = online ? KayanDesign.secondary : KayanDesign.red;
    return Container(
      height: KayanDesign.statusBarHeight,
      color: online ? KayanDesign.panel : KayanDesign.redBar,
      padding: const EdgeInsets.symmetric(horizontal: KayanDesign.sideMargin),
      child: Row(
        children: [
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              color: online ? KayanDesign.ink : KayanDesign.red,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            online ? ScreenView.onlineText : ScreenView.offlineText,
            style: KayanDesign.style(26, color: color),
          ),
          if (note.isNotEmpty) ...[
            const SizedBox(width: 28),
            Flexible(
              child: Text(
                note,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KayanDesign.style(24, color: KayanDesign.secondary),
              ),
            ),
          ],
          const Spacer(),
          if (beacon.isNotEmpty)
            Flexible(
              child: Text(
                beacon,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KayanDesign.style(22, color: KayanDesign.tertiary),
              ),
            ),
          if (summary.isNotEmpty) ...[
            const SizedBox(width: 20),
            Flexible(
              child: Text(
                summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KayanDesign.style(22, color: KayanDesign.tertiary),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PanelFrame extends StatelessWidget {
  const _PanelFrame({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        decoration: KayanDesign.card,
        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: KayanDesign.panelTitle),
            const SizedBox(height: 12),
            Container(height: 1, color: KayanDesign.edge),
            const SizedBox(height: 16),
            Expanded(child: child),
          ],
        ),
      );
}

class _ImagesPanel extends StatelessWidget {
  const _ImagesPanel({required this.products, required this.columns});

  final List<ProductCard> products;
  final int columns;

  @override
  Widget build(BuildContext context) => _PanelFrame(
        title: ScreenView.imagesPanelTitle,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final rows = (products.length / columns).ceil();
            final items = products.take(columns * rows).toList();
            final cellWidth =
                (constraints.maxWidth - (columns - 1) * 16) / columns;
            return Column(
              children: [
                for (var row = 0; row < rows; row++) ...[
                  if (row > 0) const SizedBox(height: 16),
                  Expanded(
                    child: Row(
                      children: [
                        for (var column = 0; column < columns; column++) ...[
                          if (column > 0) const SizedBox(width: 16),
                          Expanded(
                            child: row * columns + column < items.length
                                ? _ProductTile(
                                    product: items[row * columns + column],
                                    nameHeight: _nameHeightForRow(
                                      items,
                                      row,
                                      columns,
                                      cellWidth,
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      );

  /// Every card in a row gets the height of the longest name in that row, so
  /// the pictures stay the same size and the row stays straight.
  double _nameHeightForRow(
    List<ProductCard> items,
    int row,
    int columns,
    double cellWidth,
  ) {
    var lines = 1;
    for (var column = 0; column < columns; column++) {
      final index = row * columns + column;
      if (index >= items.length) continue;
      final painter = TextPainter(
        text: TextSpan(
          text: items[index].name,
          style: KayanDesign.productName,
        ),
        textDirection: TextDirection.rtl,
        maxLines: 6,
      )..layout(maxWidth: cellWidth - 16);
      final count = painter.computeLineMetrics().length;
      if (count > lines) lines = count;
    }
    return 52 + (lines - 1) * 42;
  }
}

class _ProductTile extends StatelessWidget {
  const _ProductTile({required this.product, this.nameHeight = 52});

  final ProductCard product;

  /// Height of the white name bar, the same for every card in the row.
  final double nameHeight;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: const Color(0xFFFFFFFF),
          border: Border.all(color: KayanDesign.edge),
          borderRadius: const BorderRadius.all(Radius.circular(14)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: 1,
                  child: product.imagePath == null
                      ? ColoredBox(color: product.tone)
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            // The tile is small on screen, so the picture is
                            // decoded at the tile's size, not the camera's.
                            final dpr =
                                MediaQuery.maybeOf(context)?.devicePixelRatio ??
                                    1.0;
                            final target = (constraints.maxWidth * dpr).ceil();
                            return MediaImage(
                              path: product.imagePath!,
                              fit: BoxFit.cover,
                              cacheWidth: target > 0 ? target : null,
                            );
                          },
                        ),
                ),
              ),
            ),
            SizedBox(
              height: nameHeight,
              child: Container(
                color: const Color(0xFFFFFFFF),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  product.name,
                  style: KayanDesign.productName,
                  textAlign: TextAlign.center,
                  softWrap: true,
                ),
              ),
            ),
          ],
        ),
      );
}

class _VideosPanel extends StatelessWidget {
  const _VideosPanel({
    required this.view,
    required this.compact,
    this.surface,
  });

  final ScreenView view;
  final Widget? surface;

  /// In the "both" mode the player and the next list stack; in "videos only"
  /// the player sits on the right at 16:9 and the list on the left.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final now = view.videos.isEmpty
        ? ''
        : view.videos[view.nowVideo % view.videos.length].title;
    final next = <VideoCard>[
      for (var i = 1; i < view.videos.length; i++) view.videos[i],
    ];

    final player =
        _Player(
          title: now,
          progress: view.videoProgress,
          progressTick: view.videoProgressTick,
          child: surface,
        );
    final nextList = _NextList(items: next);

    return _PanelFrame(
      title: ScreenView.videosPanelTitle,
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 3, child: player),
                const SizedBox(height: 16),
                Expanded(flex: 2, child: nextList),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 2, child: player),
                const SizedBox(width: 20),
                Expanded(child: nextList),
              ],
            ),
    );
  }
}

class _Player extends StatelessWidget {
  const _Player({
    required this.title,
    required this.progress,
    this.progressTick,
    this.child,
  });

  final String title;
  final double progress;

  /// The clip's own clock, when there is one. The bar follows it without the
  /// screen being rebuilt.
  final ValueListenable<double>? progressTick;

  /// The real video surface when the app plays one; the golden tests leave it
  /// empty and the title stands alone.
  final Widget? child;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(10)),
        child: ColoredBox(
          color: const Color(0xFF1A1A1A),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (child != null)
                Positioned.fill(child: child!)
              else
                Align(
                  alignment: Alignment.center,
                  child: Text(
                    title,
                    style: KayanDesign.videoTitle,
                    textAlign: TextAlign.center,
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _ProgressLine(
                  value: progress,
                  tick: progressTick,
                ),
              ),
            ],
          ),
        ),
      );
}

/// The thin line under the video. It listens to the clip's clock itself, so
/// the four ticks a second that move it do not touch the rest of the screen.
class _ProgressLine extends StatelessWidget {
  const _ProgressLine({required this.value, this.tick});

  final double value;
  final ValueListenable<double>? tick;

  Widget _line(double progress) => Column(
        children: [
          Container(
            height: 6,
            color: const Color(0x33FFFFFF),
            child: FractionallySizedBox(
              alignment: Alignment.centerRight,
              widthFactor: progress.clamp(0.0, 1.0),
              child: Container(color: KayanDesign.panel),
            ),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final listenable = tick;
    if (listenable == null) return _line(value);
    return ValueListenableBuilder<double>(
      valueListenable: listenable,
      builder: (context, progress, _) => _line(progress),
    );
  }
}

class _NextList extends StatelessWidget {
  const _NextList({required this.items});

  final List<VideoCard> items;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(ScreenView.nextLabel, style: KayanDesign.style(28, weight: 700)),
          const SizedBox(height: 10),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFFFF),
                  border: Border.all(color: KayanDesign.edge),
                  borderRadius: const BorderRadius.all(Radius.circular(10)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 128,
                      height: 72,
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A1A1A),
                        borderRadius:
                            const BorderRadius.all(Radius.circular(8)),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        item.title,
                        style: KayanDesign.style(28, color: KayanDesign.ink),
                        softWrap: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
}

class _Ticker extends StatefulWidget {
  const _Ticker({
    required this.text,
    this.leftToRight = false,
    this.background = '#333333',
    this.color = '#FFFFFF',
    this.fontFamily = 'Tajawal',
    this.fontSize = 30,
    this.speed = 60,
    this.bold = false,
    this.shadow = false,
    this.transparent = false,
  });

  final String text;

  /// Left to right instead of the Arabic right to left.
  final bool leftToRight;

  /// `#RRGGBB` behind the text, ignored when [transparent].
  final String background;
  final String color;
  final String fontFamily;
  final int fontSize;

  /// Logical pixels per second, straight from the manager program.
  final int speed;
  final bool bold;

  /// Soft shadow behind the letters, for a ticker over a bright picture.
  final bool shadow;

  /// No bar behind the text: it floats over the pictures and videos and
  /// carries a soft shadow so it stays readable on a light photo.
  final bool transparent;

  @override
  State<_Ticker> createState() => _TickerState();
}

class _TickerState extends State<_Ticker> with SingleTickerProviderStateMixin {
  /// Seconds since the line started moving. The position is worked out from
  /// this and the manager's speed, so the line travels at exactly the speed the
  /// manager set and the next pass begins the instant it leaves the strip:
  /// there is no pause of our own, and none that grows with the text.
  final ValueNotifier<double> _seconds = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker(_tick);

  void _tick(Duration elapsed) {
    _seconds.value = elapsed.inMicroseconds / 1000000;
  }

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  @override
  void didUpdateWidget(_Ticker oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new text or speed starts the line again from its first position.
    if (oldWidget.text != widget.text || oldWidget.speed != widget.speed) {
      _ticker.stop();
      _seconds.value = 0;
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _seconds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = KayanDesign.style(
      widget.fontSize.toDouble(),
      weight: widget.bold ? 700 : 400,
      color: KayanDesign.colorFrom(widget.color, fallback: KayanDesign.panel),
      family: widget.fontFamily == 'system' ? null : widget.fontFamily,
    );
    final style = widget.transparent || widget.shadow
        ? base.copyWith(
            // Two shadows: a tight one that draws the letter edge and a wide
            // soft one that lifts the text off a light photo.
            shadows: const [
              Shadow(
                color: Color(0xE6000000),
                blurRadius: 3,
                offset: Offset(0, 1),
              ),
              Shadow(
                color: Color(0xB3000000),
                blurRadius: 14,
                offset: Offset(0, 2),
              ),
            ],
          )
        : base;
    // Whole pixels: a fractional height leaves the column a fraction short and
    // Flutter paints an overflow stripe over the ticker.
    final height = KayanDesign.tickerBarHeight(widget.fontSize);
    final labelStyle = KayanDesign.tickerLabel.copyWith(color: style.color);
    final lineDirection = Directionality.of(context);
    final labelWidth = (TextPainter(
      text: TextSpan(text: ScreenView.tickerLabel, style: labelStyle),
      textDirection: TextDirection.rtl,
      maxLines: 1,
    )..layout())
        .width;
    return LayoutBuilder(builder: (context, bar) {
      // A bar too narrow for the label would leave the text no room at all, so
      // it drops the label and the gap and takes the slim padding.
      final showLabel = !widget.transparent &&
          (!bar.hasBoundedWidth ||
              KayanDesign.tickerLabelFits(bar.maxWidth, labelWidth));
      return Container(
        height: height,
        color: widget.transparent
            ? null
            : KayanDesign.colorFrom(widget.background),
        padding: EdgeInsets.symmetric(
          horizontal: showLabel ? KayanDesign.sideMargin : 16,
        ),
        child: Row(
          children: [
            if (showLabel) ...[
              Text(ScreenView.tickerLabel, style: labelStyle),
              const SizedBox(width: KayanDesign.tickerLabelGap),
            ],
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // The line has to cross the whole strip and its own width, so
                  // the wait between passes is the width plus the text, not a
                  // guessed multiple of the strip.
                  final painter = TextPainter(
                    text: TextSpan(text: widget.text, style: style),
                    textDirection: TextDirection.rtl,
                    maxLines: 1,
                  )..layout();
                  final textWidth = painter.width;
                  final viewport =
                      constraints.maxWidth < 0 ? 0.0 : constraints.maxWidth;
                  final travel = viewport + textWidth < 1 ? 1.0 : viewport + textWidth;
                  final speed = widget.speed < 1 ? 1 : widget.speed;
                  return ClipRect(
                    child: ValueListenableBuilder<double>(
                      valueListenable: _seconds,
                      builder: (context, seconds, child) {
                        // Right to left starts at the right edge and walks out;
                        // left to right starts off the left edge and comes in.
                        // The line enters from the far edge and leaves past the
                        // other one, so no pass ever leaves the strip empty for
                        // longer than the line itself. The phase starts the line
                        // fully inside, so the strip is never blank on the first
                        // frame after a change.
                        // The line walks the strip plus its own width and then
                        // wraps: the frame it leaves one edge it is already
                        // coming in at the other. It starts with its own
                        // beginning against the edge it enters from, so a new
                        // text shows its first letter at once instead of
                        // dropping the viewer into the middle of the line.
                        final walked = (seconds * speed + textWidth) % travel;
                        final offset = widget.leftToRight
                            ? -textWidth + walked
                            : viewport - walked;
                        return Transform.translate(
                          offset: Offset(offset, 0),
                          child: child,
                        );
                      },
                      // The letters are painted once into their own layer and
                      // only the layer is moved afterwards. Without this the
                      // text, its two blurred shadows included, was painted
                      // again on every frame, which is what made the line
                      // stutter on a slow box.
                      //
                      // The box is pinned to the left with an explicit LTR
                      // direction: Alignment.centerLeft flips to the right on an
                      // RTL screen, which put the line's first word in the
                      // middle of the strip. The line itself keeps the screen's
                      // own direction.
                      // The line is given its measured width so it keeps it:
                      // inside the strip's own width a long line was squeezed
                      // into the strip and painted from its middle. The box is
                      // placed by the offset alone, and the text keeps the
                      // screen's direction.
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: OverflowBox(
                          minWidth: textWidth,
                          maxWidth: textWidth,
                          alignment: Alignment.centerLeft,
                          child: RepaintBoundary(
                            child: Directionality(
                              textDirection: lineDirection,
                              child: Text(
                                widget.text,
                                style: style,
                                maxLines: 1,
                                softWrap: false,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      );
    });
  }
}

class _CallOverlay extends StatelessWidget {
  const _CallOverlay({required this.title});

  /// The caller's name, or the plain word when the manager sent none.
  final String title;

  @override
  Widget build(BuildContext context) => Container(
        color: const Color(0xCC000000),
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 380,
              height: 380,
              padding: const EdgeInsets.all(24),
              decoration: const BoxDecoration(
                color: KayanDesign.red,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: KayanDesign.callWord,
              ),
            ),
            const SizedBox(height: 28),
            Text(ScreenView.callLine, style: KayanDesign.callLine),
          ],
        ),
      );
}

class _ReceivingOverlay extends StatelessWidget {
  const _ReceivingOverlay({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) => Container(
        color: const Color(0xB3000000),
        alignment: Alignment.center,
        child: Container(
          width: 980,
          decoration: KayanDesign.card,
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(ScreenView.receivingTitle,
                  style: KayanDesign.style(36, weight: 700)),
              const SizedBox(height: 16),
              Text(ScreenView.receivingLine, style: KayanDesign.body),
              const SizedBox(height: 24),
              _ProgressBar(value: progress, width: null),
            ],
          ),
        ),
      );
}

class _ProblemOverlay extends StatelessWidget {
  const _ProblemOverlay({required this.title, required this.fix});

  final String title;
  final String fix;

  @override
  Widget build(BuildContext context) => Container(
        color: const Color(0x66000000),
        alignment: Alignment.center,
        child: Container(
          width: 1080,
          decoration: KayanDesign.problemBox,
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: KayanDesign.problem),
              const SizedBox(height: 10),
              Text(fix, style: KayanDesign.problem),
            ],
          ),
        ),
      );
}

class _Startup extends StatelessWidget {
  const _Startup({this.logoPath, this.storeName = 'كيان'});

  final String? logoPath;
  final String storeName;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // The full logo, tagline included: there is room for it here.
          if (logoPath != null)
            Image.file(
              File(logoPath!),
              height: 190,
              fit: BoxFit.contain,
              errorBuilder: (context, error, stack) => Image.asset(
                'assets/brand/kayan-logo.png',
                height: 190,
                fit: BoxFit.contain,
              ),
            )
          else
            Image.asset(
              'assets/brand/kayan-logo.png',
              height: 190,
              fit: BoxFit.contain,
            ),
          const SizedBox(height: 12),
          Text(storeName, style: KayanDesign.style(44)),
          const SizedBox(height: 48),
          _ProgressBar(width: 520),
          const SizedBox(height: 20),
          Text(ScreenView.startupLine, style: KayanDesign.body),
        ],
      );
}

/// The screen with nothing to play: the logo, the store name and a still line.
/// No progress bar, because nothing is loading: the manager cleared the parts
/// and the screen is waiting for the next show.
class _Waiting extends StatelessWidget {
  const _Waiting({this.logoPath, this.storeName = 'كيان'});

  final String? logoPath;
  final String storeName;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (logoPath != null)
            Image.file(
              File(logoPath!),
              height: 190,
              fit: BoxFit.contain,
              errorBuilder: (context, error, stack) => Image.asset(
                'assets/brand/kayan-logo.png',
                height: 190,
                fit: BoxFit.contain,
              ),
            )
          else
            Image.asset(
              'assets/brand/kayan-logo.png',
              height: 190,
              fit: BoxFit.contain,
            ),
          const SizedBox(height: 12),
          Text(storeName, style: KayanDesign.style(44)),
          const SizedBox(height: 36),
          Text(ScreenView.waitingLine, style: KayanDesign.body),
        ],
      );
}

class _EmptyContent extends StatelessWidget {
  const _EmptyContent({required this.mode});

  final ScreenMode mode;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _EmptyPanel(
                  title: ScreenView.imagesPanelTitle,
                  line: ScreenView.emptyImages,
                ),
              ),
              const SizedBox(width: 24),
              Expanded(
                child: _EmptyPanel(
                  title: ScreenView.videosPanelTitle,
                  line: ScreenView.emptyVideos,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(ScreenView.emptyHint,
            style: KayanDesign.body, textAlign: TextAlign.center),
      ],
    );
  }
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({required this.title, required this.line});

  final String title;
  final String line;

  @override
  Widget build(BuildContext context) => _PanelFrame(
        title: title,
        child: Center(
          child:
              Text(line, style: KayanDesign.body, textAlign: TextAlign.center),
        ),
      );
}

/// The panel the manager opens from the laptop: the same numbers as the kiosk
/// window, with nothing to type. It closes on its own after the time the
/// manager asked for.
class _DiagnosticsWindow extends StatelessWidget {
  const _DiagnosticsWindow({
    required this.frameLine,
    required this.diagnostics,
    this.brokenReasons = const {},
    this.volumeSummary = '',
    this.storageNote = '',
    this.address = '',
    this.pin = '',
  });

  final String frameLine;
  final List<String> diagnostics;
  final Map<String, String> brokenReasons;
  final String volumeSummary;
  final String storageNote;
  final String address;
  final String pin;

  @override
  Widget build(BuildContext context) => Container(
        color: const Color(0x99000000),
        alignment: Alignment.center,
        child: Container(
          width: 900,
          decoration: KayanDesign.card,
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(ScreenView.diagnosticsPanelTitle,
                  style: KayanDesign.style(34, weight: 700)),
              const SizedBox(height: 16),
              Text(frameLine, style: KayanDesign.body),
              if (storageNote.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(storageNote, style: KayanDesign.body),
              ],
              if (volumeSummary.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(volumeSummary, style: KayanDesign.body),
              ],
              const SizedBox(height: 14),
              for (final line in diagnostics)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    line,
                    style: KayanDesign.style(21, color: KayanDesign.secondary),
                  ),
                ),
              if (brokenReasons.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(ScreenView.brokenTitle,
                    style: KayanDesign.style(21, weight: 700)),
                for (final entry in brokenReasons.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        entry.value.isEmpty
                            ? entry.key
                            : '${entry.key}: ${entry.value}',
                        style:
                            KayanDesign.style(18, color: KayanDesign.secondary),
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              Text(
                '${ScreenView.pairingTitle}: ${pin.isEmpty ? '—' : pin} · '
                '${ScreenView.addressLabel}: $address',
                style: KayanDesign.style(21, color: KayanDesign.secondary),
              ),
            ],
          ),
        ),
      );
}

class _KioskExitWindow extends StatelessWidget {
  const _KioskExitWindow({
    this.passwordField,
    this.kioskKeypad,
    required this.error,
    this.pin = '',
    this.address = '',
    this.diagnostics = const [],
    this.frameLine = '',
    this.beaconLog = const [],
    this.onEnter,
    this.onCancel,
  });

  final Widget? passwordField;
  final Widget? kioskKeypad;
  final bool error;

  /// The pairing code and this screen's address, so the manager can be pointed
  /// at the screen by hand when automatic discovery finds nothing.
  final String pin;
  final String address;

  /// One line per storage volume the screen can see, with its path.
  final List<String> diagnostics;

  /// Frames a second and dropped frames, measured on this device.
  final String frameLine;

  /// The network lines: where the discovery signal goes and what arrived.
  final List<String> beaconLog;
  final VoidCallback? onEnter;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) => Container(
        color: const Color(0x99000000),
        alignment: Alignment.center,
        child: Container(
          width: 760,
          decoration: KayanDesign.card,
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(ScreenView.kioskTitle,
                  style: KayanDesign.style(36, weight: 700)),
              const SizedBox(height: 24),
              Text(ScreenView.kioskPasswordLabel, style: KayanDesign.small),
              const SizedBox(height: 10),
              kioskKeypad ??
                  passwordField ??
                  Container(
                    height: 64,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFFFF),
                      border: Border.all(color: KayanDesign.edgeDark),
                      borderRadius: const BorderRadius.all(Radius.circular(10)),
                    ),
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text('••••••', style: KayanDesign.body),
                  ),
              if (error) ...[
                const SizedBox(height: 18),
                Text(ScreenView.kioskErrorTitle, style: KayanDesign.problem),
                const SizedBox(height: 8),
                Text(ScreenView.kioskErrorFix, style: KayanDesign.problem),
              ],
              const SizedBox(height: 22),
              Text(ScreenView.addressLabel, style: KayanDesign.small),
              const SizedBox(height: 4),
              Text(
                address.isEmpty ? '—' : address,
                style: KayanDesign.body,
                textDirection: TextDirection.ltr,
              ),
              const SizedBox(height: 10),
              Text(
                '${ScreenView.pairingTitle}: ${pin.isEmpty ? '—' : pin}',
                style: KayanDesign.body,
              ),
              const SizedBox(height: 18),
              Text(ScreenView.networkTitle, style: KayanDesign.small),
              const SizedBox(height: 6),
              for (final line in beaconLog)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    line,
                    style: KayanDesign.style(21, color: KayanDesign.secondary),
                  ),
                ),
              const SizedBox(height: 14),
              if (frameLine.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(ScreenView.frameTitle, style: KayanDesign.small),
                const SizedBox(height: 6),
                Text(
                  frameLine,
                  style: KayanDesign.style(21, color: KayanDesign.secondary),
                ),
              ],
              Text(ScreenView.diagnosticsTitle, style: KayanDesign.small),
              const SizedBox(height: 6),
              for (final line in diagnostics)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    line,
                    style: KayanDesign.style(21, color: KayanDesign.secondary),
                  ),
                ),
              const SizedBox(height: 26),
              Row(
                children: [
                  _DialogButton(
                    label: ScreenView.kioskEnter,
                    filled: true,
                    onTap: onEnter,
                  ),
                  const SizedBox(width: 16),
                  _DialogButton(
                    label: ScreenView.kioskCancel,
                    filled: false,
                    onTap: onCancel,
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}

/// The strip that names the files this screen could not play, so a broken
/// video is visible instead of leaving its part black with no explanation.
class _BrokenStrip extends StatelessWidget {
  const _BrokenStrip({required this.files, this.reasons = const {}});

  final List<String> files;
  final Map<String, String> reasons;

  /// `name — reason` for a file with a known reason, the bare name otherwise.
  String _line(String file) {
    final reason = shortPlayerError(reasons[file] ?? '');
    return reason.isEmpty ? file : '$file — $reason';
  }

  @override
  Widget build(BuildContext context) => Container(
        color: const Color(0xFF7A1F1F),
        padding: const EdgeInsets.symmetric(
          horizontal: KayanDesign.sideMargin,
          vertical: 10,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ScreenView.brokenTitle,
              style: KayanDesign.small.copyWith(color: const Color(0xFFFFFFFF)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                files.map(_line).join('\n'),
                style: KayanDesign.style(22, color: const Color(0xFFFFFFFF)),
              ),
            ),
          ],
        ),
      );
}

/// The always-on line under the picture: the build on this screen, whether
/// the manager is linked to it, and the last command with its time and answer.
/// A failure gets its own red text beside it. It is drawn whatever the show
/// says, so the screen can never fail without a word on its own face.
class _HealthStrip extends StatelessWidget {
  const _HealthStrip({required this.line, required this.alarm});

  final String line;
  final String alarm;

  @override
  Widget build(BuildContext context) {
    final base = KayanDesign.style(20, color: const Color(0xFFE8E8E8));
    return Container(
      height: 30,
      color: const Color(0xFF1C1C1C),
      padding: const EdgeInsets.symmetric(horizontal: KayanDesign.sideMargin),
      child: Row(
        children: [
          Flexible(
            flex: 5,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(line, style: base, maxLines: 1, softWrap: false),
            ),
          ),
          if (alarm.isNotEmpty) ...[
            const SizedBox(width: 20),
            Flexible(
              flex: 3,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  alarm,
                  style: base.copyWith(color: const Color(0xFFFF8A80)),
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The bottom strip shown while no office program has paired yet: the six
/// digits to type in the manager, and the address of this screen on the
/// network, so pairing still works when automatic discovery finds nothing.
class _PairingStrip extends StatelessWidget {
  const _PairingStrip({required this.pin, required this.address});

  final String pin;
  final String address;

  @override
  Widget build(BuildContext context) => Container(
        color: KayanDesign.panel,
        padding: const EdgeInsets.symmetric(
          horizontal: KayanDesign.sideMargin,
          vertical: 12,
        ),
        child: Row(
          children: [
            Text(ScreenView.pairingTitle, style: KayanDesign.small),
            const SizedBox(width: 12),
            Text(
              pin.isEmpty ? '—' : pin,
              style: KayanDesign.style(34, weight: 700),
            ),
            const SizedBox(width: 26),
            Text(
              '${ScreenView.addressLabel}: ${address.isEmpty ? '—' : address}',
              style: KayanDesign.style(24, color: KayanDesign.secondary),
            ),
            const SizedBox(width: 26),
            Expanded(
              child: Text(
                ScreenView.pairingHint,
                style: KayanDesign.style(22, color: KayanDesign.tertiary),
              ),
            ),
          ],
        ),
      );
}

/// A strip that drops over the content for a few seconds when the header is
/// hidden, so the discovery line, the storage count, the address and the
/// pairing code stay reachable on a full-screen display.
class _DiagnosticsPeek extends StatelessWidget {
  const _DiagnosticsPeek({
    required this.beacon,
    required this.volumes,
    required this.address,
    required this.pin,
  });

  final String beacon;
  final String volumes;
  final String address;
  final String pin;

  @override
  Widget build(BuildContext context) => Container(
        color: KayanDesign.bar.withValues(alpha: 0.92),
        padding: const EdgeInsets.symmetric(
          horizontal: KayanDesign.sideMargin,
          vertical: 10,
        ),
        child: Row(
          children: [
            Text(
              beacon,
              style: KayanDesign.style(22, color: KayanDesign.panel),
            ),
            const SizedBox(width: 20),
            Text(
              volumes,
              style: KayanDesign.style(22, color: KayanDesign.panel),
            ),
            const Spacer(),
            Text(
              '${ScreenView.addressLabel}: ${address.isEmpty ? '—' : address}',
              style: KayanDesign.style(22, color: KayanDesign.panel),
              textDirection: TextDirection.ltr,
            ),
            const SizedBox(width: 20),
            Text(
              '${ScreenView.pairingTitle}: ${pin.isEmpty ? '—' : pin}',
              style: KayanDesign.style(22, color: KayanDesign.panel),
            ),
          ],
        ),
      );
}

class _DialogButton extends StatefulWidget {
  const _DialogButton({
    required this.label,
    required this.filled,
    this.onTap,
  });

  final String label;
  final bool filled;
  final VoidCallback? onTap;

  @override
  State<_DialogButton> createState() => _DialogButtonState();
}

class _DialogButtonState extends State<_DialogButton> {
  bool _focused = false;

  static final _ok = {
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.gameButtonA,
    LogicalKeyboardKey.space,
  };

  @override
  Widget build(BuildContext context) => Focus(
        // The remote reaches this button after the pad above it.
        onFocusChange: (value) => setState(() => _focused = value),
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent && _ok.contains(event.logicalKey)) {
            widget.onTap?.call();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            height: 64,
            padding: const EdgeInsets.symmetric(horizontal: 40),
            decoration: BoxDecoration(
              color: widget.filled ? KayanDesign.bar : const Color(0xFFFFFFFF),
              border: Border.all(
                color: _focused ? const Color(0xFF2755F3) : KayanDesign.bar,
                width: _focused ? 4 : 1,
              ),
              borderRadius: const BorderRadius.all(Radius.circular(10)),
            ),
            alignment: Alignment.center,
            child: Text(
              widget.label,
              style: KayanDesign.style(
                30,
                weight: 700,
                color: widget.filled ? KayanDesign.panel : KayanDesign.ink,
              ),
            ),
          ),
        ),
      );
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({this.value, this.width});

  final double? value;
  final double? width;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        child: ClipRRect(
          borderRadius: const BorderRadius.all(Radius.circular(8)),
          child: Container(
            height: 14,
            color: KayanDesign.edge,
            child: FractionallySizedBox(
              alignment: Alignment.centerRight,
              widthFactor: (value ?? 0.35).clamp(0.0, 1.0),
              child: ColoredBox(color: KayanDesign.bar),
            ),
          ),
        ),
      );
}
