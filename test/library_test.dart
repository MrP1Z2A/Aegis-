import 'dart:io';
import 'dart:typed_data';

import 'package:aegis/models.dart';
import 'package:aegis/services/library.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Downloads run against a real local server, including its bad behaviour.
void main() {
  final bytes = Uint8List.fromList(
    List.generate(600000, (i) => (i * 31 + i ~/ 256) % 256),
  );
  const item = DriveItem(id: 'v1', name: 'Film.mp4', mimeType: 'video/mp4');

  late Directory dir;
  late HttpServer server;
  late Future<void> Function(HttpRequest) handler;
  late List<String?> ranges;

  Library newLibrary() => Library(
    videoDir: Directory(p.join(dir.path, 'videos')),
    index: File(p.join(dir.path, 'library.json')),
    source: (_) async => (
      url: Uri.parse('http://127.0.0.1:${server.port}/'),
      headers: <String, String>{},
    ),
    retryDelay: const Duration(milliseconds: 5),
  );

  Future<void> until(bool Function() test) async {
    final deadline = DateTime.now().add(const Duration(seconds: 15));
    while (!test()) {
      if (DateTime.now().isAfter(deadline)) fail('timed out');
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  Future<void> serve(HttpRequest r, {bool honourRange = true}) async {
    final range = r.headers.value('range');
    final start = range == null || !honourRange
        ? 0
        : int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
    r.response.headers.contentType = ContentType('video', 'mp4');
    if (start >= bytes.length) {
      r.response.statusCode = 416;
      r.response.headers.set('content-range', 'bytes */${bytes.length}');
    } else {
      if (range != null && honourRange) {
        r.response.statusCode = 206;
        r.response.headers.set(
          'content-range',
          'bytes $start-${bytes.length - 1}/${bytes.length}',
        );
      }
      r.response.contentLength = bytes.length - start;
      r.response.add(Uint8List.sublistView(bytes, start));
    }
    await r.response.close();
  }

  /// Sends the first 200 KB, then hangs.
  Future<void> stall(HttpRequest r) async {
    r.response.bufferOutput = false;
    r.response.contentLength = bytes.length;
    r.response.add(Uint8List.sublistView(bytes, 0, 200000));
    await r.response.flush();
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('aegis_test');
    ranges = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      ranges.add(r.headers.value('range'));
      try {
        await handler(r);
      } catch (_) {
        // The client went away.
      }
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  Future<void> expectComplete(Library library) async {
    await until(() => library.find('v1')!.status == DownloadStatus.done);
    final file = library.fileOf(library.find('v1')!);
    expect(await file.readAsBytes(), bytes);
    expect(File('${file.path}.part').existsSync(), isFalse);
    await library.flush();
  }

  test('downloads a file and remembers it', () async {
    handler = serve;
    final library = newLibrary();
    await library.load();
    library.add(item);
    await expectComplete(library);
    library.savePosition(
      'v1',
      const Duration(minutes: 3),
      const Duration(minutes: 90),
    );
    await library.flush();

    final reopened = newLibrary();
    await reopened.load();
    expect(reopened.find('v1')!.status, DownloadStatus.done);
    expect(reopened.positionOf('v1'), const Duration(minutes: 3));
  });

  test('continues after a pause and an app restart', () async {
    handler = stall;
    final library = newLibrary();
    await library.load();
    library.add(item);
    await until(() => library.find('v1')!.received == 200000);
    await library.pause(library.find('v1')!);
    await library.flush();

    handler = serve;
    final reopened = newLibrary();
    await reopened.load();
    final d = reopened.find('v1')!;
    expect((d.status, d.received), (DownloadStatus.paused, 200000));
    reopened.resume(d);
    await expectComplete(reopened);
    expect(ranges, [null, 'bytes=200000-']);
  });

  test('starts over when the server ignores the range', () async {
    handler = stall;
    final library = newLibrary();
    await library.load();
    library.add(item);
    await until(() => library.find('v1')!.received == 200000);
    await library.pause(library.find('v1')!);
    handler = (r) => serve(r, honourRange: false);
    library.resume(library.find('v1')!);
    await expectComplete(library);
  });

  test('recovers from a dropped connection by itself', () async {
    var calls = 0;
    handler = (r) async {
      if (calls++ > 0) return serve(r);
      final socket = await r.response.detachSocket(writeHeaders: false);
      socket.add(
        'HTTP/1.1 200 OK\r\ncontent-type: video/mp4\r\n'
                'content-length: ${bytes.length}\r\n\r\n'
            .codeUnits,
      );
      socket.add(Uint8List.sublistView(bytes, 0, 100000));
      await socket.close();
    };
    final library = newLibrary();
    await library.load();
    library.add(item);
    await expectComplete(library);
    expect(ranges.last, startsWith('bytes='));
  });

  test('a finished partial file is kept, not fetched again', () async {
    handler = serve;
    final library = newLibrary();
    await library.load();
    await File(p.join(library.videoDir.path, 'Film.mp4.part'))
        .writeAsBytes(bytes);
    library.add(item);
    await expectComplete(library);
  });

  test('a Google web page is an error, not a video', () async {
    handler = (r) async {
      r.response.headers.contentType = ContentType.html;
      r.response.write('<html>Quota exceeded</html>');
      await r.response.close();
    };
    final library = newLibrary();
    await library.load();
    library.add(item);
    await until(() => library.find('v1')!.status == DownloadStatus.failed);
    expect(library.find('v1')!.error, contains('Anyone with the link'));
    expect(library.videoDir.listSync(), isEmpty);
    await library.flush();
  });

  test('delete stops the download and removes its file', () async {
    handler = stall;
    final library = newLibrary();
    await library.load();
    library.add(item);
    await until(() => library.find('v1')!.received > 0);
    await library.delete(library.find('v1')!);
    expect(library.downloads, isEmpty);
    expect(library.videoDir.listSync(), isEmpty);
    await library.flush();
  });

  test('same-named files do not overwrite each other', () async {
    handler = serve;
    final library = newLibrary();
    await library.load();
    library.add(item);
    library.add(
      const DriveItem(id: 'v2', name: 'film.mp4', mimeType: 'video/mp4'),
    );
    await expectComplete(library);
    await until(() => library.find('v2')!.status == DownloadStatus.done);
    expect(library.find('v2')!.fileName, 'film (2).mp4');
    await library.flush();
  });
}
