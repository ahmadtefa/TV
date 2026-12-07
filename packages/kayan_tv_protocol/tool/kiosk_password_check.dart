// Live check of POST /api/v1/kiosk/password against a real screen server on
// this machine: prints the status code and body for an unpaired caller, a
// display client and the manager. Run with:
//   dart run tool/kiosk_password_check.dart
import 'dart:convert';
import 'dart:io';

import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

import 'fake_server.dart';

Future<void> main() async {
  const port = 47899;
  final delegate = Fake();
  final server =
      KayanScreenServer(delegate: delegate, port: port, pin: '123456');
  await server.start();
  final client = HttpClient();

  Future<void> call(String label, String token, String body) async {
    final request =
        await client.post('127.0.0.1', port, '/api/v1/kiosk/password');
    if (token.isNotEmpty) {
      request.headers.set('Authorization', 'Bearer $token');
    }
    request.headers.contentType = ContentType.json;
    request.write(body);
    final response = await request.close();
    final text = await response.transform(utf8.decoder).join();
    stdout.writeln('$label -> ${response.statusCode} $text');
    stdout.writeln('   password now: ${delegate.exitPassword}');
  }

  final api = ScreenApi(baseUri: Uri.parse('http://127.0.0.1:$port'));
  stdout.writeln('=== before pairing ===');
  await call('unpaired', '', '{"password":"9182"}');
  final display = await api.pair(
      pin: '123456', client: 'display', name: 'display program');
  stdout.writeln('=== with the display client token ===');
  await call('display', display, '{"password":"9182"}');
  final manager = await api.pair(
      pin: '123456', client: 'manager', name: 'manager program');
  stdout.writeln('=== with the manager token ===');
  await call('manager short', manager, '{"password":"12"}');
  await call('manager ok', manager, '{"password":"9182"}');

  api.close();
  client.close();
  await server.stop();
}
