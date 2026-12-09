import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_screen/src/build_info.dart';

void main() {
  test('the build number matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(r'^version:\s*\S+\+(\d+)', multiLine: true)
        .firstMatch(pubspec);
    expect(match, isNotNull);
    expect(int.parse(match!.group(1)!), kBuildNumber);
  });
}
