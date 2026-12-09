import 'dart:convert';
import 'dart:math';

import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Everything the screen must remember across a power cut.
class SettingsStore {
  SettingsStore(this._prefs);

  final SharedPreferences _prefs;

  static Future<SettingsStore> load() async =>
      SettingsStore(await SharedPreferences.getInstance());

  static const _kDeviceId = 'device_id';
  static const _kDeviceName = 'device_name';
  static const _kPin = 'pair_pin';
  static const _kExitPassword = 'exit_password';
  static const _kTokens = 'tokens';
  static const _kManifest = 'manifest';
  static const _kRevision = 'revision';
  static const _kBrightness = 'brightness';
  static const _kBrand = 'brand';
  static const _kDisplay = 'display';

  String get deviceId {
    final existing = _prefs.getString(_kDeviceId);
    if (existing != null && existing.isNotEmpty) return existing;
    final random = Random.secure();
    final id = List<int>.generate(8, (_) => random.nextInt(256))
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    _prefs.setString(_kDeviceId, id);
    return id;
  }

  String get deviceName {
    final stored = _prefs.getString(_kDeviceName);
    if (stored == null || stored.isEmpty) return kDefaultScreenName;
    return stored;
  }

  Future<void> setDeviceName(String name) =>
      _prefs.setString(_kDeviceName, name.trim().isEmpty ? kDefaultScreenName : name.trim());

  /// The PIN a client must type once to pair with this screen.
  String get pin {
    final stored = _prefs.getString(_kPin);
    if (stored != null && stored.length == 6) return stored;
    final fresh = _newPin();
    _prefs.setString(_kPin, fresh);
    return fresh;
  }

  String get exitPassword => _prefs.getString(_kExitPassword) ?? '2468';

  Future<void> setExitPassword(String value) => _prefs.setString(_kExitPassword, value);

  Future<String> resetPin() async {
    final fresh = _newPin();
    await _prefs.setString(_kPin, fresh);
    return fresh;
  }

  String _newPin() {
    final random = Random.secure();
    return List<int>.generate(6, (_) => random.nextInt(10)).join();
  }

  List<String> get tokens => _prefs.getStringList(_kTokens) ?? const [];

  /// Forgets every paired program.
  Future<void> clearTokens() async {
    await _prefs.remove(_kTokens);
  }

  Future<void> addToken(String token) async {
    if (token.isEmpty) return;
    final list = tokens.toList();
    if (list.contains(token)) return;
    list.add(token);
    await _prefs.setStringList(_kTokens, list);
  }

  int get revision => _prefs.getInt(_kRevision) ?? 0;

  /// Panel brightness, kept so the screen comes back the same after a power cut.
  int get brightness =>
      clampBrightness(_prefs.getInt(_kBrightness) ?? kDefaultBrightness);

  Future<void> setBrightness(int percent) =>
      _prefs.setInt(_kBrightness, clampBrightness(percent));

  /// Header on or off, kept across a power cut.
  DisplayConfig get display {
    final raw = _prefs.getString(_kDisplay);
    if (raw == null || raw.isEmpty) return const DisplayConfig();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return DisplayConfig.fromJson(decoded.cast<String, Object?>());
      }
    } on FormatException {
      // Fall through to the default: header shown.
    }
    return const DisplayConfig();
  }

  Future<void> saveDisplay(DisplayConfig display) =>
      _prefs.setString(_kDisplay, jsonEncode(display.toJson()));

  /// The company name and logo the manager set, kept across a power cut.
  BrandConfig get brand {
    final raw = _prefs.getString(_kBrand);
    if (raw == null || raw.isEmpty) return const BrandConfig();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return BrandConfig.fromJson(decoded.cast<String, Object?>());
      }
    } on FormatException {
      // Fall through to the default brand.
    }
    return const BrandConfig();
  }

  Future<void> saveBrand(BrandConfig brand) =>
      _prefs.setString(_kBrand, jsonEncode(brand.toJson()));

  /// The last playlist, so the screen keeps working after a restart.
  PlaylistManifest get manifest {
    final raw = _prefs.getString(_kManifest);
    if (raw == null || raw.isEmpty) return PlaylistManifest.empty;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return PlaylistManifest.fromJson(decoded.cast<String, Object?>());
      }
    } on FormatException {
      // Fall through to empty.
    }
    return PlaylistManifest.empty;
  }

  Future<void> saveManifest(PlaylistManifest manifest) async {
    await _prefs.setString(_kManifest, jsonEncode(manifest.toJson()));
    await _prefs.setInt(_kRevision, manifest.revision);
  }
}
