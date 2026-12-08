import 'dart:io';

import 'package:flutter/services.dart';

/// One storage volume the screen can see, usually the USB flash drive.
///
/// The Android side lists every volume from the system storage service and
/// from the app's external folders, so a flash drive that Android mounts but
/// never hands to `getExternalFilesDirs` still shows up here.
class StorageVolume {
  const StorageVolume({
    required this.path,
    this.label = '',
    this.removable = false,
    this.freeBytes = 0,
    this.totalBytes = 0,
    this.root = '',
    this.uuid = '',
    this.state = '',
    this.description = '',
    this.via = '',
    this.writable = true,
    this.appDir = '',
  });

  /// The folder the app writes under: the volume root when it is writable,
  /// otherwise the app's own folder on that volume. Empty when neither works.
  final String path;
  final String label;
  final bool removable;
  final int freeBytes;
  final int totalBytes;

  /// The volume root as Android names it, such as `/storage/1A2B-3C4D`.
  final String root;

  /// The volume UUID; a flash drive looks like `1A2B-3C4D`.
  final String uuid;

  /// Android's mount state: `mounted`, `unmounted`, `removed`, …
  final String state;

  /// What the system settings call this volume, in the device language.
  final String description;

  /// How the writable folder was reached: `root`, `root-alt`, `app-dir`, or
  /// `blocked` when the volume is mounted read-only.
  final String via;

  /// True when the app can really write here.
  final bool writable;

  /// The app folder Android reported for this volume, when it reported one.
  final String appDir;

  /// The path to show a person: the writable folder, or the root when the
  /// volume is blocked.
  String get displayPath => path.isNotEmpty ? path : root;

  static StorageVolume fromMap(Map<Object?, Object?> map) => StorageVolume(
        path: map['path'] as String? ?? '',
        label: map['label'] as String? ?? '',
        removable: map['removable'] as bool? ?? false,
        freeBytes: (map['freeBytes'] as num?)?.toInt() ?? 0,
        totalBytes: (map['totalBytes'] as num?)?.toInt() ?? 0,
        root: map['root'] as String? ?? '',
        uuid: map['uuid'] as String? ?? '',
        state: map['state'] as String? ?? '',
        description: map['description'] as String? ?? '',
        via: map['via'] as String? ?? '',
        writable: map['writable'] as bool? ?? true,
        appDir: map['appDir'] as String? ?? '',
      );
}

/// The small Android side of the app: volumes, the bell sound, screen power
/// and kiosk mode. Everything falls back quietly when the platform is not
/// Android (tests and desktop previews).
class DeviceChannel {
  static const MethodChannel _channel = MethodChannel('kayan/tv');

  /// Any call into the Android side, for services that own their own rules.
  Future<void> invoke(String method, Map<String, Object?> args) =>
      _invoke(method, args);

  Future<List<StorageVolume>> volumes() async {
    try {
      final raw = await _channel.invokeListMethod<Object?>('volumes');
      if (raw == null) return const [];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(StorageVolume.fromMap)
          .where((volume) => volume.path.isNotEmpty || volume.root.isNotEmpty)
          .toList();
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  /// Every subnet broadcast address the device reports, such as
  /// `192.168.1.255`. Some Wi-Fi networks drop the limited broadcast
  /// (`255.255.255.255`) and pass these, so the screen sends to both.
  Future<List<String>> broadcasts() async {
    try {
      final raw = await _channel.invokeListMethod<String>('broadcasts');
      return raw ?? const [];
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
