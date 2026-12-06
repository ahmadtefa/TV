import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'models.dart';

/// UDP discovery on the local network.
///
/// Every packet is a small JSON object with a [kDiscoveryMagic] marker:
/// `{"kayan":"tv","v":1,"type":"discover"}` from a client, and
/// `{"kayan":"tv","v":1,"type":"announce","device":{...}}` from the screen.
class KayanDiscovery {
  KayanDiscovery._();

  /// Sends one probe to the broadcast address and waits for a screen to
  /// answer. Returns null when nothing answers before [timeout].
  static Future<KayanDevice?> findScreen({
    int discoveryPort = kDefaultDiscoveryPort,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      0,
      reuseAddress: true,
    );
    socket.broadcastEnabled = true;
    final completer = Completer<KayanDevice?>();
    final sub = socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = socket.receive();
      if (datagram == null) return;
      final device = _parseAnnounce(datagram.data, datagram.address.address);
      if (device != null && device.isScreen && !completer.isCompleted) {
        completer.complete(device);
      }
    });
    _sendProbe(socket, discoveryPort);
    final timer = Timer.periodic(
      const Duration(milliseconds: 700),
      (_) => _sendProbe(socket, discoveryPort),
    );
    try {
      return await completer.future.timeout(timeout, onTimeout: () => null);
    } finally {
      timer.cancel();
      await sub.cancel();
      socket.close();
    }
  }

  /// Listens for screens announcing themselves. Useful for a device list that
  /// updates by itself.
  static Stream<KayanDevice> watchScreens({
    int discoveryPort = kDefaultDiscoveryPort,
  }) async* {
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      discoveryPort,
      reuseAddress: true,
    );
    try {
      await for (final event in socket) {
        if (event != RawSocketEvent.read) continue;
        final datagram = socket.receive();
        if (datagram == null) continue;
        final device = _parseAnnounce(datagram.data, datagram.address.address);
        if (device != null && device.isScreen) yield device;
      }
    } finally {
      socket.close();
    }
  }

  /// Runs the screen's side of discovery for its whole life: answers every
  /// probe with a unicast announce and also broadcasts one every [interval],
  /// so a client that only listens still finds the screen.
  ///
  /// Each announce goes to the limited broadcast address
  /// (`255.255.255.255`) *and* to every subnet broadcast address the device
  /// reports, because some Wi-Fi networks drop the first and pass the second.
  /// [broadcastAddresses] is the Android side's exact list; without it the
  /// addresses are guessed as `a.b.c.255` from the interface address.
  static Future<DiscoveryBeacon> startBeacon({
    required KayanDevice Function() device,
    int discoveryPort = kDefaultDiscoveryPort,
    Duration interval = const Duration(seconds: 2),
    Future<List<String>> Function()? broadcastAddresses,
  }) async {
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      discoveryPort,
      reuseAddress: true,
    );
    socket.broadcastEnabled = true;
    final beacon = DiscoveryBeacon._(socket, discoveryPort);
    void reply(Datagram datagram) {
      try {
        final decoded = jsonDecode(utf8.decode(datagram.data));
        if (decoded is! Map || decoded['kayan'] != kDiscoveryMagic) return;
        if (decoded['type'] != 'discover') return;
        final payload = jsonEncode({
          'kayan': kDiscoveryMagic,
          'v': kProtocolVersion,
          'type': 'announce',
          'device': device().toJson(),
        });
        socket.send(utf8.encode(payload), datagram.address, datagram.port);
        beacon.recordProbe(datagram.address.address);
      } on FormatException {
        // Not one of ours.
      }
    }

    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = socket.receive();
      if (datagram == null) return;
      reply(datagram);
    });

    await beacon.refreshTargets(broadcastAddresses);
    beacon.announce(device);
    final timer = Timer.periodic(interval, (_) => beacon.announce(device));
    final targetTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => beacon.refreshTargets(broadcastAddresses),
    );
    return beacon.._attachTimers(timer, targetTimer);
  }

  static void _sendProbe(
    RawDatagramSocket socket,
    int port, [
    List<String> extraTargets = const [],
  ]) {
    final payload = jsonEncode({
      'kayan': kDiscoveryMagic,
      'v': kProtocolVersion,
      'type': 'discover',
    });
    final bytes = utf8.encode(payload);
    for (final target in {'255.255.255.255', ...extraTargets}) {
      try {
        socket.send(bytes, InternetAddress(target), port);
      } on SocketException {
        // Interface without broadcast; nothing to do.
      }
    }
  }

  /// The subnet broadcast addresses to guess when the platform cannot report
  /// them: `a.b.c.d` on a /24 network answers on `a.b.c.255`.
  static Future<List<String>> guessBroadcasts() async {
    final out = <String>{};
    try {
      final interfaces = await NetworkInterface.list(
        includeLinkLocal: false,
        type: InternetAddressType.IPv4,
      );
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (address.isLoopback) continue;
          final parts = address.address.split('.');
          if (parts.length != 4) continue;
          out.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
        }
      }
    } on SocketException {
      // No network yet.
    }
    return out.toList();
  }

  static KayanDevice? _parseAnnounce(List<int> data, String fromIp) {
    try {
      final decoded = jsonDecode(utf8.decode(data));
      if (decoded is! Map) return null;
      final map = decoded.cast<String, Object?>();
      if (map['kayan'] != kDiscoveryMagic) return null;
      if (map['type'] != 'announce') return null;
      final device = map['device'];
      if (device is! Map) return null;
      final parsed = KayanDevice.fromJson(device.cast<String, Object?>());
      return parsed.ip.isEmpty ? parsed.copyWith(ip: fromIp) : parsed;
    } on FormatException {
      return null;
    }
  }
}

/// Handle for a running beacon, with the counters the screen prints so a
/// discovery problem can be seen on the panel instead of guessed at.
class DiscoveryBeacon {
  DiscoveryBeacon._(this._socket, this._port);

  final RawDatagramSocket _socket;
  final int _port;
  Timer? _timer;
  Timer? _targetTimer;

  /// Broadcast addresses used on the last announce, limited broadcast first.
  List<String> targets = const ['255.255.255.255'];

  int announceCount = 0;
  DateTime? lastAnnounceAt;
  int probeCount = 0;
  DateTime? lastProbeAt;
  String lastProbeFrom = '';
  String lastError = '';

  int get port => _port;

  void _attachTimers(Timer timer, Timer targetTimer) {
    _timer = timer;
    _targetTimer = targetTimer;
  }

  Future<void> refreshTargets(
    Future<List<String>> Function()? provider,
  ) async {
    final found = await (provider?.call() ?? KayanDiscovery.guessBroadcasts());
    targets = ['255.255.255.255', ...found.where((t) => t != '255.255.255.255')];
  }

  void recordProbe(String from) {
    probeCount++;
    lastProbeAt = DateTime.now();
    lastProbeFrom = from;
  }

  /// Sends one announce to every broadcast address. Counts the addresses it
  /// actually reached, so the screen can show that it is talking.
  void announce(KayanDevice Function() device) {
    final payload = jsonEncode({
      'kayan': kDiscoveryMagic,
      'v': kProtocolVersion,
      'type': 'announce',
      'device': device().toJson(),
    });
    final bytes = utf8.encode(payload);
    for (final target in targets) {
      try {
        _socket.send(bytes, InternetAddress(target), _port);
      } on SocketException catch (error) {
        lastError = error.message;
      } on Object catch (error) {
        lastError = '$error';
      }
    }
    announceCount++;
    lastAnnounceAt = DateTime.now();
  }

  void stop() {
    _timer?.cancel();
    _targetTimer?.cancel();
    _socket.close();
  }
}
