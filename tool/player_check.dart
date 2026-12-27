import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aegis/models.dart';
import 'package:aegis/ui/google_player.dart';
import 'package:flutter/material.dart';

/// Checks the web player on a real device: a page with a sound in a frame from
/// another site, like Google's. It has to report its position and resume where
/// asked. Writes the outcome to the file named by PLAYER_CHECK.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final log = File(Platform.environment['PLAYER_CHECK']!);
  final seen = <String>{};
  void finish(String outcome) {
    log.writeAsStringSync(
      outcome == 'ok' ? outcome : '$outcome; seen: ${seen.join(', ')}',
      flush: true,
    );
    exit(0);
  }

  if (!await GooglePlayer.available) finish('no web view');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  // By default it forbids showing its pages in frames.
  server.defaultResponseHeaders.clear();
  server.listen((request) async {
    final response = request.response;
    seen.add('${request.uri}');
    switch (request.uri.path) {
      case '/sound':
        final sound = _silence(seconds: 60);
        final range = RegExp(r'bytes=(\d+)-(\d*)')
            .firstMatch(request.headers.value('range') ?? '');
        final from = int.parse(range?[1] ?? '0');
        final to = int.tryParse(range?[2] ?? '') ?? sound.length - 1;
        response.headers
          ..set('content-type', 'audio/wav')
          ..set('accept-ranges', 'bytes');
        if (range != null) {
          response.statusCode = 206;
          response.headers.set(
            'content-range',
            'bytes $from-$to/${sound.length}',
          );
        }
        response.add(sound.sublist(from, to + 1));
      case '/frame':
        response.headers.contentType = ContentType.html;
        response.write(
          '<video src="/sound" muted autoplay></video>${_tell('frame')}',
        );
      default:
        response.headers.contentType = ContentType.html;
        response.write(
          '<iframe src="http://localhost:${server.port}/frame" '
          'allow="autoplay"></iframe>${_tell('page')}',
        );
    }
    await response.close();
  });

  runApp(
    MaterialApp(
      home: GooglePlayer(
        item: const DriveItem(id: 'x', name: 'x', mimeType: 'audio/wav'),
        page: Uri.parse('http://127.0.0.1:${server.port}/'),
        start: const Duration(seconds: 30),
        controls: GooglePlayerControls(),
        onPosition: (position, length) {
          seen.add('at ${position.inSeconds} of ${length.inSeconds}');
          if (position.inSeconds >= 30 && length.inSeconds == 60) finish('ok');
        },
      ),
    ),
  );
  await Future<void>.delayed(const Duration(seconds: 40));
  finish('the player did not report its position');
}

/// Makes a page tell the server what it sees, so a failure explains itself.
String _tell(String name) =>
    '''
<script>
setInterval(() => {
  const a = document.querySelector('video');
  const app = window.flutter_inappwebview;
  fetch('/told?' + ['$name', 'script', !!window.aegisReady, 'app',
    !!(app && app.callHandler), 'sound', a ? Math.floor(a.currentTime / 10) : '-',
    a ? a.paused : '-', a && a.error ? a.error.code : '-'].join('_'));
}, 3000);
</script>''';

Uint8List _silence({required int seconds}) {
  const rate = 8000;
  final size = rate * seconds;
  final header = ByteData(44);
  void text(int at, String s) =>
      header.buffer.asUint8List().setAll(at, ascii.encode(s));
  text(0, 'RIFF');
  header.setUint32(4, 36 + size, Endian.little);
  text(8, 'WAVEfmt ');
  header
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate, Endian.little)
    ..setUint16(32, 1, Endian.little)
    ..setUint16(34, 8, Endian.little);
  text(36, 'data');
  header.setUint32(40, size, Endian.little);
  return Uint8List(44 + size)
    ..fillRange(44, 44 + size, 128)
    ..setAll(0, header.buffer.asUint8List());
}
