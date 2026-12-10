import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

import 'design.dart';
import 'media_image.dart';
import 'screen_state.dart';

/// The parts of the screen, placed the way the manager asked for.
///
/// Every part is drawn on black and fitted by its own setting: `cover` fills
/// the part and crops what does not fit, `contain` keeps the whole picture
/// with black around it. A part with nothing in it stays black; the layout
/// never leaves a hole where a part should be.
class SlotsPanel extends StatelessWidget {
  const SlotsPanel({
    super.key,
    required this.view,
    this.surfaces = const {},
  });

  final ScreenView view;

  /// A video surface per slot id, owned by the player.
  final Map<String, Widget> surfaces;

  @override
  Widget build(BuildContext context) {
    final slots = view.slots;
    if (slots.isEmpty) return const SizedBox.shrink();
    final gap = view.gap.clamp(0, maxGap).toDouble();
    switch (view.arrangement) {
      case Arrangement.single:
        return _pane(slots.first);
      case Arrangement.columns:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _withGaps(
            [for (final slot in slots) Expanded(child: _pane(slot))],
            gap,
            horizontal: true,
          ),
        );
      case Arrangement.rows:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _withGaps(
            [for (final slot in slots) Expanded(child: _pane(slot))],
            gap,
            horizontal: false,
          ),
        );
      case Arrangement.grid:
        return _grid(slots, gap);
      case Arrangement.mainSide:
        return _mainSide(slots, gap);
    }
  }

  /// Two to a row, equal height. A last row with a single part keeps it at
  /// half the width and leaves the other half as background.
  Widget _grid(List<SlotView> slots, double gap) {
    final rows = <Widget>[];
    for (var index = 0; index < slots.length; index += 2) {
      final pair = slots.skip(index).take(2).toList();
      rows.add(Expanded(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _pane(pair.first)),
            if (pair.length == 2) ...[
              SizedBox(width: gap),
              Expanded(child: _pane(pair[1])),
            ] else
              Expanded(child: const SizedBox.shrink()),
          ],
        ),
      ));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _withGaps(rows, gap, horizontal: false),
    );
  }

  /// The first part takes a third of the width; the rest share the other two
  /// thirds, stacked.
  Widget _mainSide(List<SlotView> slots, double gap) {
    final main = slots.first;
    final side = slots.skip(1).toList();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(flex: 3333, child: _pane(main)),
        if (side.isNotEmpty) ...[
          SizedBox(width: gap),
          Expanded(
            flex: 6667,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _withGaps(
                [for (final slot in side) Expanded(child: _pane(slot))],
                gap,
                horizontal: false,
              ),
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _withGaps(List<Widget> children, double gap, {required bool horizontal}) {
    final out = <Widget>[];
    for (var index = 0; index < children.length; index++) {
      if (index > 0) {
        out.add(horizontal ? SizedBox(width: gap) : SizedBox(height: gap));
      }
      out.add(children[index]);
    }
    return out;
  }

  /// Corner radius of a part, so a wall of pictures reads as parts rather
  /// than one slab.
  static const double radius = 6;

  /// The widest gap between parts. The manager's number is kept when it is
  /// smaller; a larger one is cut to this so the white stays thin.
  static const int maxGap = 4;

  /// One part: its picture, its video, or black.
  Widget _pane(SlotView slot) {
    final surface = surfaces[slot.id];
    Widget content;
    if (surface != null) {
      // The engine's own viewport: it fills the part and does its own cover
      // or contain, so a picture that is not 16:9 is not boxed inside a strip.
      content = SizedBox.expand(child: surface);
    } else if (slot.imagePath != null && slot.imagePath!.isNotEmpty) {
      content = LayoutBuilder(
        builder: (context, constraints) {
          // Decode to the size of the part on this screen, not the size of the
          // camera file: a 4000 px photo is 48 MB decoded and a second of
          // decoding on a weak box, while the part itself is under 1000 px.
          final dpr = MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1.0;
          final longest = math.max(constraints.maxWidth, constraints.maxHeight);
          final target = (longest * dpr).ceil();
          return MediaImage(
            path: slot.imagePath!,
            nextPath: slot.nextImagePath,
            fit: slot.fit == SlotFit.cover ? BoxFit.cover : BoxFit.contain,
            cacheWidth: target > 0 ? target : null,
          );
        },
      );
    } else {
      content = const SizedBox.shrink();
    }
    if (slot.videoProblem.isNotEmpty) {
      content = Stack(
        fit: StackFit.expand,
        children: [
          content,
          ColoredBox(
            color: const Color(0x55000000),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      slot.videoProblem,
                      textAlign: TextAlign.center,
                      style: KayanDesign.style(20,
                          weight: 700, color: const Color(0xFFFFFFFF)),
                    ),
                    if (slot.title.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          slot.title,
                          textAlign: TextAlign.center,
                          style: KayanDesign.style(15,
                              color: const Color(0xFFE0E0E0)),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }
    final turns = (slot.rotation ~/ 90) % 4;
    final frame = ColoredBox(color: const Color(0xFF000000), child: content);
    if (turns == 0) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox.expand(child: frame),
      );
    }
    // The picture is fitted into a box the size of the part turned on its side,
    // then painted turned. The clip stays on the part, so a turned picture
    // still fills it instead of leaving two black bands.
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final swapped = turns.isOdd;
          final inner = swapped
              ? Size(constraints.maxHeight, constraints.maxWidth)
              : Size(constraints.maxWidth, constraints.maxHeight);
          return OverflowBox(
            minWidth: inner.width,
            maxWidth: inner.width,
            minHeight: inner.height,
            maxHeight: inner.height,
            child: Transform.rotate(
              angle: turns * math.pi / 2,
              child: SizedBox(
                width: inner.width,
                height: inner.height,
                child: frame,
              ),
            ),
          );
        },
      ),
    );
  }
}
