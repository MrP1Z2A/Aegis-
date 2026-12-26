import 'dart:io';

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../models.dart';
import '../services/library.dart';
import 'common.dart';

/// Shows a PDF or a picture. It is kept on the device, like a download.
class DocumentView extends StatefulWidget {
  const DocumentView({super.key, required this.library, required this.item});

  final Library library;
  final DriveItem item;

  @override
  State<DocumentView> createState() => _DocumentViewState();
}

class _DocumentViewState extends State<DocumentView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.library.add(widget.item);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.library,
    builder: (context, _) {
      final d = widget.library.find(widget.item.id);
      if (d?.status == DownloadStatus.done) {
        return _file(context, widget.library.fileOf(d!));
      }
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
                    FilledButton(
                      onPressed: () => widget.library.resume(d),
                      child: const Text('Try again'),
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
