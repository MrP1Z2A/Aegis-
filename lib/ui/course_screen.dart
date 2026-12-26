import 'package:flutter/material.dart';

import '../app.dart';
import '../models.dart';
import '../services/library.dart';
import '../study/catalog.dart';
import 'common.dart';
import 'lesson_screen.dart';

class CourseScreen extends StatelessWidget {
  const CourseScreen({
    super.key,
    required this.services,
    required this.courseId,
  });

  final Services services;
  final String courseId;

  Future<void> _downloadAll(BuildContext context, Course course) async {
    final missing = [
      for (final l in course.lessons)
        if (services.library.find(l.id)?.status != DownloadStatus.done) l,
    ];
    final messenger = ScaffoldMessenger.of(context);
    if (missing.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Every lesson is on this device.')),
      );
      return;
    }
    final known = missing.every((l) => l.size != null);
    final size = known
        ? 'They take ${formatBytes(missing.fold(0, (n, l) => n! + l.size!))}.'
        : 'Videos can take several GB, so use Wi-Fi and check your free space.';
    final yes = await confirm(
      context,
      title: 'Download ${count(missing.length, 'lesson')}?',
      text: '$size Keep Aegis open while it downloads.',
      yes: 'Download',
    );
    if (yes) missing.forEach(services.library.add);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: services.store,
    builder: (context, _) {
      final store = services.store;
      final course = store.courses.where((c) => c.id == courseId).firstOrNull;
      if (course == null) return const Scaffold();
      final total = course.lessons.length;
      final done = store.doneIn(course.lessons);
      final next = course.lessons.where((l) => !store.isDone(l.id)).firstOrNull;
      return Scaffold(
        appBar: AppBar(
          title: Text(course.title),
          actions: [
            if (total > 0)
              IconButton(
                tooltip: 'Download the whole course',
                icon: const Icon(Icons.download_for_offline_outlined),
                onPressed: () => _downloadAll(context, course),
              ),
          ],
        ),
        body: SafeArea(
          child: PageList(
            children: [
              if (total > 0) ...[
                Text('$done of ${count(total, 'lesson')} done'),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: done / total,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                ),
                const SizedBox(height: 12),
              ],
              LessonOutline(
                services: services,
                course: course,
                currentId: next?.id,
                onOpen: (item) => openItem(context, services, course, item),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// The lessons of a course in study order, with extra files folded away.
class LessonOutline extends StatelessWidget {
  const LessonOutline({
    super.key,
    required this.services,
    required this.course,
    required this.currentId,
    required this.onOpen,
  });

  final Services services;
  final Course course;
  final String? currentId;
  final void Function(DriveItem item) onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final store = services.store;
    final hasMedia = course.lessons.any((l) => l.isMedia);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final section in course.sections) ...[
          if (section.title.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
              child: Text(section.title, style: theme.textTheme.titleSmall),
            ),
          if (hasMedia &&
              RegExp(r'\d').hasMatch(section.title) &&
              section.lessons.isNotEmpty &&
              !section.lessons.any((l) => l.isMedia))
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text('The shared folder shows no video for this lesson.'),
            ),
          if (section.missing.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                'Google Drive does not show '
                '${section.missing.length == 1 ? 'part' : 'parts'} '
                '${section.missing.join(', ')} of this lesson.',
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          for (final lesson in section.lessons)
            ListTile(
              selected: lesson.id == currentId,
              selectedTileColor: theme.colorScheme.secondaryContainer,
              selectedColor: theme.colorScheme.onSecondaryContainer,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              contentPadding: const EdgeInsets.only(left: 4, right: 4),
              leading: Checkbox(
                semanticLabel: 'Done',
                value: store.isDone(lesson.id),
                onChanged: (v) => store.setDone(lesson.id, v!),
              ),
              title: Text(cleanName(lesson.name)),
              subtitle: Row(
                children: [
                  Icon(iconOf(lesson), size: 16),
                  const SizedBox(width: 6),
                  Text(
                    [
                      lesson.isVideo
                          ? 'Video'
                          : lesson.isAudio
                          ? 'Audio'
                          : 'Reading',
                      if (lesson.size != null) formatBytes(lesson.size),
                    ].join(' · '),
                  ),
                ],
              ),
              trailing: DownloadButton(library: services.library, item: lesson),
              onTap: () => onOpen(lesson),
            ),
          if (section.extras.isNotEmpty)
            ExpansionTile(
              title: Text(count(section.extras.length, 'extra file')),
              shape: const Border(),
              children: [
                for (final item in section.extras)
                  ListTile(
                    leading: Icon(iconOf(item)),
                    title: Text(cleanName(item.name)),
                    onTap: () => onOpen(item),
                  ),
              ],
            ),
        ],
      ],
    );
  }
}
