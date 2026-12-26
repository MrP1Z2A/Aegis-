import 'package:flutter/material.dart';

import '../models.dart';
import '../services/drive_api.dart';
import '../services/google_auth.dart';
import '../services/library.dart';
import 'link_dialog.dart';
import 'player_screen.dart';
import 'sign_in_view.dart';

typedef PageLoader = Future<DrivePage> Function(String? page);

class DriveTab extends StatefulWidget {
  const DriveTab({
    super.key,
    required this.auth,
    required this.api,
    required this.library,
    required this.visible,
  });

  final GoogleAuth auth;
  final DriveApi api;
  final Library library;
  final bool visible;

  @override
  State<DriveTab> createState() => _DriveTabState();
}

enum _View { videos, myDrive, shared }

class _DriveTabState extends State<DriveTab> {
  final _search = TextEditingController();
  _View _view = _View.videos;
  String _query = '';
  // Nothing is fetched until the tab is opened for the first time.
  late bool _opened = widget.visible;

  @override
  void didUpdateWidget(DriveTab old) {
    super.didUpdateWidget(old);
    _opened |= widget.visible;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _runSearch(String text) => setState(() => _query = text.trim());

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.auth,
    builder: (context, _) {
      if (!_opened) return const SizedBox();
      if (!widget.auth.isSignedIn) return SignInView(auth: widget.auth);
      final api = widget.api;
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    onSubmitted: _runSearch,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Search your Drive',
                      prefixIcon: const Icon(Icons.search),
                      border: const OutlineInputBorder(),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.close),
                              onPressed: () {
                                _search.clear();
                                _runSearch('');
                              },
                            ),
                    ),
                  ),
                ),
                PopupMenuButton<void>(
                  tooltip: 'Account',
                  icon: const Icon(Icons.account_circle_outlined),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      onTap: widget.auth.signOut,
                      child: const Text('Sign out'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_query.isEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SegmentedButton<_View>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: _View.videos, label: Text('All videos')),
                  ButtonSegment(value: _View.myDrive, label: Text('My Drive')),
                  ButtonSegment(
                    value: _View.shared,
                    label: Text('Shared with me'),
                  ),
                ],
                selected: {_view},
                onSelectionChanged: (s) => setState(() => _view = s.first),
              ),
            ),
          Expanded(
            child: DriveList(
              key: ValueKey((_view, _query)),
              api: api,
              library: widget.library,
              load: (page) => _query.isNotEmpty
                  ? api.search(_query, page: page)
                  : switch (_view) {
                      _View.videos => api.videos(page: page),
                      _View.myDrive => api.folder('root', page: page),
                      _View.shared => api.sharedWithMe(page: page),
                    },
            ),
          ),
        ],
      );
    },
  );
}

class FolderScreen extends StatelessWidget {
  const FolderScreen({
    super.key,
    required this.api,
    required this.library,
    required this.folder,
  });

  final DriveApi api;
  final Library library;
  final DriveItem folder;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(folder.name)),
    body: SafeArea(
      child: DriveList(
        api: api,
        library: library,
        load: (page) => api.folder(folder.id, page: page),
      ),
    ),
  );
}

/// A list of folders and videos that fetches more as you scroll.
class DriveList extends StatefulWidget {
  const DriveList({
    super.key,
    required this.api,
    required this.library,
    required this.load,
  });

  final DriveApi api;
  final Library library;
  final PageLoader load;

  @override
  State<DriveList> createState() => _DriveListState();
}

class _DriveListState extends State<DriveList> {
  final _items = <DriveItem>[];
  String? _next;
  bool _loading = false;
  bool _finished = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch({bool restart = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.load(restart ? null : _next);
      if (!mounted) return;
      setState(() {
        if (restart) _items.clear();
        _items.addAll(page.items);
        _next = page.next;
        _finished = page.next == null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: () => _fetch(restart: true),
    child: ListenableBuilder(
      listenable: widget.library,
      builder: (context, _) => ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 8, bottom: 96),
        itemCount: _items.length + 1,
        itemBuilder: (context, i) =>
            i < _items.length ? _tile(_items[i]) : _footer(),
      ),
    ),
  );

  Widget _footer() {
    if (_error case final error?) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Text(error, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: _fetch,
              child: const Text('Try again'),
            ),
          ],
        ),
      );
    }
    if (_finished) {
      return _items.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(48),
              child: Text('No videos here', textAlign: TextAlign.center),
            )
          : const SizedBox();
    }
    // The end of the list came into view.
    if (!_loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_finished && _error == null) _fetch();
      });
    }
    return const Padding(
      padding: EdgeInsets.all(24),
      child: Center(child: CircularProgressIndicator()),
    );
  }

  Widget _tile(DriveItem item) {
    if (item.isFolder) {
      return ListTile(
        leading: const SizedBox(width: 80, child: Icon(Icons.folder, size: 36)),
        title: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => FolderScreen(
              api: widget.api,
              library: widget.library,
              folder: item,
            ),
          ),
        ),
      );
    }
    const noThumbnail = Icon(Icons.movie_outlined, size: 36);
    final download = widget.library.find(item.id);
    return ListTile(
      leading: SizedBox(
        width: 80,
        child: item.thumbnail == null
            ? noThumbnail
            : ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.network(
                  item.thumbnail!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => noThumbnail,
                ),
              ),
      ),
      title: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(formatBytes(item.size)),
      trailing: switch (download?.status) {
        DownloadStatus.done => const Tooltip(
          message: 'On this device',
          child: Padding(
            padding: EdgeInsets.all(12),
            child: Icon(Icons.download_done),
          ),
        ),
        DownloadStatus.queued || DownloadStatus.downloading => IconButton(
          tooltip: 'Pause download',
          onPressed: () => widget.library.pause(download!),
          icon: SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              value: download?.progress,
            ),
          ),
        ),
        _ => IconButton(
          tooltip: 'Download',
          icon: const Icon(Icons.download),
          onPressed: () => widget.library.add(item),
        ),
      },
      onTap: () => Navigator.push(
        context,
        playerRoute(widget.api, widget.library, item),
      ),
    );
  }
}
