import 'dart:io';

import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

import 'fake_server.dart';

/// Runs `tools/verify_screen.sh` against the in-process fake screen, so the
/// script itself is exercised without a device.
Future<void> main() async {
  final server = KayanScreenServer(delegate: Fake(), port: 47800, pin: '123456');
  await server.start();
  final result = await Process.run(
    'bash',
    ['tools/verify_screen.sh', '--ip', '127.0.0.1', '--pin', '123456', '--exit-kiosk'],
    workingDirectory: Directory.current.parent.parent.path,
  );
  stdout.write(result.stdout);
  stderr.write(result.stderr);
  await server.stop();
  exit(result.exitCode);
}
