import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:video_player/video_player.dart';

import '../services/live_service.dart';
import '../services/media_store.dart';
import '../services/playback.dart';
import '../theme.dart';

/// The product images pane: a window of the playlist that slides one image at
/// a time, so the wall never stands still.
class ImagesPane extends StatelessWidget {
  const ImagesPane({
    super.key,
    required this.playback,
    required this.media,
    required this.slots,
  });

  final PlaybackController playback;
  final MediaStore media;
  final int slots;

  @override
  Widget build(BuildContext context) {
    final items = playback.images;
    final columns = slots <= 2 ? slots : (slots == 6 ? 3 : 2);
    final visible = <MediaItem>[];
    if (items.isNotEmpty) {
      for (var index = 0; index < slots; index++) {
        visible.add(items[(playback.imageWindowStart + index) % items.length]);
      }
    }
    return _Pane(
      title: 'صور المنتجات',
      accent: KayanColors.accent,
      trailing: _Badge(text: 'الوضع: ${playback.manifest.mode.labelAr}'),
      child: items.isEmpty
          ? const _Empty(text: 'مفيش صور على الشاشة — ابعت صور من برنامج العرض')
          : GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.all(12),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.35,
              ),
              itemCount: visible.length,
              itemBuilder: (context, index) => _ImageTile(
                item: visible[index],
                file: media.fileFor(visible[index].file),
              ),
            ),
    );
  }
}

class _ImageTile extends StatelessWidget {
  const _ImageTile({required this.item, required this.file});

  final MediaItem item;
  final File file;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        color: KayanColors.surfaceHigh,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (file.existsSync())
              Image.file(
                file,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => const _Empty(text: 'صورة مش مقروءة'),
              )
            else
              const _Empty(text: 'الملف مش موجود'),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xCC05090F)],
                  ),
                ),
                child: Text(
                  item.title.isNotEmpty ? item.title : item.file,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, color: KayanColors.text),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The video pane: keeps playing the next video by itself.
class VideoPane extends StatelessWidget {
  const VideoPane({super.key, required this.playback, this.live});

  final PlaybackController playback;
  final LiveService? live;

  @override
  Widget build(BuildContext context) {
    final controller = playback.videoController;
    final item = playback.currentVideo;
    final liveService = live;
    if (liveService != null && liveService.active) {
      return _Pane(
        title: 'بث حي',
        accent: KayanColors.danger,
        trailing: _Badge(
          text: liveService.from.isEmpty ? 'من جهاز المدير' : liveService.from,
        ),
        child: Container(
          margin: const EdgeInsets.all(12),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: const Color(0xFF060B14),
            borderRadius: BorderRadius.circular(12),
          ),
          child: liveService.renderer == null
              ? const _Empty(text: 'بجهّز البث…')
              : RTCVideoView(
                  liveService.renderer!,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
                ),
        ),
      );
    }
    return _Pane(
      title: 'الفيديو',
      accent: KayanColors.gold,
      trailing: const _Badge(text: 'تشغيل تلقائي'),
      child: Column(
        children: [
          Expanded(
            child: Container(
              margin: const EdgeInsets.all(12),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: const Color(0xFF060B14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: controller != null && controller.value.isInitialized
                  ? Center(
                      child: AspectRatio(
                        aspectRatio: controller.value.aspectRatio,
                        child: VideoPlayer(controller),
                      ),
                    )
                  : _Empty(
                      text: item == null
                          ? 'مفيش فيديو على الشاشة'
                          : 'بجهّز الفيديو…',
                    ),
            ),
          ),
          if (item != null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  item.title.isNotEmpty ? item.title : item.file,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: playback.progress,
                  minHeight: 6,
                  backgroundColor: KayanColors.border,
                  valueColor: const AlwaysStoppedAnimation<Color>(KayanColors.gold),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  const Text('التالي:', style: TextStyle(fontSize: 12, color: KayanColors.textDim)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      playback.nextTitle.isEmpty ? '—' : playback.nextTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: KayanColors.textDim),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}

class _Pane extends StatelessWidget {
  const _Pane({
    required this.title,
    required this.accent,
    required this.child,
    this.trailing,
  });

  final String title;
  final Color accent;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: KayanColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: KayanColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Row(
              children: [
                Container(width: 4, height: 18, color: accent),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                if (trailing != null) trailing!,
              ],
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: KayanColors.surfaceHigh,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: KayanColors.border),
      ),
      child: Text(text, style: const TextStyle(fontSize: 11, color: KayanColors.textDim)),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14, color: KayanColors.textDim),
        ),
      ),
    );
  }
}
