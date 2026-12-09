import 'dart:ffi' show Abi;
import 'dart:io';

/// What the box is, read from the box itself.
///
/// The screen prints these lines on its own face during a diagnosis, so nobody
/// has to go looking for Android version, CPU or memory in a settings menu.
class DeviceFacts {
  const DeviceFacts._();

  /// The ABI this build was installed as.
  static String abiName() {
    final abi = Abi.current();
    if (abi == Abi.androidArm64) return 'arm64-v8a';
    if (abi == Abi.androidArm) return 'armeabi-v7a';
    if (abi == Abi.androidX64) return 'x86_64';
    if (abi == Abi.androidIA32) return 'x86';
    return abi.toString().split('.').last;
  }

  /// The Android version the box reports.
  static String androidVersion() {
    final text = Platform.operatingSystemVersion.trim();
    if (text.isEmpty) return Platform.operatingSystem;
    return text;
  }

  /// The CPU model line the kernel prints, and how many cores it has.
  static ({String model, int cores}) cpu() {
    var model = '';
    var cores = 0;
    try {
      for (final line in File('/proc/cpuinfo').readAsLinesSync()) {
        final split = line.split(':');
        if (split.length < 2) continue;
        final key = split.first.trim().toLowerCase();
        final value = split.sublist(1).join(':').trim();
        if (key == 'processor') {
          if (value.isNotEmpty) cores++;
        } else if (value.isNotEmpty &&
            model.isEmpty &&
            (key == 'hardware' ||
                key == 'model name' ||
                key == 'cpu model' ||
                key == 'cpu part')) {
          model = value;
        }
      }
    } on Object {
      // A kernel that hides cpuinfo leaves the model blank; the core count
      // still comes from the process table below.
    }
    if (cores == 0) cores = Platform.numberOfProcessors;
    if (model.isEmpty) model = 'مش معروف';
    return (model: model, cores: cores);
  }

  /// Total memory in megabytes, as the kernel counts it.
  static int totalMemoryMb() {
    try {
      for (final line in File('/proc/meminfo').readAsLinesSync()) {
        if (!line.startsWith('MemTotal:')) continue;
        final digits = RegExp(r'\d+').firstMatch(line)?.group(0);
        final kb = int.tryParse(digits ?? '');
        if (kb == null) return 0;
        return (kb / 1024).round();
      }
    } on Object {
      return 0;
    }
    return 0;
  }

  /// The three lines the diagnostic panel prints about the box.
  static List<String> collect() {
    final processor = cpu();
    final memory = totalMemoryMb();
    return [
      'الجهاز: ${androidVersion()} · ${abiName()} · ${processor.cores} أنوية',
      'المعالج: ${processor.model}',
      'الذاكرة: ${memory > 0 ? '$memory ميجا' : 'مش معروفة'}',
    ];
  }
}
