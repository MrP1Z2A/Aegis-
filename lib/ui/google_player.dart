import 'dart:collection';
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models.dart';

/// Shows a shared file with Google's own web viewer. It needs no account, and
/// it keeps working when Google has paused downloads of the file.
class GooglePlayer extends StatefulWidget {
  const GooglePlayer({
    super.key,
    required this.item,
    this.start = Duration.zero,
    this.onPosition,
    this.controls,
    this.page,
  });

  final DriveItem item;
  final Duration start;
  final void Function(Duration position, Duration length)? onPosition;
  final GooglePlayerControls? controls;

  /// Another page to show instead of Google's, for checks.
  final Uri? page;

  /// Whether this device has a web view. Windows 10 can lack it.
  static Future<bool> get available => _available ??= _check();
  static Future<bool>? _available;
  static WebViewEnvironment? _environment;

  static Future<bool> _check() async {
    if (Platform.isAndroid) return true;
    if (!Platform.isWindows) return false;
    try {
      if (await WebViewEnvironment.getAvailableVersion() == null) return false;
      final support = await getApplicationSupportDirectory();
      _environment = await WebViewEnvironment.create(
        settings: WebViewEnvironmentSettings(
          userDataFolder: p.join(support.path, 'web'),
          // On Windows, scripts reach only frames in the page's own process,
          // and Google's video is in a frame from another of its sites. The
          // view stays on Google's pages; see [_GooglePlayerState._navigate].
          additionalBrowserArguments:
              '--disable-site-isolation-trials '
              '--disable-features=IsolateOrigins,site-per-process',
        ),
      );
      return true;
    } catch (e) {
      debugPrint('No web view: $e');
      return false;
    }
  }

  static Uri pageOf(DriveItem item) => Uri.https(
    'drive.google.com',
    '/file/d/${item.id}/preview',
    {'resourcekey': ?item.resourceKey},
  );

  @override
  State<GooglePlayer> createState() => _GooglePlayerState();
}

/// Sends commands to the player while it is on screen.
class GooglePlayerControls {
  InAppWebViewController? _web;

  void seek(Duration to) => _send('seek', to.inMilliseconds / 1000);
  void pause() => _send('pause', 0);

  void _send(String command, num value) => unawaited(
    _web
            ?.evaluateJavascript(
              source:
                  "window.aegisSend && window.aegisSend('$command', $value)",
            )
            .catchError((_) => null) ??
        Future.value(),
  );
}

/// Runs in every frame, because Google keeps the video in a frame of its own.
/// That frame reports to the page, and the page reports to the app.
const googlePlayerScript = r'''
(() => {
  if (window.aegisReady) return;
  window.aegisReady = true;
  // Google's audio player is not part of the page, so remember what plays.
  let playing = null;
  const play = HTMLMediaElement.prototype.play;
  HTMLMediaElement.prototype.play = function () {
    playing = this;
    return play.apply(this, arguments);
  };
  const media = () => playing || document.querySelector('video, audio');
  const obey = (command, value) => {
    const m = media();
    if (!m) return;
    if (command === 'seek') { m.currentTime = value; m.play(); }
    if (command === 'pause') m.pause();
  };
  const tell = (frames, message) => {
    for (let i = 0; i < frames.length; i++) {
      frames[i].postMessage(message, '*');
      tell(frames[i].frames, message);
    }
  };
  const isTop = window === window.top;
  if (isTop) {
    window.aegisSend = (command, value) => {
      obey(command, value);
      tell(window.frames, {aegis: command, value: value});
    };
  }
  window.addEventListener('message', (e) => {
    const m = e.data;
    if (!m || !m.aegis) return;
    if (!isTop) return obey(m.aegis, m.value);
    const app = window.flutter_inappwebview;
    if (m.aegis === 'at' && app && app.callHandler) {
      app.callHandler('at', m.position, m.length);
    }
  });
  setInterval(() => {
    const m = media();
    if (!m || !(m.duration > 0) || !isFinite(m.duration)) return;
    window.top.postMessage(
      {aegis: 'at', position: m.currentTime, length: m.duration}, '*');
  }, 1000);
})();
''';

class _GooglePlayerState extends State<GooglePlayer> {
  late final _page = WebUri.uri(
    widget.page ?? GooglePlayer.pageOf(widget.item),
  );
  bool _started = false;

  void _report(List<dynamic> args) {
    if (!mounted || args.length < 2) return;
    Duration time(Object? s) =>
        Duration(milliseconds: ((s as num) * 1000).round());
    final position = time(args[0]), length = time(args[1]);
    if (!_started) {
      // Google starts at the beginning. Move on once you have pressed play.
      if (position <= Duration.zero) return;
      _started = true;
      if (widget.start > position) {
        widget.controls?.seek(widget.start);
        return;
      }
    }
    widget.onPosition?.call(position, length);
  }

  /// Links that lead away from Google open in the browser instead.
  Future<NavigationActionPolicy> _navigate(
    InAppWebViewController web,
    NavigationAction action,
  ) async {
    final url = action.request.url;
    if (!action.isForMainFrame || url == null || '$url' == '$_page') {
      return NavigationActionPolicy.ALLOW;
    }
    if (url.host == 'google.com' || url.host.endsWith('.google.com')) {
      return NavigationActionPolicy.ALLOW;
    }
    await _openOutside(url);
    return NavigationActionPolicy.CANCEL;
  }

  Future<void> _openOutside(Uri? url) => launchUrl(
    url != null && url.isScheme('https') ? url : widget.item.webUrl,
    mode: LaunchMode.externalApplication,
  );

  @override
  void dispose() {
    widget.controls?._web = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InAppWebView(
    webViewEnvironment: GooglePlayer._environment,
    initialUrlRequest: URLRequest(url: _page),
    initialUserScripts: UnmodifiableListView([
      UserScript(
        source: googlePlayerScript,
        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        forMainFrameOnly: false,
      ),
    ]),
    initialSettings: InAppWebViewSettings(
      useShouldOverrideUrlLoading: true,
      supportMultipleWindows: true,
      javaScriptCanOpenWindowsAutomatically: true,
      iframeAllow: 'autoplay; fullscreen',
      iframeAllowFullscreen: true,
    ),
    // Scrolling and zooming a document belong to the page.
    gestureRecognizers: {
      Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
    },
    onWebViewCreated: (web) {
      widget.controls?._web = web;
      web.addJavaScriptHandler(
        handlerName: 'at',
        callback: (args) {
          _report(args);
          return null;
        },
      );
    },
    shouldOverrideUrlLoading: _navigate,
    // Google's "open in a new window" button, and links in documents.
    onCreateWindow: (_, action) async {
      await _openOutside(action.request.url);
      return false;
    },
  );
}
