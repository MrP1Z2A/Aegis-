import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../models.dart';
import '../study/catalog.dart';
import '../study/store.dart';
import 'common.dart';
import 'course_screen.dart';
import 'document_view.dart';
import 'video_view.dart';

Route<void> lessonRoute(
  Services services,
  Course course,
  DriveItem item, {
  Duration? at,
}) => MaterialPageRoute(
  builder: (_) =>
      LessonScreen(services: services, courseId: course.id, item: item, at: at),
);

/// Opens lessons and pictures here, and everything else in Google Drive.
void openItem(
  BuildContext context,
  Services services,
  Course course,
  DriveItem item, {
  bool replace = false,
}) {
  if (!item.isLesson && !item.isImage) {
    launchUrl(item.webUrl, mode: LaunchMode.externalApplication);
    return;
  }
  final route = lessonRoute(services, course, item);
  replace
      ? Navigator.pushReplacement(context, route)
      : Navigator.push(context, route);
}

class LessonScreen extends StatefulWidget {
  const LessonScreen({
    super.key,
    required this.services,
    required this.courseId,
    required this.item,
    this.at,
  });

  final Services services;
  final String courseId;
  final DriveItem item;

  /// Where to start instead of where you stopped.
  final Duration? at;

  @override
  State<LessonScreen> createState() => _LessonScreenState();
}

class _LessonScreenState extends State<LessonScreen> {
  final _video = VideoHandle();
  // Keeps the video playing when the window changes between wide and narrow.
  final _viewKey = GlobalKey();
  final _panelKey = GlobalKey();

  Services get _services => widget.services;
  StudyStore get _store => _services.store;
  Course? get _course =>
      _store.courses.where((c) => c.id == widget.courseId).firstOrNull;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final course = _course;
      if (mounted && course != null && widget.item.isLesson) {
        _store.opened(course);
      }
    });
  }

  DriveItem? _neighbour(int step) {
    final lessons = _course?.lessons ?? const [];
    final i = lessons.indexWhere((l) => l.id == widget.item.id);
    final j = i + step;
    return i < 0 || j < 0 || j >= lessons.length ? null : lessons[j];
  }

  void _open(DriveItem item) {
    _video.pause?.call();
    // Files that open in Drive leave this lesson where it is.
    openItem(
      context,
      _services,
      _course!,
      item,
      replace: item.isLesson || item.isImage,
    );
  }

  Future<void> _finish(DriveItem? next) async {
    _video.pause?.call();
    final ask = _store.recall && _store.cardsOf(widget.item.id).isEmpty;
    _store.setDone(widget.item.id, true);
    if (ask) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _RecallSheet(store: _store, lesson: widget.item),
      );
    }
    if (!mounted) return;
    next == null ? Navigator.pop(context) : _open(next);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) {
      final course = _course;
      if (course == null) return const Scaffold();
      final item = widget.item;
      final view = item.isMedia
          ? VideoView(
              key: _viewKey,
              services: _services,
              item: item,
              handle: _video,
              at: widget.at,
              onEnded: () => _store.setDone(item.id, true),
            )
          : DocumentView(
              key: _viewKey,
              library: _services.library,
              item: item,
              signedIn: _services.auth.isSignedIn,
            );
      return Scaffold(
        appBar: AppBar(
          title: Text(cleanName(item.name)),
          actions: [
            if (item.isMedia)
              IconButton(
                tooltip: 'Speed, subtitles and audio',
                icon: const Icon(Icons.tune),
                onPressed: () => _video.options?.call(context),
              ),
            DownloadButton(library: _services.library, item: item),
          ],
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= 900;
              final panel = _Panel(
                key: _panelKey,
                services: _services,
                course: course,
                item: item,
                video: _video,
                onOpen: _open,
              );
              if (wide) {
                return Row(
                  children: [
                    Expanded(child: view),
                    const VerticalDivider(width: 1),
                    SizedBox(width: 380, child: panel),
                  ],
                );
              }
              // Leave room for the panel on short windows.
              final height = item.isMedia
                  ? (box.maxWidth * 9 / 16).clamp(0.0, box.maxHeight * 0.55)
                  : box.maxHeight * 0.6;
              return Column(
                children: [
                  SizedBox(height: height, width: double.infinity, child: view),
                  Expanded(child: panel),
                ],
              );
            },
          ),
        ),
        bottomNavigationBar: course.lessons.any((l) => l.id == item.id)
            ? _bar(context)
            : null,
      );
    },
  );

  Widget _bar(BuildContext context) {
    final done = _store.isDone(widget.item.id);
    final previous = _neighbour(-1), next = _neighbour(1);
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Previous lesson',
                icon: const Icon(Icons.skip_previous),
                onPressed: previous == null ? null : () => _open(previous),
              ),
              const Spacer(),
              if (done)
                TextButton(
                  onPressed: () => _store.setDone(widget.item.id, false),
                  child: const Text('Mark not done'),
                ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => _finish(next),
                child: Text(
                  next == null
                      ? 'Finish course'
                      : done
                      ? 'Next lesson'
                      : 'Done, next lesson',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks for the main idea right after a lesson, and brings it back later.
class _RecallSheet extends StatelessWidget {
  const _RecallSheet({required this.store, required this.lesson});

  final StudyStore store;
  final DriveItem lesson;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      24,
      0,
      24,
      24 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'What did you just learn?',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 4),
          const Text(
            'Write one question from memory. Aegis asks it again tomorrow, '
            'then less and less often, so it sticks.',
          ),
          const SizedBox(height: 16),
          _CardForm(
            autofocus: true,
            onSave: (question, answer) {
              store.addCard(lesson.id, question, answer);
              Navigator.pop(context);
            },
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Skip'),
          ),
        ],
      ),
    ),
  );
}

class _CardForm extends StatefulWidget {
  const _CardForm({required this.onSave, this.autofocus = false});

  final void Function(String question, String answer) onSave;
  final bool autofocus;

  @override
  State<_CardForm> createState() => _CardFormState();
}

class _CardFormState extends State<_CardForm> {
  final _question = TextEditingController();
  final _answer = TextEditingController();

  @override
  void dispose() {
    _question.dispose();
    _answer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: _question,
        autofocus: widget.autofocus,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          border: OutlineInputBorder(),
          labelText: 'Question',
        ),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _answer,
        minLines: 1,
        maxLines: 4,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          border: OutlineInputBorder(),
          labelText: 'Answer',
        ),
      ),
      const SizedBox(height: 8),
      ListenableBuilder(
        listenable: Listenable.merge([_question, _answer]),
        builder: (context, _) {
          final question = _question.text.trim();
          final answer = _answer.text.trim();
          return FilledButton.tonal(
            onPressed: question.isEmpty || answer.isEmpty
                ? null
                : () {
                    widget.onSave(question, answer);
                    _question.clear();
                    _answer.clear();
                  },
            child: const Text('Save question'),
          );
        },
      ),
    ],
  );
}

class _Panel extends StatelessWidget {
  const _Panel({
    super.key,
    required this.services,
    required this.course,
    required this.item,
    required this.video,
    required this.onOpen,
  });

  final Services services;
  final Course course;
  final DriveItem item;
  final VideoHandle video;
  final void Function(DriveItem) onOpen;

  @override
  Widget build(BuildContext context) {
    final store = services.store;
    final notes = store.notesOf(item.id);
    final cards = store.cardsOf(item.id);
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          TabBar(
            tabs: [
              Tab(text: notes.isEmpty ? 'Notes' : 'Notes (${notes.length})'),
              Tab(
                text: cards.isEmpty
                    ? 'Questions'
                    : 'Questions (${cards.length})',
              ),
              const Tab(text: 'Lessons'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _Notes(store: store, item: item, video: video, notes: notes),
                ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _CardForm(onSave: (q, a) => store.addCard(item.id, q, a)),
                    const SizedBox(height: 8),
                    for (final card in cards)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(card.question),
                        subtitle: Text(card.answer),
                        trailing: IconButton(
                          tooltip: 'Delete question',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => store.deleteCard(card),
                        ),
                      ),
                  ],
                ),
                ListView(
                  padding: const EdgeInsets.all(8),
                  children: [
                    LessonOutline(
                      services: services,
                      course: course,
                      currentId: item.id,
                      onOpen: onOpen,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Notes extends StatefulWidget {
  const _Notes({
    required this.store,
    required this.item,
    required this.video,
    required this.notes,
  });

  final StudyStore store;
  final DriveItem item;
  final VideoHandle video;
  final List<Note> notes;

  @override
  State<_Notes> createState() => _NotesState();
}

class _NotesState extends State<_Notes> with AutomaticKeepAliveClientMixin {
  final _text = TextEditingController();
  Duration? _at;

  // An unfinished note survives a look at the other tabs.
  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _add() {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    widget.store.addNote(widget.item.id, text, at: _at);
    _text.clear();
    _at = null;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: _text,
          minLines: 1,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          // The note belongs to the moment you started writing it.
          onChanged: (text) =>
              text.isEmpty ? _at = null : _at ??= widget.video.position?.call(),
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            labelText: 'Write a note',
            helperText: widget.item.isMedia
                ? 'Notes remember the moment you write them.'
                : null,
            suffixIcon: IconButton(
              tooltip: 'Save note',
              icon: const Icon(Icons.check),
              onPressed: _add,
            ),
          ),
        ),
        const SizedBox(height: 8),
        for (final note in widget.notes)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: note.at == null
                ? null
                : ActionChip(
                    label: Text(clock(note.at!)),
                    tooltip: 'Go to this moment',
                    onPressed: () => widget.video.seek?.call(note.at!),
                  ),
            title: Text(note.text),
            trailing: IconButton(
              tooltip: 'Delete note',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => widget.store.deleteNote(note),
            ),
          ),
      ],
    );
  }
}
