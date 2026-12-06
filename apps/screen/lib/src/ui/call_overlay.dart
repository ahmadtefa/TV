import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

import '../theme.dart';

/// The big red circle that takes over the screen when a manager calls.
class CallOverlay extends StatefulWidget {
  const CallOverlay({super.key, required this.call, required this.onAnswered});

  final CallRequest call;
  final VoidCallback onAnswered;

  @override
  State<CallOverlay> createState() => _CallOverlayState();
}

class _CallOverlayState extends State<CallOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
      child: Container(
        color: Colors.black.withValues(alpha: 0.55),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedBuilder(
              animation: _pulse,
              builder: (context, child) {
                final scale = 1 + _pulse.value * 0.12;
                final opacity = (1 - _pulse.value).clamp(0.0, 1.0);
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    Transform.scale(
                      scale: scale,
                      child: Container(
                        width: 300,
                        height: 300,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: KayanColors.danger.withValues(alpha: opacity * 0.6),
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                    child!,
                  ],
                );
              },
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      KayanColors.danger,
                      KayanColors.danger.withValues(alpha: 0.75),
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: KayanColors.danger.withValues(alpha: 0.45),
                      blurRadius: 40,
                      spreadRadius: 6,
                    ),
                  ],
                ),
                child: const Icon(Icons.notifications_active, size: 110, color: Colors.white),
              ),
            ),
            const SizedBox(height: 40),
            Text(
              'المدير بيسأل على السكرتيرة',
              style: const TextStyle(
                fontSize: 46,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            if (widget.call.from.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                widget.call.from,
                style: const TextStyle(fontSize: 20, color: KayanColors.textDim),
              ),
            ],
            const SizedBox(height: 26),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: Colors.white24),
              ),
              child: const Text(
                'العرض متوقف مؤقتاً — هيرجع لوحده بعد الرد',
                style: TextStyle(fontSize: 15, color: KayanColors.text),
              ),
            ),
            const SizedBox(height: 30),
            TextButton.icon(
              onPressed: widget.onAnswered,
              icon: const Icon(Icons.check_circle, color: KayanColors.accent),
              label: const Text(
                'تم الرد',
                style: TextStyle(color: KayanColors.accent, fontSize: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
