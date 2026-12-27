import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models.dart';
import 'drive_link.dart';
import 'google_auth.dart';
import 'public_folder.dart';

class DriveException implements Exception {
  DriveException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Where the bytes of a file are, and the headers needed to read them.
typedef MediaSource = ({Uri url, Map<String, String> headers});

const notSharedMessage =
    'Google did not hand over this file. Either it is not shared with '
    '"Anyone with the link", or it hit today\'s download limit. Connect your '
    'Google account in the menu on Learn, or try again tomorrow.';

const quotaMessage =
    'This lesson was opened too often through its shared link, so Google has '
    'paused the link. That can last up to 24 hours.';

const folderNotSharedMessage =
    'Google did not show anything in this folder. Either it is empty, or it is '
    'not shared with "Anyone with the link". For a private folder, connect '
    'your Google account first.';

class DriveApi {
  DriveApi(this._auth, {http.Client? client})
    : _client = client ?? http.Client();

  final GoogleAuth _auth;
  final http.Client _client;

  static const _fields =
      'id,name,mimeType,size,resourceKey,'
      'shortcutDetails(targetId,targetMimeType,targetResourceKey)';

  /// Everything directly inside [folder]. Reads it with the account when
  /// [DriveItem.viaAccount] is set, and as a public folder otherwise.
  Future<List<DriveItem>> children(DriveItem folder) async {
    if (!folder.viaAccount) return (await _publicFolder(folder)).items;
    final items = <DriveItem>[];
    String? page;
    do {
      final json = await _get(
        '/drive/v3/files',
        {
          'q': "'${folder.id}' in parents and trashed = false",
          'fields': 'nextPageToken,files($_fields)',
          'pageSize': '1000',
          'supportsAllDrives': 'true',
          'includeItemsFromAllDrives': 'true',
          'pageToken': ?page,
        },
        resourceKey: (folder.id, folder.resourceKey),
      );
      items.addAll([
        for (final file in json['files'] as List? ?? const [])
          DriveItem.fromApi(file as Map<String, dynamic>),
      ]);
      page = json['nextPageToken'] as String?;
    } while (page != null);
    return items;
  }

  /// The folder a share link points at. Uses the account when signed in and
  /// falls back to public access, which needs no account.
  Future<DriveItem> resolveFolder(DriveLink link) async {
    if (_auth.isSignedIn) {
      try {
        final item = DriveItem.fromApi(
          await _get(
            '/drive/v3/files/${link.id}',
            {'fields': _fields, 'supportsAllDrives': 'true'},
            resourceKey: (link.id, link.resourceKey),
          ),
        );
        if (!item.isFolder) throw DriveException(_needFolder);
        return item;
      } on DriveException catch (e) {
        if (e.message == _needFolder) rethrow;
        // Not visible to this account, but it can still be public.
      }
    }
    if (!link.isFolder) throw DriveException(_needFolder);
    final folder = DriveItem(
      id: link.id,
      name: 'Course',
      mimeType: folderMime,
      resourceKey: link.resourceKey,
      viaAccount: false,
    );
    final page = await _publicFolder(folder);
    if (page.items.isEmpty) throw DriveException(folderNotSharedMessage);
    return folder.renamed(page.title ?? folder.name);
  }

  static const _needFolder =
      'That link opens a single file. Paste the link of the course folder.';

  Future<PublicFolder> _publicFolder(DriveItem folder) async {
    final response = await _client
        .get(
          Uri.https('drive.google.com', '/embeddedfolderview', {
            'id': folder.id,
            'resourcekey': ?folder.resourceKey,
          }),
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode == 429 || response.statusCode >= 500) {
      throw http.ClientException('Server busy (${response.statusCode})');
    }
    if (response.statusCode != 200) {
      throw DriveException(folderNotSharedMessage);
    }
    return parsePublicFolder(utf8.decode(response.bodyBytes));
  }

  /// Asks Google why a public file does not play. Null when it hands it over.
  Future<String?> whyRefused(MediaSource source) async {
    final response = await _client
        .send(http.Request('GET', source.url)..headers.addAll(source.headers))
        .timeout(const Duration(seconds: 30));
    final type = response.headers['content-type'] ?? '';
    if (response.statusCode < 300 && !type.startsWith('text/html')) {
      // Stop here instead of downloading the whole file.
      await response.stream.listen(null).cancel();
      return null;
    }
    final body = await response.stream.bytesToString().timeout(
      const Duration(seconds: 30),
    );
    if (body.contains('Quota exceeded')) return quotaMessage;
    return type.startsWith('text/html')
        ? notSharedMessage
        : errorMessage(response.statusCode, body);
  }

  /// Uses your account whenever there is one: shared links have a daily limit.
  Future<MediaSource> source(DriveItem item, {Duration? validFor}) async {
    if (!item.viaAccount && !_auth.isSignedIn) {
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
