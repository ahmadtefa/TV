import 'dart:async';
import 'dart:io';

import 'package:args/args.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

/// A small command line client that speaks the screen protocol. It exists so
/// the screen can be tested without the office programs: discover, pair, push
/// a folder, ring the bell and watch the events.
Future<void> main(List<String> arguments) async {
  final parser = ArgParser()
    ..addCommand('discover')
    ..addCommand('status')
    ..addCommand('pair')
    ..addCommand('push')
    ..addCommand('call')
    ..addCommand('watch');

  final pair = parser.commands['pair']!
    ..addOption('pin', mandatory: true)
    ..addOption('ip', mandatory: true)
    ..addOption('client', defaultsTo: 'display');
  final push = parser.commands['push']!
    ..addOption('ip', mandatory: true)
    ..addOption('token', mandatory: true)
    ..addOption('folder', mandatory: true)
    ..addOption('mode', defaultsTo: 'both')
    ..addOption('duration', defaultsTo: '5');
  final call = parser.commands['call']!
    ..addOption('ip', mandatory: true)
    ..addOption('token', mandatory: true)
    ..addOption('from', defaultsTo: 'أ. أحمد القليتى');
  final watch = parser.commands['watch']!
    ..addOption('ip', mandatory: true)
    ..addOption('token', mandatory: true);

  final args = parser.parse(arguments);
  if (args.command == null) {
    stdout.writeln(parser.usage);
    return;
  }
  switch (args.command!.name) {
    case 'discover':
      final device = await KayanDiscovery.findScreen();
      if (device == null) {
        stdout.writeln('مفيش شاشة ردت على الشبكة');
        return;
      }
      stdout.writeln('${device.name} — ${device.ip}:${device.port} (v${device.version})');
    case 'status':
      final device = await _screen();
      final api = ScreenApi(baseUri: device.baseUri);
      final status = await api.status();
      stdout.writeln('الوضع: ${status.mode.wire} — التخزين: '
          '${status.storageMode.wire} — '
          'فاضي: ${formatBytes(status.usbFreeBytes)} — '
          'شغال: ${status.playing} — اللي بيتعرض: ${status.nowTitle}'
          '${status.storageReason.isEmpty ? '' : ' — ${status.storageReason}'}');
      api.close();
    case 'pair':
      final options = pair.parse(args.rest.isEmpty ? const [] : args.rest);
      final api = ScreenApi(baseUri: Uri.parse('http://${options['ip']}:$kDefaultHttpPort'));
      final token = await api.pair(
        pin: options['pin'] as String,
        client: options['client'] as String,
        name: 'عميل مرجعي',
      );
      stdout.writeln('التوكن: $token');
      api.close();
    case 'push':
      await _push(push, args);
    case 'call':
      final options = call.parse(args.rest);
      final api = ScreenApi(baseUri: Uri.parse('http://${options['ip']}:$kDefaultHttpPort'));
      api.token = options['token'] as String;
      final accepted = await api.ring(CallRequest(
        callId: '',
        from: options['from'] as String,
      ));
      stdout.writeln('الاستدعاء رن: ${accepted.callId}');
      api.close();
    case 'watch':
      final options = watch.parse(args.rest);
      final api = ScreenApi(baseUri: Uri.parse('http://${options['ip']}:$kDefaultHttpPort'));
      api.token = options['token'] as String;
      await for (final event in api.events()) {
        stdout.writeln('${DateTime.now().toIso8601String()}  ${event.type}  ${event.data}');
      }
  }
  exit(0);
}

Future<KayanDevice> _screen() async {
  final device = await KayanDiscovery.findScreen();
  if (device == null) {
    stderr.writeln('مفيش شاشة ردت على الشبكة');
    exit(1);
  }
  return device;
}

Future<void> _push(ArgParser parser, ArgResults args) async {
  final options = parser.parse(args.rest);
  final folder = Directory(options['folder'] as String);
  if (!folder.existsSync()) {
    stderr.writeln('المجلد مش موجود');
    exit(1);
  }
  final api = ScreenApi(
    baseUri: Uri.parse('http://${options['ip']}:$kDefaultHttpPort'),
    token: options['token'] as String,
  );
  final duration = int.tryParse(options['duration'] as String) ?? 5;
  final images = <MediaItem>[];
  final videos = <MediaItem>[];
  await for (final entity in folder.list()) {
    if (entity is! File) continue;
    final name = entity.uri.pathSegments.last;
    final lower = name.toLowerCase();
    final isImage = ['.jpg', '.jpeg', '.png', '.webp', '.bmp']
        .any((extension) => lower.endsWith(extension));
    final isVideo = ['.mp4', '.webm', '.mkv', '.mov']
        .any((extension) => lower.endsWith(extension));
    if (!isImage && !isVideo) continue;
    stdout.writeln('ببعت $name …');
    await api.uploadFile(name, entity);
    final size = await entity.length();
    if (isImage) {
      images.add(MediaItem(
        file: name,
        kind: MediaKind.image,
        title: name,
        durationMs: duration * 1000,
        bytes: size,
      ));
    } else {
      videos.add(MediaItem(
        file: name,
        kind: MediaKind.video,
        title: name,
        bytes: size,
      ));
    }
  }
  final result = await api.apply(PlaylistManifest(
    playlistId: 'ref-${DateTime.now().millisecondsSinceEpoch}',
    mode: PlayMode.fromWire(options['mode'] as String),
    images: images,
    videos: videos,
    ticker: const TickerConfig(enabled: true, text: 'عميل مرجعي — كيان'),
    sentBy: 'ref-client',
    sentAt: DateTime.now(),
  ));
  stdout.writeln('تم — مراجعة ${result.revision}، فاضي ${formatBytes(result.freeBytes)}');
  api.close();
}
