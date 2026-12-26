import 'package:flutter/material.dart';

import '../app.dart';
import '../models.dart';
import '../services/library.dart';
import '../study/catalog.dart';
import 'common.dart';
import 'lesson_screen.dart';

class DownloadsTab extends StatelessWidget {
  const DownloadsTab({super.key, required this.services});

  final Services services;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: services.library,
    builder: (context, _) {
      final library = services.library;
      final downloads = library.downloads;
      if (downloads.isEmpty) {
        return const EmptyState(
          title: 'Nothing on this device yet',
          text:
              'Download a lesson, or a whole course, to study without '
              'internet.',
        );
      }
      final active = downloads.any((d) => d.isActive);
      final waiting = downloads.any(
        (d) => !d.isActive && d.status != DownloadStatus.done,
      );
      final used = downloads.fold(0, (n, d) => n + d.received);
      return PageList(
        children: [
          Text('Offline', style: Theme.of(context).textTheme.headlineMedium),
          Row(
            children: [
              Expanded(child: Text('${formatBytes(used)} on this device')),
              if (active)
                TextButton(
                  onPressed: library.pauseAll,
                  child: const Text('Pause all'),
                )
              else if (waiting)
                TextButton(
                  onPressed: library.resumeAll,
                  child: const Text('Continue all'),
                ),
            ],
          ),
          for (final d in downloads) _tile(context, library, d),
        ],
      );
    },
  );

  Widget _tile(BuildContext context, Library library, Download d) {
    final done = d.status == DownloadStatus.done;
    final amount = [
      formatBytes(d.received),
      if (d.total ?? d.item.size case final size?) formatBytes(size),
    ].join(' of ');
    final position = library.positionOf(d.item.id);
    final subtitle = switch (d.status) {
      DownloadStatus.done =>
        position > Duration.zero
            ? '${formatBytes(d.received)} · stopped at ${clock(position)}'
            : formatBytes(d.received),
      DownloadStatus.queued => 'Waiting',
      DownloadStatus.downloading => amount,
      DownloadStatus.paused => 'Paused · $amount',
      DownloadStatus.failed => d.error ?? 'Download failed',
    };

    final course = services.store.courseOf(d.item.id);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        done ? iconOf(d.item) : Icons.downloading,
        size: 36,
        color: done ? Theme.of(context).colorScheme.primary : null,
      ),
      title: Text(
        cleanName(d.item.name),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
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
          ? course == null
                ? null
                : () => openItem(context, services, course, d.item)
          : d.isActive
          ? null
          : () => library.resume(d),
    );
  }
}
