import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

class AuthException implements Exception {
  AuthException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Signs in to Google in the system browser (OAuth with PKCE and a loopback
/// redirect) and keeps the access token fresh. Access is read-only.
class GoogleAuth extends ChangeNotifier {
  static const _scope = 'https://www.googleapis.com/auth/drive.readonly';
  static const _builtInId = String.fromEnvironment('GOOGLE_CLIENT_ID');
  static const _builtInSecret = String.fromEnvironment('GOOGLE_CLIENT_SECRET');
  static final _tokenUrl = Uri.https('oauth2.googleapis.com', '/token');

  final _storage = const FlutterSecureStorage(
    // The other keychain needs a paid Apple developer signature.
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );

  String _clientId = _builtInId;
  String _clientSecret = _builtInSecret;
  String? _refreshToken;
  String? _accessToken;
  DateTime _expiry = DateTime.fromMillisecondsSinceEpoch(0);
  Future<String>? _refreshing;
  Completer<String>? _waiting;

  bool get isConfigured => _clientId.isNotEmpty;
  bool get isSignedIn => _refreshToken != null;
  bool get isSigningIn => _waiting != null;

  Future<void> load() async {
    try {
      // One by one: the Mac keychain cannot return several values at once.
      final id = await _storage.read(key: 'client_id');
      if (id != null) {
        _clientSecret = await _storage.read(key: 'client_secret') ?? '';
        _clientId = id;
      }
      _refreshToken = await _storage.read(key: 'refresh_token');
    } catch (e) {
      // Unreadable storage (e.g. restored from a backup): start signed out.
      debugPrint('Could not read saved sign-in: $e');
    }
    notifyListeners();
  }

  /// Reads the client id and secret out of the JSON file that Google Cloud
  /// offers for download. Returns null when it is something else.
  static ({String id, String secret})? parseClientJson(String text) {
    try {
      final json = jsonDecode(text) as Map<String, dynamic>;
      final client = json['installed'] as Map<String, dynamic>;
      return (
        id: client['client_id'] as String,
        secret: client['client_secret'] as String? ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> saveClient(String id, String secret) async {
    await _storage.write(key: 'client_id', value: id);
    await _storage.write(key: 'client_secret', value: secret);
    _clientId = id;
    _clientSecret = secret;
    notifyListeners();
  }

  /// Forgets the client so that another one can be entered.
  Future<void> clearClient() async {
    await signOut();
    await _storage.delete(key: 'client_id');
    await _storage.delete(key: 'client_secret');
    _clientId = _builtInId;
    _clientSecret = _builtInSecret;
    notifyListeners();
  }

  Future<void> signIn() async {
    if (_waiting != null) return;
    final code = _waiting = Completer<String>();
    // A cancel that lands before the await below must not be "unhandled".
    code.future.ignore();
    notifyListeners();
    HttpServer? server;
    try {
      final verifier = _random();
      final state = _random();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final redirect = 'http://127.0.0.1:${server.port}';
      server.listen((request) => _onRedirect(request, state, code));

      final opened = await launchUrl(
        Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
          'client_id': _clientId,
          'redirect_uri': redirect,
          'response_type': 'code',
          'scope': _scope,
          'state': state,
          'code_challenge': base64UrlEncode(
            sha256.convert(ascii.encode(verifier)).bytes,
          ).replaceAll('=', ''),
          'code_challenge_method': 'S256',
          'access_type': 'offline',
          'prompt': 'consent',
        }),
        mode: LaunchMode.externalApplication,
      );
      if (!opened) throw AuthException('Could not open your browser.');

      final json = await _token({
        'grant_type': 'authorization_code',
        'code': await code.future.timeout(
          const Duration(minutes: 5),
          onTimeout: () => throw AuthException('Sign-in timed out.'),
        ),
        'code_verifier': verifier,
        'redirect_uri': redirect,
      });
      if (!'${json['scope']}'.contains(_scope)) {
        throw AuthException(
          'Aegis needs the Google Drive box ticked on the Google page. '
          'Please sign in again and tick it.',
        );
      }
      final refresh = json['refresh_token'] as String;
      await _storage.write(key: 'refresh_token', value: refresh);
      _refreshToken = refresh;
    } finally {
      _waiting = null;
      // Let the "you can go back" page finish sending first.
      unawaited(server?.close());
      notifyListeners();
    }
  }

  void cancelSignIn() {
    final waiting = _waiting;
    if (waiting != null && !waiting.isCompleted) {
      waiting.completeError(AuthException('Sign-in cancelled.'));
    }
  }

  Future<void> _onRedirect(
    HttpRequest request,
    String state,
    Completer<String> code,
  ) async {
    final query = request.uri.queryParameters;
    final ours = query['state'] == state;
    final ok = ours && query['code'] != null;
    request.response
      ..statusCode = ours ? 200 : 404
      ..headers.contentType = ContentType.html
      ..write(
        '<!doctype html><meta name="viewport" content="width=device-width">'
        '<body style="font:18px system-ui;text-align:center;padding:20vh 1em">'
        '${ok ? 'Signed in. You can go back to Aegis now.' : 'Sign-in did not finish. Go back to Aegis and try again.'}',
      );
    await request.response.close();
    if (!ours || code.isCompleted) return;
    if (ok) {
      code.complete(query['code']!);
    } else {
      code.completeError(AuthException('Google sign-in was not allowed.'));
    }
  }

  Future<void> signOut() async {
    final token = _refreshToken;
    await _forget();
    if (token != null) {
      try {
        await http
            .post(
              Uri.https('oauth2.googleapis.com', '/revoke'),
              body: {'token': token},
            )
            .timeout(const Duration(seconds: 10));
      } catch (_) {
        // Offline: the token is gone from this device either way.
      }
    }
  }

  Future<void> _forget() async {
    _refreshToken = null;
    _accessToken = null;
    _expiry = DateTime.fromMillisecondsSinceEpoch(0);
    await _storage.delete(key: 'refresh_token');
    notifyListeners();
  }

  /// An access token that stays valid for at least [validFor].
  Future<String> accessToken({
    Duration validFor = const Duration(minutes: 2),
  }) async {
    final token = _accessToken;
    if (token != null && DateTime.now().add(validFor).isBefore(_expiry)) {
      return token;
    }
    return _refreshing ??= _refresh().whenComplete(() => _refreshing = null);
  }

  Future<String> _refresh() async {
    final refresh = _refreshToken;
    if (refresh == null) throw AuthException('Sign in to Google Drive first.');
    final json = await _token({
      'grant_type': 'refresh_token',
      'refresh_token': refresh,
    });
    return json['access_token'] as String;
  }

  Future<Map<String, dynamic>> _token(Map<String, String> body) async {
    final response = await http
        .post(
          _tokenUrl,
          body: {
            'client_id': _clientId,
            if (_clientSecret.isNotEmpty) 'client_secret': _clientSecret,
            ...body,
          },
        )
        .timeout(const Duration(seconds: 30));
    Map<String, dynamic> json;
    try {
      json = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw AuthException('Google sign-in failed (${response.statusCode}).');
    }
    if (response.statusCode != 200) {
      if (json['error'] == 'invalid_grant') {
        await _forget();
        throw AuthException('Your Google sign-in expired. Sign in again.');
      }
      throw AuthException(
        'Google sign-in failed: '
        '${json['error_description'] ?? json['error']}',
      );
    }
    _accessToken = json['access_token'] as String;
    _expiry = DateTime.now().add(
      Duration(seconds: json['expires_in'] as int? ?? 3600),
    );
    return json;
  }

  static String _random() {
    final random = Random.secure();
    return base64UrlEncode(List.generate(48, (_) => random.nextInt(256)))
        .replaceAll('=', '');
  }
}
