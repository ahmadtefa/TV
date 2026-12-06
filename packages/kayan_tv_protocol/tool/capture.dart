// Live capture of the screen's discovery traffic, for proving on a real
// machine that the announce really leaves the app and that a search request
// gets an answer. Run it on the laptop with:
//   dart run tool/capture.dart [subnetBroadcast ...]
// Every packet that arrives on 47801 is printed with its time and payload.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

String stamp() {
  final now = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(now.hour)}:${two(now.minute)}:${two(now.second)}.${now.millisecond.toString().padLeft(3, '0')}';
}

Future<void> main(List<String> args) async {
  final port = kDefaultDiscoveryPort;
  final announces = <String>[];
  final probes = <String>[];

  final listener = await RawDatagramSocket.bind(
    InternetAddress.anyIPv4,
    port,
    reuseAddress: true,
  );
  listener.broadcastEnabled = true;
  listener.listen((event) {
    if (event != RawSocketEvent.read) return;
    final datagram = listener.receive();
    if (datagram == null) return;
    final text = utf8.decode(datagram.data, allowMalformed: true);
    final line = '${stamp()}  ${datagram.address.address}:${datagram.port}  '
        '${datagram.data.length}B  $text';
    print(line);
    if (text.contains('"type":"announce"')) announces.add(line);
    if (text.contains('"type":"discover"')) probes.add(line);
  });

  print('${stamp()}  listening on udp/$port');
  print('${stamp()}  guessed subnet broadcasts: '
      '${(await KayanDiscovery.guessBroadcasts()).join(', ')}');
  print('${stamp()}  using: ${args.isEmpty ? 'guess' : args.join(', ')}');

  final beacon = await KayanDiscovery.startBeacon(
    device: () => const KayanDevice(
      id: 'capture-screen',
      name: 'شاشة الريسبشن',
      role: 'screen',
      protocol: kProtocolVersion,
      version: '0.1.0',
      ip: '192.168.1.24',
      port: kDefaultHttpPort,
      model: 'android',
    ),
    interval: const Duration(milliseconds: 500),
    broadcastAddresses: () async =>
        args.isEmpty ? KayanDiscovery.guessBroadcasts() : args,
  );
  print('${stamp()}  beacon targets: ${beacon.targets.join(', ')}');

  await Future<void>.delayed(const Duration(seconds: 3));

  final client = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0,
      reuseAddress: true);
  client.broadcastEnabled = true;
  String? answered;
  client.listen((event) {
    if (event != RawSocketEvent.read) return;
    final datagram = client.receive();
    if (datagram == null) return;
    final text = utf8.decode(datagram.data, allowMalformed: true);
    if (text.contains('"type":"announce"')) {
      answered ??= '${datagram.address.address} :: $text';
      print('${stamp()}  probe answered by ${datagram.address.address}');
    }
  });
  final probe = utf8.encode(
      jsonEncode({'kayan': kDiscoveryMagic, 'v': kProtocolVersion, 'type': 'discover'}));
  for (final target in beacon.targets) {
    try {
      client.send(probe, InternetAddress(target), port);
      print('${stamp()}  sent discover to $target:$port');
    } on SocketException catch (error) {
      print('${stamp()}  cannot send to $target: ${error.message}');
    }
  }
  await Future<void>.delayed(const Duration(seconds: 2));

  print('');
  print('=== summary ===');
  print('announce packets seen by a listening client: ${announces.length}');
  print('beacon announceCount=${beacon.announceCount} '
      'probeCount=${beacon.probeCount} lastError="${beacon.lastError}"');
  print('discover probes seen: ${probes.length}');
  print('probe round trip: ${answered == null ? 'NO ANSWER' : 'answered'}');
  if (answered != null) print('  $answered');

  beacon.stop();
  client.close();
  listener.close();
  exit(answered == null ? 1 : 0);
}
