import 'package:flutter/material.dart';

import '../models.dart';
import '../services/drive_api.dart';
import '../services/library.dart';
import '../study/catalog.dart';

/// Keeps text at a readable width on a big window.
class PageList extends StatelessWidget {
  const PageList({super.key, required this.children, this.bottom = 32});

  final List<Widget> children;
  final double bottom;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final side = ((box.maxWidth - 760) / 2).clamp(16.0, double.infinity);
      return ListView(
        padding: EdgeInsets.fromLTRB(side, 16, side, bottom),
        children: children,
      );
    },
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    required this.text,
    this.action,
  });

  final String title;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(text, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    ),
  );
}

IconData iconOf(DriveItem item) => item.isVideo
    ? Icons.play_circle_outline
    : item.isAudio
    ? Icons.headphones_outlined
    : item.isFolder
    ? Icons.folder_outlined
    : item.isPdf
    ? Icons.picture_as_pdf_outlined
    : item.isImage
    ? Icons.image_outlined
    : Icons.insert_drive_file_outlined;

String clock(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  final rest = '${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  return d.inHours > 0 ? '${d.inHours}:$rest' : rest;
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String shortDate(DateTime d) =>
    '${d.day} ${_months[d.month - 1]}'
    '${d.year == DateTime.now().year ? '' : ' ${d.year}'}';

String count(int n, String one, [String? many]) =>
    '$n ${n == 1 ? one : many ?? '${one}s'}';

String friendlyError(Object e) {
  final text = '$e';
  if (e is DriveException || text.startsWith('Google')) return text;
  if (text.contains('SocketException') ||
      text.contains('ClientException') ||
      text.contains('TimeoutException') ||
      text.contains('HandshakeException')) {
    return 'Could not reach Google Drive. Check your internet connection.';
  }
  return text;
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String yes,
  String no = 'Cancel',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(no),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(yes),
          ),
        ],
      ),
    ) ??
    false;

/// Asks before removing a file from the device.
Future<void> confirmDelete(
  BuildContext context,
  Library library,
  Download download,
) async {
  final yes = await confirm(
    context,
    title: 'Delete this download?',
    text:
        '"${cleanName(download.item.name)}" is removed from this device. '
        'The copy in Google Drive stays.',
    yes: 'Delete',
    no: 'Keep',
  );
  if (!yes) return;
  try {
    await library.delete(download);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not delete it. Is it open in another app?'),
        ),
      );
    }
  }
}

/// Starts, shows and pauses the download of one file.
class DownloadButton extends StatelessWidget {
  const DownloadButton({super.key, required this.library, required this.item});

  final Library library;
  final DriveItem item;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: library,
    builder: (context, _) {
      final d = library.find(item.id);
      if (d == null) {
        return IconButton(
          tooltip: 'Download for offline',
          icon: const Icon(Icons.download_outlined),
          onPressed: () => library.add(item),
        );
      }
      if (d.isActive) {
        return IconButton(
          tooltip: 'Pause download',
          icon: SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              value: d.status == DownloadStatus.queued ? 0 : d.progress,
            ),
          ),
          onPressed: () => library.pause(d),
        );
      }
      if (d.status == DownloadStatus.done) {
        return IconButton(
          tooltip: 'On this device',
          icon: const Icon(Icons.download_done),
          color: Theme.of(context).colorScheme.primary,
          onPressed: () => confirmDelete(context, library, d),
        );
      }
      return IconButton(
        tooltip: d.error ?? 'Continue download',
        icon: const Icon(Icons.refresh),
        onPressed: () => library.resume(d),
      );
    },
  );
}
