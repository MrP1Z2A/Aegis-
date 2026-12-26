import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'services/drive_api.dart';
import 'services/google_auth.dart';
import 'services/library.dart';
import 'ui/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  final auth = GoogleAuth();
  final api = DriveApi(auth);
  final support = await getApplicationSupportDirectory();
  final library = Library(
    videoDir: await _videoDir(support),
    index: File(p.join(support.path, 'library.json')),
    source: api.source,
  );
  await auth.load();
  await library.load();

  runApp(AegisApp(auth: auth, api: api, library: library));
}

/// `Downloads\Aegis` on Windows; the app's own storage on Android, which needs
/// no permission.
Future<Directory> _videoDir(Directory support) async {
  final base = Platform.isAndroid
      ? await getExternalStorageDirectory()
      : await getDownloadsDirectory();
  return Directory(
    p.join((base ?? support).path, Platform.isAndroid ? 'videos' : 'Aegis'),
  );
}

class AegisApp extends StatelessWidget {
  const AegisApp({
    super.key,
    required this.auth,
    required this.api,
    required this.library,
  });

  final GoogleAuth auth;
  final DriveApi api;
  final Library library;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness brightness) => ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF0E7C7B),
        brightness: brightness,
      ),
    );
    return MaterialApp(
      title: 'Aegis',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: HomeScreen(auth: auth, api: api, library: library),
    );
  }
}
