import 'dart:async';

import 'package:http/http.dart' as http;

import '../models.dart';
import 'catalog.dart';

typedef ScanResult = ({FolderNode root, List<String> unread});

/// Reads a folder and everything below it.
class Scanner {
  Scanner(
    this._children, {
    this.onProgress,
    this.retryDelay = const Duration(seconds: 2),
  });

  static const _parallel = 4;

  final Future<List<DriveItem>> Function(DriveItem folder) _children;
  final void Function(int folders, int files)? onProgress;
  final Duration retryDelay;

  final _seen = <String>{};
  final _unread = <String>[];
  final _waiting = <Completer<void>>[];
  int _running = 0, _folders = 0, _files = 0;
  bool _cancelled = false;

  void cancel() => _cancelled = true;

  /// Folders that cannot be read are listed in the result instead of losing
  /// everything else. Only a failure of [root] itself throws.
  Future<ScanResult> scan(DriveItem root) async {
    _seen.add(root.id);
    final node = await _read(root, isRoot: true);
    return (root: node, unread: _unread);
  }

  Future<FolderNode> _read(DriveItem folder, {bool isRoot = false}) async {
    List<DriveItem> items;
    try {
      items = await _limited(() => _retry(folder));
    } catch (_) {
      if (isRoot || _cancelled) rethrow;
      _unread.add(folder.name);
      return FolderNode(folder, const [], const []);
    }
    final files = items.where((i) => !i.isFolder).toList();
    _folders++;
    _files += files.length;
    onProgress?.call(_folders, _files);
    // A shortcut can lead back to a folder that was already read.
    final folders = items.where((i) => i.isFolder && _seen.add(i.id)).toList();
    return FolderNode(folder, files, await Future.wait(folders.map(_read)));
  }

  Future<List<DriveItem>> _retry(DriveItem folder) async {
    for (var attempt = 1; ; attempt++) {
      if (_cancelled) throw const ScanCancelled();
      try {
        return await _children(folder);
      } catch (e) {
        final network = e is http.ClientException || e is TimeoutException;
        if (!network || attempt == 4) rethrow;
        await Future<void>.delayed(retryDelay * attempt);
      }
    }
  }

  Future<T> _limited<T>(Future<T> Function() task) async {
    if (_running >= _parallel) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    } else {
      _running++;
    }
    try {
      return await task();
    } finally {
      // Hands this place straight to the next one waiting.
      if (_waiting.isEmpty) {
        _running--;
      } else {
        _waiting.removeAt(0).complete();
      }
    }
  }
}

class ScanCancelled implements Exception {
  const ScanCancelled();
}
