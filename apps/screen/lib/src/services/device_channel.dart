import 'dart:io';

import 'package:flutter/services.dart';

/// One storage volume the screen can see, usually the USB flash drive.
class StorageVolume {
  const StorageVolume({
    required this.path,
    this.label = '',
    this.removable = false,
    this.freeBytes = 0,
    this.totalBytes = 0,
  });

  final String path;
  final String label;
  final bool removable;
  final int freeBytes;
  final int totalBytes;

  static StorageVolume fromMap(Map<Object?, Object?> map) => StorageVolume(
        path: map['path'] as String? ?? '',
        label: map['label'] as String? ?? '',
        removable: map['removable'] as bool? ?? false,
        freeBytes: (map['freeBytes'] as num?)?.toInt() ?? 0,
        totalBytes: (map['totalBytes'] as num?)?.toInt() ?? 0,
      );
}

/// The small Android side of the app: volumes, the bell sound, screen power
/// and kiosk mode. Everything falls back quietly when the platform is not
/// Android (tests and desktop previews).
class DeviceChannel {
  static const MethodChannel _channel = MethodChannel('kayan/tv');

  Future<List<StorageVolume>> volumes() async {
    try {
      final raw = await _channel.invokeListMethod<Object?>('volumes');
      if (raw == null) return const [];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(StorageVolume.fromMap)
          .where((volume) => volume.path.isNotEmpty)
          .toList();
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  Future<void> playRingtone() => _invoke('playRingtone');

  Future<void> stopRingtone() => _invoke('stopRingtone');

  Future<void> setScreenOn(bool on) => _invoke('setScreenOn', {'on': on});

  /// Panel brightness as a percentage; the Android side clamps it too.
  Future<void> setBrightness(int percent) =>
      _invoke('setBrightness', {'percent': percent});

  /// Pins the app to the foreground. Returns true when the device is a device
  /// owner and the app cannot be left at all.
  Future<bool> enterKiosk() async {
    try {
      return await _channel.invokeMethod<bool>('enterKiosk') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> exitKiosk() => _invoke('exitKiosk');

  Future<bool> isDeviceOwner() async {
    try {
      return await _channel.invokeMethod<bool>('isDeviceOwner') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Free bytes on the volume that holds [path], read from the platform.
  Future<(int free, int total)> spaceOf(String path) async {
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>('space', {'path': path});
      return (
        (raw?['freeBytes'] as num?)?.toInt() ?? 0,
        (raw?['totalBytes'] as num?)?.toInt() ?? 0,
      );
    } on MissingPluginException {
      return (0, 0);
    } on PlatformException {
      return (0, 0);
    }
  }

  Future<void> _invoke(String method, [Map<String, Object?>? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // Not on Android.
    } on PlatformException {
      // Nothing useful to do; the screen keeps playing.
    }
  }

  /// True when the app is really running on Android.
  bool get isAndroid => Platform.isAndroid;
}
