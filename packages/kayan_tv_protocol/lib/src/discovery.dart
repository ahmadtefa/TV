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
  static Future<DiscoveryBeacon> startBeacon({
    required KayanDevice Function() device,
    int discoveryPort = kDefaultDiscoveryPort,
    Duration interval = const Duration(seconds: 2),
  }) async {
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      discoveryPort,
      reuseAddress: true,
    );
    socket.broadcastEnabled = true;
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
    void announce() {
      final payload = jsonEncode({
        'kayan': kDiscoveryMagic,
        'v': kProtocolVersion,
        'type': 'announce',
        'device': device().toJson(),
      });
      try {
        socket.send(
          utf8.encode(payload),
          InternetAddress('255.255.255.255'),
          discoveryPort,
        );
      } on SocketException {
        // No network right now; the next tick tries again.
      }
    }

    announce();
    final timer = Timer.periodic(interval, (_) => announce());
    return DiscoveryBeacon._(timer, socket);
  }

  static void _sendProbe(RawDatagramSocket socket, int port) {
    final payload = jsonEncode({
      'kayan': kDiscoveryMagic,
      'v': kProtocolVersion,
      'type': 'discover',
    });
    try {
      socket.send(
        utf8.encode(payload),
        InternetAddress('255.255.255.255'),
        port,
      );
    } on SocketException {
      // Interface without broadcast; nothing to do.
    }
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

/// Handle for a running beacon.
class DiscoveryBeacon {
  DiscoveryBeacon._(this._timer, this._socket);

  final Timer _timer;
  final RawDatagramSocket _socket;

  void stop() {
    _timer.cancel();
    _socket.close();
  }
}
