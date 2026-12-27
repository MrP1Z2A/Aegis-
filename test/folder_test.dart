import 'package:aegis/models.dart';
import 'package:aegis/services/drive_api.dart';
import 'package:aegis/services/drive_link.dart';
import 'package:aegis/services/google_auth.dart';
import 'package:aegis/services/public_folder.dart';
import 'package:aegis/study/scanner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const page = '''
<html><head><title>My &amp; Course</title></head><body><div class="flip-list">
<div class="flip-entry" id="entry-AAAAAAAAAAAAAAAAAAAA1" tabindex="0" role="link"><div class="flip-entry-info"><a href="https://drive.google.com/file/d/AAAAAAAAAAAAAAAAAAAA1/view?usp=drive_web&amp;resourcekey=0-k" target="_blank"><div class="flip-entry-list-icon"><img src="https://drive-thirdparty.googleusercontent.com/16/type/video/mp4" alt="Video"/></div><div class="flip-entry-title">Tom&#39;s lesson.mp4</div></a></div></div>
<div class="flip-entry" id="entry-BBBBBBBBBBBBBBBBBBBB2" tabindex="0" role="link"><div class="flip-entry-info"><a href="https://drive.google.com/drive/folders/BBBBBBBBBBBBBBBBBBBB2" target="_blank"><div class="flip-entry-list-icon"><img src="x"/></div><div class="flip-entry-title">Level 1</div></a></div></div>
</div></body></html>''';

DriveItem dir(String id) =>
    DriveItem(id: id, name: id, mimeType: folderMime, viaAccount: false);

void main() {
  test('reads a public folder page', () {
    final result = parsePublicFolder(page);
    expect(result.title, 'My & Course');
    final [video, folder] = result.items;
    expect(video.name, "Tom's lesson.mp4");
    expect(video.isVideo, isTrue);
    expect(video.mimeType, 'video/mp4');
    expect(video.resourceKey, '0-k');
    expect(video.viaAccount, isFalse);
    expect(folder.isFolder, isTrue);
  });

  test('a public folder opens without an account', () async {
    final api = DriveApi(
      GoogleAuth(),
      client: MockClient((r) async => http.Response(page, 200)),
    );
    final link = DriveLink.parse(
      'https://drive.google.com/drive/folders/CCCCCCCCCCCCCCCCCCCC3',
    )!;
    final folder = await api.resolveFolder(link);
    expect(folder.name, 'My & Course');
    expect(folder.viaAccount, isFalse);
    expect(await api.children(folder), hasLength(2));
  });

  test('a private folder explains itself', () async {
    final api = DriveApi(
      GoogleAuth(),
      client: MockClient((r) async => http.Response('<html>Sign in', 200)),
    );
    final link = DriveLink.parse(
      'https://drive.google.com/drive/folders/CCCCCCCCCCCCCCCCCCCC3',
    )!;
    expect(
      api.resolveFolder(link),
      throwsA(
        isA<DriveException>().having(
          (e) => e.message,
          'message',
          contains('Anyone with the link'),
        ),
      ),
    );
  });

  test(
    'scans everything, survives loops, hiccups and locked folders',
    () async {
      var hiccups = 2, running = 0, most = 0;
      final scanner = Scanner((folder) async {
        most = most > ++running ? most : running;
        await Future<void>.delayed(const Duration(milliseconds: 1));
        running--;
        if (folder.id == 'root') {
          return [for (var i = 0; i < 30; i++) dir('f$i'), dir('locked')];
        }
        if (folder.id == 'locked') throw DriveException('no');
        if (folder.id == 'f3' && hiccups-- > 0) throw http.ClientException('x');
        return [
          DriveItem(id: 'v${folder.id}', name: 'v.mp4', mimeType: ''),
          dir('root'),
        ];
      }, retryDelay: Duration.zero);
      final result = await scanner.scan(dir('root'));
      expect(result.unread, ['locked']);
      expect(result.root.folders, hasLength(31));
      expect(result.root.folders[3].files, hasLength(1));
      expect(most, 4);
    },
  );

  test('says why a shared video does not play', () async {
    final source = (url: Uri.https('example.com'), headers: <String, String>{});
    Future<String?> ask(String body, String type) => DriveApi(
      GoogleAuth(),
      client: MockClient(
        (_) async => http.Response(body, 200, headers: {'content-type': type}),
      ),
    ).whyRefused(source);
    expect(
      await ask('<title>Google Drive - Quota exceeded</title>', 'text/html'),
      quotaMessage,
    );
    expect(await ask('<title>Sign in</title>', 'text/html'), notSharedMessage);
    expect(await ask('data', 'video/mp4'), isNull);
  });
}
