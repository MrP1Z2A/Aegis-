@Tags(['live'])
library;

import 'package:aegis/services/drive_api.dart';
import 'package:aegis/services/drive_link.dart';
import 'package:aegis/services/google_auth.dart';
import 'package:flutter_test/flutter_test.dart';

/// Reads a real public folder, the one the open-source tool gdown publishes
/// for its own tests. Shows when Google changes the page. Run it with
/// `flutter test --run-skipped --tags live`.
void main() {
  test('Google still shows public folders', () async {
    final api = DriveApi(GoogleAuth());
    final folder = await api.resolveFolder(
      DriveLink.parse(
        'https://drive.google.com/drive/folders/'
        '15uNXeRBIhVvZJIhL4yTw4IsStMhUaaxl',
      )!,
    );
    final items = await api.children(folder);
    // ignore: avoid_print
    print('${folder.name}: ${items.map((i) => '${i.name} (${i.mimeType})')}');
    expect(items, isNotEmpty);
    expect(items.every((i) => i.mimeType.isNotEmpty), isTrue);
  });
}
