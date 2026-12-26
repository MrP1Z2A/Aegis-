/// The id inside a Google Drive share link.
class DriveLink {
  const DriveLink(this.id, {this.resourceKey, this.isFolder = false});

  final String id;
  final String? resourceKey;
  final bool isFolder;

  static final _id = RegExp(r'^[A-Za-z0-9_-]{15,}$');

  /// Reads the usual link shapes (`/file/d/ID/view`, `/folders/ID`,
  /// `open?id=ID`, `uc?id=ID`). Returns null when [text] is not a Drive link.
  static DriveLink? parse(String text) {
    // Sharing from the Drive app can put a title around the link.
    final match = RegExp(r'(https?://)?[\w.-]*\bgoogle(usercontent)?\.com/\S+')
        .firstMatch(text);
    if (match == null) return null;
    var url = match.group(0)!;
    if (!url.startsWith('http')) url = 'https://$url';
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !const {
          'drive.google.com',
          'docs.google.com',
          'drive.usercontent.google.com',
        }.contains(uri.host)) {
      return null;
    }

    final segments = uri.pathSegments;
    String? after(String name) {
      final i = segments.indexOf(name);
      return i >= 0 && i + 1 < segments.length ? segments[i + 1] : null;
    }

    final folder = after('folders');
    final id = folder ?? after('d') ?? uri.queryParameters['id'];
    if (id == null || !_id.hasMatch(id)) return null;
    return DriveLink(
      id,
      resourceKey: uri.queryParameters['resourcekey'],
      isFolder: folder != null,
    );
  }
}
