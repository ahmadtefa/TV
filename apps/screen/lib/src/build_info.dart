import 'dart:ffi' show Abi;

/// The number in pubspec.yaml after the `+`. A test keeps the two the same.
const int kBuildNumber = 7216;

/// The version code Android shows for this install: the build number plus
/// 2000 on a 64-bit phone or box and plus 1000 on a 32-bit one, the same
/// numbers the files are named with.
int installedVersionCode() {
  final abi = Abi.current();
  if (abi == Abi.androidArm64) return kBuildNumber + 2000;
  if (abi == Abi.androidArm) return kBuildNumber + 1000;
  return kBuildNumber;
}
