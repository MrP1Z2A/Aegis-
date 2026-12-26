import '../models.dart';
import 'drive_link.dart';

typedef PublicFolder = ({String? title, List<DriveItem> items});

/// Reads the page Google offers for embedding a shared folder in a website.
/// It needs no account, but it is a web page and not an official API, so this
/// relies on as little of its markup as possible.
PublicFolder parsePublicFolder(String html) {
  final items = <DriveItem>[];
  final seen = <String>{};
  for (final entry in html.split(RegExp('id="entry-')).skip(1)) {
    final href = RegExp('href="([^"]+)"').firstMatch(entry)?.group(1);
    final name = RegExp(r'flip-entry-title[^>]*>([^<]*)<')
        .firstMatch(entry)
        ?.group(1);
    if (href == null || name == null) continue;
    final link = DriveLink.parse(_unescape(href));
    if (link == null || !seen.add(link.id)) continue;
    // The icon's address ends in the file type: .../type/video/mp4
    final type = RegExp(r'/type/([\w.+-]+/[\w.+-]+)')
        .firstMatch(entry)
        ?.group(1);
    items.add(
      DriveItem(
        id: link.id,
        name: _unescape(name).trim(),
        mimeType: link.isFolder ? folderMime : type ?? '',
        resourceKey: link.resourceKey,
        viaAccount: false,
      ),
    );
  }
  final title = RegExp(r'<title[^>]*>([^<]*)</title>').firstMatch(html);
  final text = title == null ? '' : _unescape(title.group(1)!).trim();
  return (title: text.isEmpty ? null : text, items: items);
}

String _unescape(String text) => text.replaceAllMapped(
  RegExp(r'&(?:#(\d+)|#[xX]([0-9a-fA-F]+)|(\w+));'),
  (m) {
    if (m[1] != null) return String.fromCharCode(int.parse(m[1]!));
    if (m[2] != null) return String.fromCharCode(int.parse(m[2]!, radix: 16));
    return const {
          'amp': '&',
          'lt': '<',
          'gt': '>',
          'quot': '"',
          'apos': "'",
          'nbsp': ' ',
        }[m[3]] ??
        m[0]!;
  },
);
