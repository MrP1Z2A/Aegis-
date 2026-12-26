import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models.dart';
import 'drive_link.dart';
import 'google_auth.dart';

class DriveException implements Exception {
  DriveException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Where the bytes of a file are, and the headers needed to read them.
typedef MediaSource = ({Uri url, Map<String, String> headers});

typedef DrivePage = ({List<DriveItem> items, String? next});

const notSharedMessage =
    'Google did not hand over this file. Either it is not shared with '
    '"Anyone with the link", or it hit today\'s download limit.';

class DriveApi {
  DriveApi(this._auth, {http.Client? client})
    : _client = client ?? http.Client();

  final GoogleAuth _auth;
  final http.Client _client;

  static const _fields =
      'id,name,mimeType,size,resourceKey,thumbnailLink,'
      'shortcutDetails(targetId,targetMimeType,targetResourceKey)';

  static const _videoQuery =
      "(mimeType contains 'video/' or mimeType = 'application/x-matroska' "
      "or mimeType = 'application/octet-stream')";

  static String _quote(String text) =>
      "'${text.replaceAll(r'\', r'\\').replaceAll("'", r"\'")}'";

  /// Folders and videos inside [folderId] (`root` is My Drive).
  Future<DrivePage> folder(String folderId, {String? page}) => _list(
    '${_quote(folderId)} in parents and $_browsable',
    'folder,name_natural',
    page,
  );

  Future<DrivePage> sharedWithMe({String? page}) =>
      _list('sharedWithMe and $_browsable', 'folder,name_natural', page);

  /// Every video the account can see, newest first.
  Future<DrivePage> videos({String? page}) =>
      _list(_videoQuery, 'modifiedTime desc', page);

  Future<DrivePage> search(String text, {String? page}) =>
      _list('name contains ${_quote(text)} and $_browsable', null, page);

  static const _browsable =
      "($_videoQuery or mimeType = '$folderMime' or mimeType = '$shortcutMime')";

  Future<DrivePage> _list(String query, String? orderBy, String? page) async {
    final json = await _get('/drive/v3/files', {
      'q': '$query and trashed = false',
      'fields': 'nextPageToken,files($_fields)',
      'pageSize': '100',
      'supportsAllDrives': 'true',
      'includeItemsFromAllDrives': 'true',
      'orderBy': ?orderBy,
      'pageToken': ?page,
    });
    return (
      items: [
        for (final file in json['files'] as List? ?? const [])
          DriveItem.fromApi(file as Map<String, dynamic>),
      ].where((item) => item.isFolder || item.isVideo).toList(),
      next: json['nextPageToken'] as String?,
    );
  }

  /// Looks up what a share link points at. Uses the account when signed in and
  /// falls back to public access, which needs no account.
  Future<DriveItem> resolve(DriveLink link) async {
    if (_auth.isSignedIn) {
      try {
        final json = await _get(
          '/drive/v3/files/${link.id}',
          {'fields': _fields, 'supportsAllDrives': 'true'},
          resourceKey: (link.id, link.resourceKey),
        );
        return DriveItem.fromApi(json);
      } catch (_) {
        if (link.isFolder) rethrow;
      }
    }
    if (link.isFolder) {
      throw DriveException('Sign in to Google Drive to open folder links.');
    }

    final request = http.Request('GET', _publicUrl(link.id, link.resourceKey))
      ..headers['Range'] = 'bytes=0-0';
    final response = await _client
        .send(request)
        .timeout(const Duration(seconds: 30));
    // Only the headers matter; drop the body.
    await response.stream.listen(null).cancel();
    checkMediaResponse(response);
    final type = response.headers['content-type'] ?? '';
    return DriveItem(
      id: link.id,
      name: _fileName(response.headers['content-disposition']) ?? 'video.mp4',
      mimeType: type.split(';').first,
      size: totalSize(response),
      resourceKey: link.resourceKey,
      viaAccount: false,
    );
  }

  Future<MediaSource> source(DriveItem item, {Duration? validFor}) async {
    if (!item.viaAccount) {
      return (
        url: _publicUrl(item.id, item.resourceKey),
        headers: const <String, String>{},
      );
    }
    final token = validFor == null
        ? await _auth.accessToken()
        : await _auth.accessToken(validFor: validFor);
    return (
      url: Uri.https('www.googleapis.com', '/drive/v3/files/${item.id}', {
        'alt': 'media',
        'supportsAllDrives': 'true',
      }),
      headers: {
        'Authorization': 'Bearer $token',
        if (item.resourceKey case final key?)
          'X-Goog-Drive-Resource-Keys': '${item.id}/$key',
      },
    );
  }

  static Uri _publicUrl(String id, String? resourceKey) =>
      Uri.https('drive.usercontent.google.com', '/download', {
        'id': id,
        'export': 'download',
        // Skips the "too large to scan for viruses" page.
        'confirm': 't',
        'resourcekey': ?resourceKey,
      });

  Future<Map<String, dynamic>> _get(
    String path,
    Map<String, String> query, {
    (String, String?)? resourceKey,
  }) async {
    final token = await _auth.accessToken();
    final response = await _client
        .get(
          Uri.https('www.googleapis.com', path, query),
          headers: {
            'Authorization': 'Bearer $token',
            if (resourceKey case (final id, final key?))
              'X-Goog-Drive-Resource-Keys': '$id/$key',
          },
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw DriveException(
        errorMessage(response.statusCode, utf8.decode(response.bodyBytes)),
      );
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }
}

/// Throws unless [response] carries the file itself. Google answers with a web
/// page, often with status 200, when it refuses a public download.
void checkMediaResponse(http.BaseResponse response) {
  final type = response.headers['content-type'] ?? '';
  if (type.startsWith('text/html')) throw DriveException(notSharedMessage);
  if (response.statusCode != 200 && response.statusCode != 206) {
    throw DriveException(errorMessage(response.statusCode, ''));
  }
}

String errorMessage(int status, String body) {
  try {
    final error = (jsonDecode(body) as Map)['error'] as Map;
    return 'Google Drive: ${error['message']}';
  } catch (_) {
    return switch (status) {
      401 => 'Your Google sign-in expired. Sign in again.',
      403 =>
        'Google Drive refused access to this file, or it hit today\'s '
            'download limit.',
      404 => 'This file no longer exists, or it is not shared with you.',
      _ => 'Google Drive answered with an error ($status).',
    };
  }
}

/// Full size of the file behind a (possibly partial) response.
int? totalSize(http.BaseResponse response) {
  final range = response.headers['content-range'];
  if (range != null) return int.tryParse(range.split('/').last);
  return response.statusCode == 200 ? response.contentLength : null;
}

String? _fileName(String? disposition) {
  if (disposition == null) return null;
  final encoded = RegExp(
    r"filename\*=UTF-8''([^;]+)",
    caseSensitive: false,
  ).firstMatch(disposition);
  if (encoded != null) {
    try {
      return Uri.decodeComponent(encoded.group(1)!);
    } catch (_) {}
  }
  final raw = RegExp('filename="([^"]*)"').firstMatch(disposition)?.group(1);
  if (raw == null) return null;
  // Header bytes arrive as Latin-1 even when Google sent UTF-8.
  try {
    return utf8.decode(latin1.encode(raw));
  } catch (_) {
    return raw;
  }
}
