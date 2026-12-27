import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../models.dart';
import '../services/drive_api.dart';
import '../services/library.dart';
import 'common.dart';
import 'google_player.dart';
import 'sign_in_screen.dart';

/// Lets the rest of the lesson screen talk to the video. Everything is null
/// while there is no video.
class VideoHandle {
  Duration Function()? position;
  void Function(Duration)? seek;
  VoidCallback? pause;
  void Function(BuildContext)? options;
}

/// Plays the copy on this device, or streams from Drive when there is none.
class VideoView extends StatefulWidget {
  const VideoView({
    super.key,
    required this.services,
    required this.item,
    required this.handle,
    required this.onEnded,
    this.at,
  });

  final Services services;
  final DriveItem item;
  final VideoHandle handle;
  final VoidCallback onEnded;

  /// Where to start instead of where you stopped.
  final Duration? at;

  @override
  State<VideoView> createState() => _VideoViewState();
}

class _VideoViewState extends State<VideoView> {
  final _player = Player();
  late final _video = VideoController(_player);
  final _subscriptions = <StreamSubscription<void>>[];
  Timer? _saver;
  String? _error;
  MediaSource? _source;
  late Duration _position = widget.at ?? _library.positionOf(widget.item.id);
  Library get _library => widget.services.library;
  Duration _reopenedAt = Duration.zero;

  /// Set while Google's web player shows the lesson.
  GooglePlayerControls? _web;
  Duration _webLength = Duration.zero;
  bool _webEnded = false;
  bool _local = false;

  @override
  void initState() {
    super.initState();
    widget.handle
      ..position = (() => _position)
      ..seek = _seek
      ..pause = _pause
      ..options = _pickOptions;
    _subscriptions.addAll([
      _player.stream.position.listen((p) {
        // Zero is also reported while a file is still opening.
        if (p <= Duration.zero) return;
        _position = p;
        // It plays after all, so what was reported before did not matter.
        if (_error != null && mounted) setState(() => _error = null);
      }),
      _player.stream.completed.listen((done) {
        if (done) _onCompleted();
      }),
      _player.stream.error.listen((message) {
        // Many reported errors are harmless; only one that leaves nothing
        // playing matters.
        if (_player.state.duration == Duration.zero && mounted) {
          setState(() => _error = 'This lesson could not be opened.\n$message');
          _explain();
        }
      }),
    ]);
    _saver = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_player.state.playing || _web != null) _savePosition();
    });
    _open();
  }

  Future<void> _open() async {
    if (mounted) {
      setState(() {
        _error = null;
        _web = null;
      });
    }
    try {
      final download = _library.find(widget.item.id);
      _local = download?.status == DownloadStatus.done;
      // Without an account, Google's own player is the reliable way to stream:
      // it does not count as a download.
      if (!_local &&
          !widget.item.viaAccount &&
          !widget.services.auth.isSignedIn &&
          await GooglePlayer.available) {
        if (mounted) setState(() => _web = GooglePlayerControls());
        return;
      }
      final Media media;
      if (_local) {
        media = Media(_library.fileOf(download!).path, start: _position);
      } else {
        // Google's tokens last an hour, so start with as much of it as we can.
        final source = await widget.services.api.source(
          widget.item,
          validFor: const Duration(minutes: 55),
        );
        _source = source;
        media = Media(
          '${source.url}',
          httpHeaders: source.headers,
          start: _position,
        );
      }
      if (!mounted) return;
      await _player.open(media);
      if (mounted) await _player.setRate(widget.services.store.speed);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  /// The player only sees that something is not a video. Google's answer says
  /// why.
  Future<void> _explain() async {
    final source = _source;
    if (_local || source == null) return;
    _source = null;
    try {
      final reason = await widget.services.api.whyRefused(source);
      if (reason != null && mounted && _error != null) {
        setState(() => _error = reason);
      }
    } catch (e) {
      if (mounted && _error != null) setState(() => _error = friendlyError(e));
    }
  }

  Future<void> _signIn() async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => SignInScreen(auth: widget.services.auth),
      ),
    );
    if (mounted && widget.services.auth.isSignedIn) _open();
  }

  void _onCompleted() {
    final length = _player.state.duration;
    final early = length - _position > const Duration(seconds: 15);
    // A stream that ends early lost its connection or its token: carry on from
    // the same spot, unless that just happened there.
    if (!_local &&
        early &&
        (_position - _reopenedAt).abs() > const Duration(seconds: 5)) {
      _reopenedAt = _position;
      _open();
      return;
    }
    _savePosition();
    // The same end is also reported when a broken file stops at once.
    if (length > Duration.zero && !early) widget.onEnded();
  }

  void _onWebPosition(Duration position, Duration length) {
    _position = position;
    _webLength = length;
    if (!_webEnded && length - position < const Duration(seconds: 3)) {
      _webEnded = true;
      _savePosition();
      widget.onEnded();
    }
  }

  void _pause() => _web == null ? _player.pause() : _web!.pause();

  void _seek(Duration to) {
    if (_web case final web?) return web.seek(to);
    _player.seek(to);
    _player.play();
  }

  void _savePosition() => _library.savePosition(
    widget.item.id,
    _position,
    _web == null ? _player.state.duration : _webLength,
  );

  @override
  void dispose() {
    widget.handle
      ..position = null
      ..seek = null
      ..pause = null
      ..options = null;
    _saver?.cancel();
    _savePosition();
    for (final s in _subscriptions) {
      s.cancel();
    }
    _player.dispose();
    super.dispose();
  }

  Future<void> _pickOptions(BuildContext context) async {
    if (_web != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Speed and subtitles are in the player itself. Download the lesson '
            'for more options.',
          ),
        ),
      );
      return;
    }
    final tracks = _player.state.tracks;
    String label(String id, String? title, String? language) => switch (id) {
      'auto' => 'Automatic',
      'no' => 'Off',
      _ => [?title, ?language].join(' · ').ifEmpty('Track $id'),
    };
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) {
          Widget heading(String text) => Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
            child: Text(text, style: Theme.of(context).textTheme.titleSmall),
          );
          Widget option(
            String text,
            bool selected,
            Future<void> Function() f,
          ) => ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            title: Text(text),
            trailing: selected ? const Icon(Icons.check) : null,
            onTap: () async {
              await f();
              if (context.mounted) refresh(() {});
            },
          );
          return SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                heading('Speed'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final rate in const [
                        0.75,
                        1.0,
                        1.25,
                        1.5,
                        1.75,
                        2.0,
                      ])
                        ChoiceChip(
                          label: Text('$rate×'),
                          selected: _player.state.rate == rate,
                          onSelected: (_) async {
                            await _player.setRate(rate);
                            widget.services.store.speed = rate;
                            if (context.mounted) refresh(() {});
                          },
                        ),
                    ],
                  ),
                ),
                heading('Subtitles'),
                for (final t in tracks.subtitle)
                  option(
                    label(t.id, t.title, t.language),
                    _player.state.track.subtitle == t,
                    () => _player.setSubtitleTrack(t),
                  ),
                heading('Audio'),
                for (final t in tracks.audio)
                  option(
                    label(t.id, t.title, t.language),
                    _player.state.track.audio == t,
                    () => _player.setAudioTrack(t),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    child: _web != null
        ? GooglePlayer(
            item: widget.item,
            start: _position,
            controls: _web,
            onPosition: _onWebPosition,
          )
        : _error == null
        ? Stack(
            fit: StackFit.expand,
            children: [
              if (widget.item.isAudio)
                const Icon(Icons.headphones, size: 72, color: Colors.white54),
              Video(controller: _video, fill: Colors.transparent),
            ],
          )
        : Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      if (!_local)
                        FilledButton(
                          onPressed: () => launchUrl(
                            widget.item.webUrl,
                            mode: LaunchMode.externalApplication,
                          ),
                          child: const Text('Open in Google Drive'),
                        ),
                      if (!_local && !widget.services.auth.isSignedIn)
                        FilledButton.tonal(
                          onPressed: _signIn,
                          child: const Text('Connect Google account'),
                        ),
                      FilledButton.tonal(
                        onPressed: _open,
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
  );
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
