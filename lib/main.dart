import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'services/drive_api.dart';
import 'services/google_auth.dart';
import 'services/library.dart';
import 'study/store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  final auth = GoogleAuth();
  final api = DriveApi(auth);
  final support = await getApplicationSupportDirectory();
  await support.create(recursive: true);
  // `Downloads\Aegis` on Windows; the app's own storage on Android, which needs
  // no permission.
  final videoDir = Platform.isAndroid
      ? p.join((await getExternalStorageDirectory() ?? support).path, 'videos')
      : p.join((await getDownloadsDirectory() ?? support).path, 'Aegis');
  final library = Library(
    videoDir: Directory(videoDir),
    index: File(p.join(support.path, 'library.json')),
    source: api.source,
  );
  final store = StudyStore(File(p.join(support.path, 'study.json')));
  await Future.wait([auth.load(), library.load(), store.load()]);

  runApp(
    AegisApp(
      services: Services(auth: auth, api: api, library: library, store: store),
    ),
  );
}
