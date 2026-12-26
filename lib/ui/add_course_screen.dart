import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../models.dart';
import '../services/drive_link.dart';
import '../study/catalog.dart';
import '../study/scanner.dart';
import 'common.dart';
import 'sign_in_screen.dart';

/// Reads a course folder, new or already added ([update]).
class AddCourseScreen extends StatefulWidget {
  const AddCourseScreen({super.key, required this.services, this.update});

  final Services services;
  final DriveItem? update;

  @override
  State<AddCourseScreen> createState() => _AddCourseScreenState();
}

class _AddCourseScreenState extends State<AddCourseScreen> {
  final _text = TextEditingController();
  Scanner? _scanner;
  bool _busy = false;
  int _folders = 0, _files = 0;
  String? _error;
  ScanResult? _partial;

  @override
  void initState() {
    super.initState();
    if (widget.update != null) {
      _read();
    } else {
      _prefill();
    }
  }

  /// Saves a paste when the link is already on the clipboard.
  Future<void> _prefill() async {
    try {
      final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
      if (mounted && _text.text.isEmpty && DriveLink.parse(text) != null) {
        _text.text = text.trim();
      }
    } catch (_) {
      // The clipboard can hold something that is not text.
    }
  }

  @override
  void dispose() {
    _scanner?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    final link = DriveLink.parse(_text.text);
    if (widget.update == null && link == null) {
      setState(() => _error = 'That is not a Google Drive link.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _partial = null;
      _folders = _files = 0;
    });
    try {
      final api = widget.services.api;
      final root = widget.update ?? await api.resolveFolder(link!);
      if (!mounted) return;
      final scanner = _scanner = Scanner(
        api.children,
        onProgress: (folders, files) {
          if (!mounted) return;
          setState(() {
            _folders = folders;
            _files = files;
          });
        },
      );
      final result = await scanner.scan(root);
      if (!mounted) return;
      if (result.unread.isEmpty) {
        _save(result);
      } else {
        setState(() => _partial = result);
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _save(ScanResult result) {
    final courses = buildCourses(result.root);
    if (courses.every((c) => c.sections.isEmpty)) {
      setState(() => _error = 'There are no files in this folder.');
      return;
    }
    widget.services.store.putCourses(result.root.folder, courses);
    final lessons = courses.fold(0, (n, c) => n + c.lessons.length);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${count(courses.length, 'course')} with '
          '${count(lessons, 'lesson')}, in order.',
        ),
      ),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final partial = _partial;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.update == null
              ? 'Add a course folder'
              : 'Check for new lessons',
        ),
      ),
      body: SafeArea(
        child: PageList(
          children: [
            if (widget.update == null) ...[
              const Text(
                'In Google Drive, open the menu of the course folder and '
                'choose Copy link. Folders shared with "Anyone with the link" '
                'need no account.',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _text,
                enabled: !_busy,
                keyboardType: TextInputType.url,
                onSubmitted: (_) => _read(),
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: 'Folder link',
                  hintText: 'https://drive.google.com/drive/folders/…',
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (_error != null) ...[
              Text(_error!, style: TextStyle(color: scheme.error)),
              const SizedBox(height: 16),
            ],
            if (_busy) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 12),
              Text(
                _folders == 0
                    ? 'Opening the folder…'
                    : 'Read ${count(_folders, 'folder')}, '
                          '${count(_files, 'file')} so far…',
              ),
            ] else if (partial != null) ...[
              Text(
                'Google did not answer for '
                '${count(partial.unread.length, 'folder')}: '
                '${partial.unread.map(cleanName).join(', ')}',
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: _read,
                    child: const Text('Try again'),
                  ),
                  // Saving would drop lessons that are already listed.
                  if (widget.update == null)
                    TextButton(
                      onPressed: () => _save(partial),
                      child: const Text('Continue without them'),
                    ),
                ],
              ),
            ] else ...[
              FilledButton(
                onPressed: _read,
                child: Text(
                  widget.update == null ? 'Build my course' : 'Try again',
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => SignInScreen(auth: widget.services.auth),
                  ),
                ),
                child: const Text('The folder is private'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
