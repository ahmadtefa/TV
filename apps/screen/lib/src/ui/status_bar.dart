import 'package:material_ui/material_ui.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

import '../services/screen_service.dart';
import '../theme.dart';

/// The thin status strip along the top of the screen.
class StatusBar extends StatelessWidget {
  const StatusBar({super.key, required this.service});

  final ScreenService service;

  @override
  Widget build(BuildContext context) {
    final media = service.media;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: const BoxDecoration(
        color: KayanColors.surface,
        border: Border(bottom: BorderSide(color: KayanColors.border)),
      ),
      child: Row(
        children: [
          _Chip(
            label: 'متصل ببرنامج المدير',
            ok: service.managerConnected,
          ),
          const SizedBox(width: 10),
          _Chip(
            label: 'متصل ببرنامج العرض',
            ok: service.displayConnected,
          ),
          const SizedBox(width: 10),
          _Chip(
            label: media.usbPresent ? 'الفلاشة راكبة' : 'الفلاشة مش راكبة',
            ok: media.usbPresent,
            warning: media.usbPresent && media.spaceLow,
          ),
          if (media.usbPresent) ...[
            const SizedBox(width: 10),
            _SpaceChip(service: service),
          ],
          const Spacer(),
          const Text(
            'شاشة عرض المنتجات — الريسبشن',
            style: TextStyle(fontSize: 12, color: KayanColors.textDim),
          ),
          const SizedBox(width: 12),
          const Text(
            kAppName,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: KayanColors.text,
            ),
          ),
          const SizedBox(width: 10),
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: KayanColors.accent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: KayanColors.accent.withValues(alpha: 0.5)),
            ),
            alignment: Alignment.center,
            child: const Text(
              'ك',
              style: TextStyle(
                color: KayanColors.accent,
                fontWeight: FontWeight.w700,
                fontSize: 18,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.ok, this.warning = false});

  final String label;
  final bool ok;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final color = ok ? KayanColors.accent : KayanColors.danger;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: KayanColors.surfaceHigh,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: KayanColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: warning ? KayanColors.gold : color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: KayanColors.textDim),
          ),
        ],
      ),
    );
  }
}

class _SpaceChip extends StatelessWidget {
  const _SpaceChip({required this.service});

  final ScreenService service;

  @override
  Widget build(BuildContext context) {
    final media = service.media;
    final ratio = media.totalBytes <= 0
        ? 0.0
        : (media.freeBytes / media.totalBytes).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: KayanColors.surfaceHigh,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: KayanColors.border),
      ),
      child: Row(
        children: [
          const Text(
            'المساحة',
            style: TextStyle(fontSize: 12, color: KayanColors.textDim),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 70,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 5,
                backgroundColor: KayanColors.border,
                valueColor: AlwaysStoppedAnimation<Color>(
                  media.spaceLow ? KayanColors.danger : KayanColors.gold,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            media.spaceLow ? 'قربت تخلص' : formatBytes(media.freeBytes),
            style: TextStyle(
              fontSize: 11,
              color: media.spaceLow ? KayanColors.danger : KayanColors.textDim,
            ),
          ),
        ],
      ),
    );
  }
}
