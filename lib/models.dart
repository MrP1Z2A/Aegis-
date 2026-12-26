import 'package:path/path.dart' as p;

const folderMime = 'application/vnd.google-apps.folder';
const shortcutMime = 'application/vnd.google-apps.shortcut';

const _videoExtensions = {
  '.mp4', '.mkv', '.avi', '.mov', '.webm', '.m4v', '.wmv', '.flv', '.ts', //
  '.m2ts', '.mpg', '.mpeg', '.3gp', '.ogv',
};

const _audioExtensions = {
  '.mp3', '.m4a', '.aac', '.wav', '.flac', '.ogg', '.opus', '.wma', //
};

const _imageExtensions = {'.jpg', '.jpeg', '.png', '.gif', '.webp', '.bmp'};

/// A file or folder in Google Drive.
class DriveItem {
  const DriveItem({
    required this.id,
    required this.name,
    required this.mimeType,
    this.size,
    this.resourceKey,
    this.viaAccount = true,
  });

  final String id;
  final String name;
  final String mimeType;
  final int? size;

  /// Extra key that some older "anyone with the link" files need.
  final String? resourceKey;

  /// True when the file is read with the signed-in account, false when it is
  /// a public link that needs no account.
  final bool viaAccount;

  bool get isFolder => mimeType == folderMime;

  /// What Drive says about the type wins; the name only helps when Drive does
  /// not know. A script called "study.ts" is not a video.
  bool _is(String type, Set<String> extensions) =>
      mimeType.startsWith(type) ||
      (const {'', 'application/octet-stream'}.contains(mimeType) &&
          extensions.contains(p.extension(name).toLowerCase()));

  bool get isVideo => _is('video/', _videoExtensions);
  bool get isAudio => _is('audio/', _audioExtensions);

  /// Something that plays.
  bool get isMedia => isVideo || isAudio;
  bool get isPdf => _is('application/pdf', const {'.pdf'});
  bool get isImage => _is('image/', _imageExtensions);

  /// Something to study, which counts towards progress. Everything else is
  /// extra material.
  bool get isLesson => isMedia || isPdf;

  /// The page of this file on the Google Drive site.
  Uri get webUrl => Uri.https('drive.google.com', '/open', {
    'id': id,
    'resourcekey': ?resourceKey,
  });

  /// Builds an item from a Drive API v3 `files` resource. Shortcuts resolve to
  /// the thing they point at.
  factory DriveItem.fromApi(Map<String, dynamic> json) {
    final target = json['shortcutDetails'] as Map<String, dynamic>?;
    return DriveItem(
      id: (target?['targetId'] ?? json['id']) as String,
      name: json['name'] as String? ?? 'Untitled',
      mimeType: (target?['targetMimeType'] ?? json['mimeType'] ?? '') as String,
      size: int.tryParse('${json['size']}'),
      resourceKey:
          (target?['targetResourceKey'] ?? json['resourceKey']) as String?,
    );
  }

  DriveItem renamed(String name) => DriveItem(
    id: id,
    name: name,
    mimeType: mimeType,
    size: size,
    resourceKey: resourceKey,
    viaAccount: viaAccount,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'mimeType': mimeType,
    'size': size,
    'resourceKey': resourceKey,
    'viaAccount': viaAccount,
  };

  factory DriveItem.fromJson(Map<String, dynamic> json) => DriveItem(
    id: json['id'] as String,
    name: json['name'] as String,
    mimeType: json['mimeType'] as String,
    size: json['size'] as int?,
    resourceKey: json['resourceKey'] as String?,
    viaAccount: json['viaAccount'] as bool? ?? true,
  );
}

String formatBytes(int? bytes) {
  if (bytes == null) return '';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(unit < 2 ? 0 : 1)} ${units[unit]}';
}

/// Turns a Drive file name into one that is safe on every system.
String safeFileName(String name) {
  var safe = name
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
      .replaceAll(RegExp(r'[. ]+$'), '')
      .trimLeft();
  final stem = safe.split('.').first.trim().toUpperCase();
  if (RegExp(r'^(CON|PRN|AUX|NUL|COM\d|LPT\d)$').hasMatch(stem)) {
    safe = '_$safe';
  }
  if (safe.isEmpty) safe = 'file';
  // Android limits names to 255 bytes, and one character can take 4 of them.
  final ext = p.extension(safe);
  final base = p.basenameWithoutExtension(safe);
  if (base.runes.length > 55) {
    safe =
        '${String.fromCharCodes(base.runes.take(55)).trim()}'
        '${ext.length <= 8 ? ext : ''}';
  }
  return safe;
}
