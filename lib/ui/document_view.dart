import 'dart:io';

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models.dart';
import '../services/library.dart';
import 'common.dart';
import 'google_player.dart';

/// Shows a PDF or a picture.
class DocumentView extends StatefulWidget {
  const DocumentView({
    super.key,
    required this.library,
    required this.item,
    required this.signedIn,
  });

  final Library library;
  final DriveItem item;
  final bool signedIn;

  @override
  State<DocumentView> createState() => _DocumentViewState();
}

class _DocumentViewState extends State<DocumentView> {
  bool _web = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  /// A shared file opens in Google's viewer unless it is on this device:
  /// downloads through a shared link are limited.
  Future<void> _start() async {
    final known = widget.library.find(widget.item.id) != null;
    final web =
        !known &&
        !widget.signedIn &&
        !widget.item.viaAccount &&
        await GooglePlayer.available;
    if (!mounted) return;
    web ? setState(() => _web = true) : widget.library.add(widget.item);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.library,
    builder: (context, _) {
      final d = widget.library.find(widget.item.id);
      if (d?.status == DownloadStatus.done) {
        return _file(context, widget.library.fileOf(d!));
      }
      if (_web) return GooglePlayer(item: widget.item);
      final stopped =
          d?.status == DownloadStatus.failed ||
          d?.status == DownloadStatus.paused;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: stopped
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(d!.error ?? 'Paused', textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        FilledButton(
                          onPressed: () => launchUrl(
                            widget.item.webUrl,
                            mode: LaunchMode.externalApplication,
                          ),
                          child: const Text('Open in Google Drive'),
                        ),
                        FilledButton.tonal(
                          onPressed: () => widget.library.resume(d),
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                  ],
                )
              : CircularProgressIndicator(value: d?.progress),
        ),
      );
    },
  );

  Widget _file(BuildContext context, File file) {
    if (widget.item.isPdf) return PdfViewer.file(file.path);
    return InteractiveViewer(
      maxScale: 8,
      child: Center(
        child: Image.file(
          file,
          errorBuilder: (_, e, _) => Text(friendlyError(e)),
        ),
      ),
    );
  }
}
