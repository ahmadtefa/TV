import 'package:material_ui/material_ui.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

import '../theme.dart';

/// The scrolling announcements bar at the bottom.
class TickerBar extends StatefulWidget {
  const TickerBar({super.key, required this.ticker});

  final TickerConfig ticker;

  @override
  State<TickerBar> createState() => _TickerBarState();
}

class _TickerBarState extends State<TickerBar> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 30),
  );

  @override
  void initState() {
    super.initState();
    if (widget.ticker.enabled && widget.ticker.text.trim().isNotEmpty) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant TickerBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final active = widget.ticker.enabled && widget.ticker.text.trim().isNotEmpty;
    if (active && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!active && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.ticker.lines;
    if (!widget.ticker.enabled || lines.isEmpty) {
      return const SizedBox.shrink();
    }
    final text = lines.join('   •   ');
    return Container(
      height: 54,
      decoration: const BoxDecoration(
        color: KayanColors.surface,
        border: Border(top: BorderSide(color: KayanColors.border)),
      ),
      child: Row(
        children: [
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: KayanColors.gold,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              'تعميمات',
              style: TextStyle(
                color: Color(0xFF1A1206),
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
          Expanded(
            child: ClipRect(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, child) => FractionalTranslation(
                  translation: Offset(_controller.value * -1, 0),
                  child: child,
                ),
                child: UnconstrainedBox(
                  constrainedAxis: Axis.vertical,
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      '$text   •   ',
                      maxLines: 1,
                      softWrap: false,
                      style: const TextStyle(
                        fontSize: 18,
                        color: KayanColors.text,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
