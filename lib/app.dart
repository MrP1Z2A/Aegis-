import 'package:flutter/material.dart';

import 'services/drive_api.dart';
import 'services/google_auth.dart';
import 'services/library.dart';
import 'study/store.dart';
import 'ui/home_screen.dart';

/// Everything the screens work with.
class Services {
  const Services({
    required this.auth,
    required this.api,
    required this.library,
    required this.store,
  });

  final GoogleAuth auth;
  final DriveApi api;
  final Library library;
  final StudyStore store;
}

class AegisApp extends StatelessWidget {
  const AegisApp({super.key, required this.services});

  final Services services;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Aegis',
    debugShowCheckedModeBanner: false,
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    home: HomeScreen(services: services),
  );

  static ThemeData _theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0E7C7B),
      brightness: brightness,
      surface: dark ? const Color(0xFF111615) : const Color(0xFFF8F7F3),
    );
    return ThemeData(
      colorScheme: scheme,
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: scheme.surfaceContainer,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        width: 420,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        linearTrackColor: scheme.surfaceContainerHighest,
      ),
    );
  }
}
