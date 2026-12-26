import 'package:flutter/material.dart';

import '../models.dart';
import '../services/drive_api.dart';
import '../services/library.dart';
import 'link_dialog.dart';
import 'player_screen.dart';

class LibraryTab extends StatelessWidget {
  const LibraryTab({
    super.key,
    required this.library,
    required this.api,
    required this.onBrowse,
  });

  final Library library;
  final DriveApi api;
  final VoidCallback onBrowse;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: library,
    builder: (context, _) {
      final downloads = library.downloads;
      if (downloads.isEmpty) return _empty(context);
      return ListView.builder(
        padding: const EdgeInsets.only(top: 8, bottom: 96),
        itemCount: downloads.length,
        itemBuilder: (context, i) => _tile(context, downloads[i]),
      );
    },
  );

  Widget _empty(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'No videos on this device yet',
            style: Theme.of(context).textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          const Text(
            'Paste a Google Drive link, or pick a video from your Drive.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          FilledButton.tonal(
            onPressed: onBrowse,
            child: const Text('Browse Google Drive'),
          ),
        ],
      ),
    ),
  );

  Widget _tile(BuildContext context, Download d) {
    final done = d.status == DownloadStatus.done;
    final amount = [
      formatBytes(d.received),
      if (d.total ?? d.item.size case final size?) formatBytes(size),
    ].join(' of ');
    final position = library.positionOf(d.item.id);
    final subtitle = switch (d.status) {
      DownloadStatus.done =>
        position > Duration.zero
            ? '${formatBytes(d.received)} · stopped at ${_clock(position)}'
            : formatBytes(d.received),
      DownloadStatus.queued => 'Waiting',
      DownloadStatus.downloading => amount,
      DownloadStatus.paused => 'Paused · $amount',
      DownloadStatus.failed => d.error ?? 'Download failed',
    };

    return ListTile(
      leading: Icon(
        done ? Icons.play_circle_fill : Icons.downloading,
        size: 36,
        color: done ? Theme.of(context).colorScheme.primary : null,
      ),
      title: Text(d.item.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(subtitle),
          if (!done && d.status != DownloadStatus.failed)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: LinearProgressIndicator(
                // An unknown size only animates while data is arriving.
                value:
                    d.progress ??
                    (d.status == DownloadStatus.downloading ? null : 0),
              ),
            ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (d.isActive)
            IconButton(
              tooltip: 'Pause',
              icon: const Icon(Icons.pause),
              onPressed: () => library.pause(d),
            )
          else if (!done)
            IconButton(
              tooltip: 'Continue download',
              icon: const Icon(Icons.refresh),
              onPressed: () => library.resume(d),
            ),
          IconButton(
            tooltip: 'Delete',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => confirmDelete(context, library, d),
          ),
        ],
      ),
      onTap: done
          ? () => Navigator.push(context, playerRoute(api, library, d.item))
          : d.isActive
          ? null
          : () => library.resume(d),
    );
  }
}

String _clock(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  final rest = '${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  return d.inHours > 0 ? '${d.inHours}:$rest' : rest;
}
