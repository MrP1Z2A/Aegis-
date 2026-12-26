import 'package:aegis/models.dart';
import 'package:aegis/services/drive_link.dart';
import 'package:aegis/services/google_auth.dart';
import 'package:flutter_test/flutter_test.dart';

const id = '1AbCdEfGhIjKlMnOpQrStUvWxYz012345';

void main() {
  test('reads every common link shape', () {
    for (final url in [
      'https://drive.google.com/file/d/$id/view?usp=sharing',
      'drive.google.com/file/d/$id',
      'https://drive.google.com/open?id=$id',
      'https://drive.google.com/uc?export=download&id=$id',
      'https://drive.usercontent.google.com/download?id=$id&export=download',
      'https://drive.google.com/a/example.com/file/d/$id/edit',
      'Holiday.mp4\nhttps://drive.google.com/file/d/$id/view',
    ]) {
      expect(DriveLink.parse(url)?.id, id, reason: url);
    }
  });

  test('recognises folders and resource keys', () {
    final folder = DriveLink.parse(
      'https://drive.google.com/drive/u/0/folders/$id?resourcekey=0-abc',
    )!;
    expect(folder.isFolder, isTrue);
    expect(folder.resourceKey, '0-abc');
  });

  test('rejects other addresses', () {
    for (final text in [
      '',
      'hello',
      'https://example.com/file/d/$id/view',
      'https://drive.google.com.evil.com/file/d/$id/view',
      'https://drive.google.com/drive/my-drive',
    ]) {
      expect(DriveLink.parse(text), isNull, reason: text);
    }
  });

  test('file names are safe', () {
    expect(safeFileName('a/b\\c:d?.mp4'), 'a_b_c_d_.mp4');
    expect(safeFileName('../../x.mp4'), '.._.._x.mp4');
    expect(safeFileName('con.mp4'), '_con.mp4');
    expect(safeFileName('...'), 'video');
    expect(safeFileName('${'စ' * 300}.mkv'), '${'စ' * 55}.mkv');
  });

  test('shortcuts resolve to their target', () {
    final item = DriveItem.fromApi({
      'id': 'shortcut',
      'name': 'Film',
      'mimeType': shortcutMime,
      'shortcutDetails': {'targetId': 'real', 'targetMimeType': 'video/mp4'},
    });
    expect((item.id, item.isVideo), ('real', true));
  });

  test('reads a downloaded desktop client file only', () {
    expect(
      GoogleAuth.parseClientJson(
        '{"installed":{"client_id":"a","client_secret":"b"}}',
      ),
      (id: 'a', secret: 'b'),
    );
    expect(GoogleAuth.parseClientJson('{"web":{"client_id":"a"}}'), isNull);
  });
}
