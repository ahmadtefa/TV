import 'package:material_ui/material_ui.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

import '../services/screen_service.dart';
import '../theme.dart';
import 'call_overlay.dart';
import 'media_panes.dart';
import 'settings_sheet.dart';
import 'status_bar.dart';
import 'ticker_bar.dart';

/// The one screen the reception sees.
class ScreenPage extends StatefulWidget {
  const ScreenPage({super.key, required this.service});

  final ScreenService service;

  @override
  State<ScreenPage> createState() => _ScreenPageState();
}

class _ScreenPageState extends State<ScreenPage> {
  @override
  void initState() {
    super.initState();
    widget.service.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.service.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _openSettings() async {
    final allowed = await showPasswordDialog(
      context,
      widget.service.exitPassword,
    );
    if (!allowed || !mounted) return;
    await showSettingsSheet(context, widget.service);
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.service;
    final playback = service.playback;
    final layout = playback.manifest.effectiveLayout;
    final showImages = layout.imageSlots > 0;
    final showVideo = layout.videoSlots > 0;
    final call = service.call;

    return Scaffold(
      backgroundColor: KayanColors.background,
      body: Stack(
        children: [
          Column(
            children: [
              StatusBar(service: service),
              Expanded(
                child: Row(
                  children: [
                    if (showVideo)
                      Expanded(
                        flex: showImages ? 3 : 1,
                        child: VideoPane(playback: playback),
                      ),
                    if (showImages)
                      Expanded(
                        flex: showVideo ? 4 : 1,
                        child: ImagesPane(
                          playback: playback,
                          media: service.media,
                          slots: layout.imageSlots,
                        ),
                      ),
                    if (!showImages && !showVideo)
                      const Expanded(
                        child: Center(
                          child: Text(
                            'اختار وضع العرض من برنامج العرض',
                            style: TextStyle(color: KayanColors.textDim, fontSize: 18),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              TickerBar(ticker: playback.manifest.ticker),
            ],
          ),
          // Long press on the corner opens the hidden settings.
          Positioned(
            top: 0,
            left: 0,
            child: GestureDetector(
              onLongPress: _openSettings,
              behavior: HitTestBehavior.opaque,
              child: const SizedBox(width: 70, height: 56),
            ),
          ),
          if (service.bootError.isNotEmpty)
            Positioned(
              bottom: 70,
              left: 20,
              child: _Banner(text: service.bootError),
            ),
          if (!service.media.usbPresent)
            Positioned(
              bottom: 70,
              right: 20,
              child: _Banner(
                text: 'الفلاشة مش راكبة — الشاشة شغالة على الذاكرة الداخلية',
                warning: true,
              ),
            ),
          if (call != null)
            Positioned.fill(
              child: CallOverlay(
                call: call,
                onAnswered: service.answerHere,
              ),
            ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, this.warning = false});

  final String text;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: warning
            ? KayanColors.gold.withValues(alpha: 0.12)
            : KayanColors.danger.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: warning ? KayanColors.gold.withValues(alpha: 0.5) : KayanColors.danger,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            warning ? Icons.usb_off : Icons.error_outline,
            size: 18,
            color: warning ? KayanColors.gold : KayanColors.danger,
          ),
          const SizedBox(width: 8),
          Text(
            text,
            style: TextStyle(
              fontSize: 13,
              color: warning ? KayanColors.gold : KayanColors.danger,
            ),
          ),
        ],
      ),
    );
  }
}

/// Small helper kept here so the page does not need a second file for it.
String describeMode(PlayMode mode) => mode.labelAr;
