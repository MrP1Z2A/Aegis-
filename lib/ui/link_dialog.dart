import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/drive_api.dart';
import '../services/drive_link.dart';
import '../services/library.dart';
import 'drive_tab.dart';
import 'player_screen.dart';

Future<void> showLinkDialog(
  BuildContext context,
  DriveApi api,
  Library library,
) async {
  // Save a paste when the link is already on the clipboard.
  String initial = '';
  try {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (DriveLink.parse(text) != null) initial = text.trim();
  } catch (_) {
    // The clipboard can hold something that is not text.
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => _LinkDialog(api: api, library: library, initial: initial),
  );
}

class _LinkDialog extends StatefulWidget {
  const _LinkDialog({
    required this.api,
    required this.library,
    required this.initial,
  });

  final DriveApi api;
  final Library library;
  final String initial;

  @override
  State<_LinkDialog> createState() => _LinkDialogState();
}

class _LinkDialogState extends State<_LinkDialog> {
  late final _text = TextEditingController(text: widget.initial);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _open({required bool download}) async {
    final link = DriveLink.parse(_text.text);
    if (link == null) {
      setState(() => _error = 'That is not a Google Drive link.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final item = await widget.api.resolve(link);
      if (!mounted) return;
      final navigator = Navigator.of(context);
      final messenger = ScaffoldMessenger.of(context);
      if (item.isFolder) {
        navigator.pop();
        await navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => FolderScreen(
              api: widget.api,
              library: widget.library,
              folder: item,
            ),
          ),
        );
      } else if (!item.isVideo && item.mimeType != 'application/octet-stream') {
        throw DriveException('"${item.name}" is not a video.');
      } else if (download) {
        widget.library.add(item);
        navigator.pop();
        messenger.showSnackBar(
          SnackBar(content: Text('Downloading ${item.name}')),
        );
      } else {
        navigator.pop();
        await navigator.push(playerRoute(widget.api, widget.library, item));
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Open a Google Drive link'),
    content: SizedBox(
      width: 440,
      child: TextField(
        controller: _text,
        autofocus: true,
        enabled: !_busy,
        keyboardType: TextInputType.url,
        onSubmitted: (_) => _open(download: true),
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          hintText: 'https://drive.google.com/file/d/…',
          helperText:
              'Links shared with "Anyone with the link" need no '
              'sign-in.',
          helperMaxLines: 2,
          errorText: _error,
          errorMaxLines: 5,
        ),
      ),
    ),
    actions: [
      if (_busy)
        const SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: _busy ? null : () => _open(download: false),
        child: const Text('Watch now'),
      ),
      FilledButton(
        onPressed: _busy ? null : () => _open(download: true),
        child: const Text('Download'),
      ),
    ],
  );
}

String friendlyError(Object e) {
  final text = '$e';
  if (e is DriveException || text.startsWith('Google')) return text;
  if (text.contains('SocketException') ||
      text.contains('ClientException') ||
      text.contains('TimeoutException')) {
    return 'Could not reach Google Drive. Check your internet connection.';
  }
  return text;
}

/// Asks before removing a video from the device.
Future<void> confirmDelete(
  BuildContext context,
  Library library,
  Download download,
) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Delete this download?'),
      content: Text(
        '"${download.item.name}" is removed from this device. '
        'The copy in Google Drive stays.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Keep'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (yes != true) return;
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
