// Private fields cannot be named initializing formals here.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../models.dart';
import 'drive_api.dart';

enum DownloadStatus { queued, downloading, paused, failed, done }

class Download {
  Download(this.item, this.fileName, {this.status = DownloadStatus.queued});

  final DriveItem item;
  final String fileName;
  DownloadStatus status;
  int received = 0;
  int? total;
  String? error;

  http.Client? _client;
  Future<void>? _run;

  bool get isActive =>
      status == DownloadStatus.queued || status == DownloadStatus.downloading;

  double? get progress {
    final size = total ?? item.size;
    return size == null || size == 0 ? null : (received / size).clamp(0, 1);
  }
}

/// The course files kept on this device, plus where you stopped watching each one.
///
/// Unfinished downloads live in a `.part` file and continue from where they
/// stopped, also after the app was closed.
class Library extends ChangeNotifier {
  Library({
    required this.videoDir,
    required File index,
    required Future<MediaSource> Function(DriveItem) source,
    http.Client Function()? newClient,
    this.retryDelay = const Duration(seconds: 2),
  }) : _index = index,
       _source = source,
       _newClient = newClient ?? http.Client.new;

  static const _maxParallel = 2;
  static const _maxRetries = 5;

  final Directory videoDir;
  final Duration retryDelay;
  final File _index;
  final Future<MediaSource> Function(DriveItem) _source;
  final http.Client Function() _newClient;

  final List<Download> _downloads = [];
  final Map<String, int> _positions = {};
  Future<void> _saving = Future.value();
  DateTime _lastTick = DateTime(0);

  /// Newest first.
  List<Download> get downloads => List.unmodifiable(_downloads.reversed);

  Download? find(String id) =>
      _downloads.where((d) => d.item.id == id).firstOrNull;

  File fileOf(Download d) => File(p.join(videoDir.path, d.fileName));
  File _partOf(Download d) => File('${fileOf(d).path}.part');

  Duration positionOf(String id) => Duration(milliseconds: _positions[id] ?? 0);

  Future<void> load() async {
    await videoDir.create(recursive: true);
    if (!await _index.exists()) return;
    try {
      final json = jsonDecode(await _index.readAsString()) as Map;
      for (final entry in json['downloads'] as List) {
        final d = Download(
          DriveItem.fromJson(entry['item'] as Map<String, dynamic>),
          entry['file'] as String,
        );
        d.total = entry['total'] as int?;
        if (entry['done'] == true) {
          // Deleted outside the app: drop it from the list.
          if (!await fileOf(d).exists()) continue;
          d.status = DownloadStatus.done;
          d.received = await fileOf(d).length();
        } else {
          d.status = DownloadStatus.paused;
          final part = _partOf(d);
          if (await part.exists()) d.received = await part.length();
        }
        _downloads.add(d);
      }
      _positions.addAll((json['positions'] as Map).cast<String, int>());
    } catch (e) {
      debugPrint('Could not read the library index: $e');
      await _index.copy('${_index.path}.broken');
    }
    notifyListeners();
  }

  void savePosition(String id, Duration position, Duration length) {
    if (length <= Duration.zero) return;
    final nearEnd = position.inMilliseconds > length.inMilliseconds * 0.96;
    if (nearEnd || position < const Duration(seconds: 10)) {
      _positions.remove(id);
    } else {
      _positions[id] = position.inMilliseconds;
    }
    unawaited(_save());
  }

  void add(DriveItem item) {
    final existing = find(item.id);
    if (existing != null) {
      resume(existing);
      return;
    }
    _downloads.add(Download(item, _freeName(item.name)));
    _pump();
  }

  void resume(Download d) {
    if (d.isActive || d.status == DownloadStatus.done) return;
    d.status = DownloadStatus.queued;
    d.error = null;
    _pump();
  }

  void resumeAll() {
    for (final d in _downloads) {
      if (d.isActive || d.status == DownloadStatus.done) continue;
      d.status = DownloadStatus.queued;
      d.error = null;
    }
    _pump();
  }

  Future<void> pauseAll() async {
    final active = _downloads.where((d) => d.isActive).toList();
    // Mark all of them first, so that pausing one does not start the next.
    for (final d in active) {
      d.status = DownloadStatus.paused;
      d._client?.close();
    }
    _changed();
    await Future.wait([for (final d in active) ?d._run]);
  }

  Future<void> pause(Download d) async {
    if (!d.isActive) return;
    d.status = DownloadStatus.paused;
    d._client?.close();
    notifyListeners();
    await d._run;
    _pump();
  }

  Future<void> delete(Download d) async {
    await pause(d);
    await d._run;
    for (final file in [fileOf(d), _partOf(d)]) {
      if (await file.exists()) await file.delete();
    }
    _downloads.remove(d);
    _positions.remove(d.item.id);
    _changed();
  }

  String _freeName(String name) {
    final safe = safeFileName(name);
    final base = p.basenameWithoutExtension(safe);
    final ext = p.extension(safe);
    bool taken(String n) =>
        _downloads.any((d) => d.fileName.toLowerCase() == n.toLowerCase()) ||
        File(p.join(videoDir.path, n)).existsSync();
    var result = safe;
    for (var i = 2; taken(result); i++) {
      result = '$base ($i)$ext';
    }
    return result;
  }

  void _pump() {
    var running = _downloads.where((d) => d._run != null).length;
    for (final d in _downloads) {
      if (running >= _maxParallel) break;
      if (d.status != DownloadStatus.queued || d._run != null) continue;
      running++;
      d.status = DownloadStatus.downloading;
      d._run = _download(d).whenComplete(() {
        d._run = null;
        _pump();
      });
    }
    _changed();
  }

  Future<void> _download(Download d) async {
    var failures = 0;
    while (d.status == DownloadStatus.downloading) {
      final before = d.received;
      try {
        await _transfer(d);
        return;
      } catch (e) {
        // Paused or deleted: closing the client is what threw.
        if (d.status != DownloadStatus.downloading) return;
        if (d.received > before) failures = 0;
        final network =
            e is SocketException ||
            e is HttpException ||
            e is http.ClientException ||
            e is TimeoutException;
        if (!network || ++failures > _maxRetries) {
          d.status = DownloadStatus.failed;
          d.error = switch (e) {
            _ when network => 'Connection lost. Tap to try again.',
            FileSystemException() =>
              'Could not save the file. Is the disk full?',
            _ => '$e',
          };
          return;
        }
        await Future<void>.delayed(retryDelay * failures);
      }
    }
  }

  Future<void> _transfer(Download d) async {
    final part = _partOf(d);
    var have = await part.exists() ? await part.length() : 0;
    final source = await _source(d.item);
    if (d.status != DownloadStatus.downloading) return;

    final client = d._client = _newClient();
    try {
      final request = http.Request('GET', source.url)
        ..headers.addAll(source.headers)
        // Compression would make byte offsets meaningless.
        ..headers['Accept-Encoding'] = 'identity';
      if (have > 0) request.headers['Range'] = 'bytes=$have-';
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 60));

      final size = totalSize(response);
      if (response.statusCode == 416) {
        if (size == null || size != have) {
          await part.delete();
          throw http.ClientException('The partial file no longer matches');
        }
        d.total = size;
        d.received = have;
      } else {
        if (response.statusCode == 429 || response.statusCode >= 500) {
          throw http.ClientException('Server busy (${response.statusCode})');
        }
        checkMediaResponse(response);
        final changed =
            response.statusCode == 206 &&
            d.total != null &&
            size != null &&
            size != d.total;
        if (changed) {
          await part.delete();
          d.total = null;
          throw http.ClientException('The file changed on Drive');
        }
        if (response.statusCode == 200) have = 0;
        d.total = size ?? d.item.size;
        d.received = have;

        final out = await part.open(
          mode: have > 0 ? FileMode.append : FileMode.write,
        );
        try {
          await for (final chunk in response.stream.timeout(
            const Duration(seconds: 60),
          )) {
            await out.writeFrom(chunk);
            d.received += chunk.length;
            _tick();
          }
        } finally {
          await out.close();
        }
      }
      if (d.status != DownloadStatus.downloading) return;
      if (d.total != null && d.received != d.total) {
        throw http.ClientException('The connection closed early');
      }
      await part.rename(fileOf(d).path);
      d.status = DownloadStatus.done;
    } finally {
      client.close();
      d._client = null;
    }
  }

  void _tick() {
    final now = DateTime.now();
    if (now.difference(_lastTick) < const Duration(milliseconds: 250)) return;
    _lastTick = now;
    notifyListeners();
  }

  void _changed() {
    notifyListeners();
    unawaited(_save());
  }

  /// Writes the index one save at a time, through a temporary file so that a
  /// crash cannot leave half an index behind.
  Future<void> _save() => _saving = _saving.then((_) async {
    try {
      final json = jsonEncode({
        'downloads': [
          for (final d in _downloads)
            {
              'item': d.item.toJson(),
              'file': d.fileName,
              'total': d.total,
              'done': d.status == DownloadStatus.done,
            },
        ],
        'positions': _positions,
      });
      final temp = File('${_index.path}.tmp');
      await temp.writeAsString(json, flush: true);
      await temp.rename(_index.path);
    } catch (e) {
      debugPrint('Could not save the library index: $e');
    }
  });

  /// Completes when everything queued so far is on disk.
  Future<void> flush() => _saving;
}
