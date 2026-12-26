import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../models.dart';
import '../services/drive_api.dart';
import '../services/library.dart';
import 'link_dialog.dart';

Route<void> playerRoute(DriveApi api, Library library, DriveItem item) =>
    MaterialPageRoute(
      builder: (_) => PlayerScreen(api: api, library: library, item: item),
    );

/// Plays the copy on this device, or streams from Drive when there is none.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.api,
    required this.library,
    required this.item,
  });

  final DriveApi api;
  final Library library;
  final DriveItem item;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  final _player = Player();
  late final _video = VideoController(_player);
  final _subscriptions = <StreamSubscription<void>>[];
  Timer? _saver;
  String? _error;
  late Duration _position = widget.library.positionOf(widget.item.id);
  Duration _reopenedAt = Duration.zero;
  bool _local = false;

  @override
  void initState() {
    super.initState();
    _subscriptions.addAll([
      _player.stream.position.listen((p) {
        // Zero is also reported while a file is still opening.
        if (p > Duration.zero) _position = p;
      }),
      _player.stream.completed.listen((done) {
        if (done) _onCompleted();
      }),
      _player.stream.error.listen((message) {
        // Many reported errors are harmless; only one that leaves nothing
        // playing matters.
        if (_player.state.duration == Duration.zero && mounted) {
          setState(() => _error = 'This video could not be opened.\n$message');
        }
      }),
    ]);
    _saver = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_player.state.playing) _savePosition();
    });
    _open();
  }

  Future<void> _open() async {
    if (mounted) setState(() => _error = null);
    try {
      final download = widget.library.find(widget.item.id);
      _local = download?.status == DownloadStatus.done;
      final Media media;
      if (_local) {
        media = Media(widget.library.fileOf(download!).path, start: _position);
      } else {
        // Google's tokens last an hour, so start with as much of it as we can.
        final source = await widget.api.source(
          widget.item,
          validFor: const Duration(minutes: 55),
        );
        media = Media(
          '${source.url}',
          httpHeaders: source.headers,
          start: _position,
        );
      }
      if (mounted) await _player.open(media);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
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
  }

  void _savePosition() => widget.library.savePosition(
    widget.item.id,
    _position,
    _player.state.duration,
  );

  @override
  void dispose() {
    _saver?.cancel();
    _savePosition();
    for (final s in _subscriptions) {
      s.cancel();
    }
    _player.dispose();
    super.dispose();
  }

  Future<void> _pickTracks() async {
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
                      for (final rate in const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
                        ChoiceChip(
                          label: Text('$rate×'),
                          selected: _player.state.rate == rate,
                          onSelected: (_) async {
                            await _player.setRate(rate);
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
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: Text(widget.item.name),
      actions: [
        ListenableBuilder(
          listenable: widget.library,
          builder: (context, _) =>
              switch (widget.library.find(widget.item.id)?.status) {
                DownloadStatus.done => const SizedBox(),
                DownloadStatus.queued ||
                DownloadStatus.downloading => const Padding(
                  padding: EdgeInsets.all(14),
                  child: Tooltip(
                    message: 'Downloading',
                    child: Icon(Icons.downloading),
                  ),
                ),
                _ => IconButton(
                  tooltip: 'Download',
                  icon: const Icon(Icons.download),
                  onPressed: () => widget.library.add(widget.item),
                ),
              },
        ),
        IconButton(
          tooltip: 'Speed, subtitles and audio',
          icon: const Icon(Icons.tune),
          onPressed: _pickTracks,
        ),
      ],
    ),
    body: SafeArea(
      child: _error == null
          ? Video(controller: _video)
          : Center(
              child: Padding(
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
                    FilledButton(
                      onPressed: _open,
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            ),
    ),
  );
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
