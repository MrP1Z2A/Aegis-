import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../study/catalog.dart';
import 'add_course_screen.dart';
import 'common.dart';
import 'course_screen.dart';
import 'lesson_screen.dart';
import 'sign_in_screen.dart';

class LearnTab extends StatelessWidget {
  const LearnTab({super.key, required this.services, required this.onReview});

  final Services services;
  final VoidCallback onReview;

  void _add(BuildContext context) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => AddCourseScreen(services: services),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final store = services.store;
    if (store.courses.isEmpty) {
      return EmptyState(
        title: 'Add your course',
        text:
            'Paste the Google Drive link of the folder with your course. '
            'Aegis puts every lesson in order and keeps track of where you '
            'are.',
        action: Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            FilledButton(
              onPressed: () => _add(context),
              child: const Text('Paste folder link'),
            ),
            TextButton(
              onPressed: () => _restore(context),
              child: const Text('Restore a backup'),
            ),
          ],
        ),
      );
    }
    final text = Theme.of(context).textTheme;
    final due = store.due.length;
    return PageList(
      children: [
        Row(
          children: [
            Expanded(child: Text('Learn', style: text.headlineMedium)),
            _menu(context),
          ],
        ),
        const SizedBox(height: 12),
        _UpNext(services: services),
        const SizedBox(height: 12),
        _Today(services: services),
        if (due > 0) ...[
          const SizedBox(height: 12),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.replay),
              title: Text('${count(due, 'question')} to review'),
              subtitle: const Text('Do these before the next lesson.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: onReview,
            ),
          ),
        ],
        const SizedBox(height: 28),
        Text('Your path', style: text.titleLarge),
        const SizedBox(height: 4),
        const Text('Work from top to bottom. Hold a course to move it.'),
        const SizedBox(height: 12),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: store.courses.length,
          onReorderItem: store.moveCourse,
          itemBuilder: (context, i) {
            final course = store.courses[i];
            return ReorderableDelayedDragStartListener(
              key: ValueKey(course.id),
              index: i,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _CourseTile(
                  services: services,
                  course: course,
                  number: i + 1,
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _menu(BuildContext context) {
    final store = services.store;
    return PopupMenuButton<VoidCallback>(
      tooltip: 'More',
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: () => _add(context),
          child: const Text('Add a course folder'),
        ),
        for (final root in store.roots) ...[
          PopupMenuItem(
            value: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) =>
                    AddCourseScreen(services: services, update: root),
              ),
            ),
            child: Text('Check "${root.name}" for new lessons'),
          ),
          PopupMenuItem(
            value: () async {
              final yes = await confirm(
                context,
                title: 'Remove "${root.name}"?',
                text:
                    'Its courses leave this list. Your notes, questions and '
                    'progress are kept, and so are downloaded files.',
                yes: 'Remove',
              );
              if (yes) store.removeRoot(root.id);
            },
            child: Text('Remove "${root.name}"'),
          ),
        ],
        const PopupMenuDivider(),
        CheckedPopupMenuItem(
          value: () => store.recall = !store.recall,
          checked: store.recall,
          child: const Text('Ask me to recall each lesson'),
        ),
        PopupMenuItem(
          value: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => SignInScreen(auth: services.auth),
            ),
          ),
          child: const Text('Google account'),
        ),
        PopupMenuItem(
          value: () async {
            await Clipboard.setData(ClipboardData(text: store.backup()));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Backup copied. Paste it somewhere safe, or into Aegis on '
                    'your other device.',
                  ),
                ),
              );
            }
          },
          child: const Text('Copy backup'),
        ),
        PopupMenuItem(
          value: () => _restore(context),
          child: const Text('Restore a backup'),
        ),
      ],
    );
  }

  Future<void> _restore(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final yes = await confirm(
      context,
      title: 'Restore a backup',
      text:
          'Copy the backup text first. Aegis adds it to what is already on '
          'this device; nothing is removed.',
      yes: 'Paste and restore',
    );
    if (!yes) return;
    var message = 'Backup restored.';
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      services.store.restore(data?.text ?? '');
    } on FormatException catch (e) {
      message = '${e.message} Copy the whole text and try again.';
    }
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }
}

class _UpNext extends StatelessWidget {
  const _UpNext({required this.services});

  final Services services;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final next = services.store.upNext;
    final position = next == null
        ? Duration.zero
        : services.library.positionOf(next.lesson.id);
    return Card(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: scheme.onSecondaryContainer),
          child: next == null
              ? const Text('You finished every lesson. Keep reviewing.')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        next.course.title,
                        ?next.course.sectionOf(next.lesson.id)?.title,
                      ].where((t) => t.isNotEmpty).join(' › '),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      cleanName(next.lesson.name),
                      style: text.titleLarge?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        lessonRoute(services, next.course, next.lesson),
                      ),
                      icon: Icon(
                        next.lesson.isMedia
                            ? Icons.play_arrow
                            : Icons.menu_book,
                      ),
                      label: Text(
                        position > Duration.zero
                            ? 'Continue at ${clock(position)}'
                            : 'Start lesson',
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _Today extends StatelessWidget {
  const _Today({required this.services});

  final Services services;

  @override
  Widget build(BuildContext context) {
    final store = services.store;
    final text = Theme.of(context).textTheme;
    final today = store.doneToday;
    final left = store.lessonsLeft;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 12, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Today: $today of ${count(store.goal, 'lesson')}',
                    style: text.titleMedium,
                  ),
                ),
                PopupMenuButton<int>(
                  tooltip: 'Change the daily goal',
                  icon: const Icon(Icons.tune),
                  initialValue: store.goal,
                  onSelected: (n) => store.goal = n,
                  itemBuilder: (_) => [
                    for (final n in const [1, 2, 3, 4, 5, 8])
                      PopupMenuItem(
                        value: n,
                        child: Text('${count(n, 'lesson')} a day'),
                      ),
                  ],
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: LinearProgressIndicator(
                value: (today / store.goal).clamp(0, 1),
                minHeight: 6,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              [
                if (store.streak > 1) '${store.streak} days in a row',
                if (left > 0)
                  '${count(left, 'lesson')} left, done by '
                      '${shortDate(store.finishDate)} at this pace',
              ].join(' · '),
            ),
          ],
        ),
      ),
    );
  }
}

class _CourseTile extends StatelessWidget {
  const _CourseTile({
    required this.services,
    required this.course,
    required this.number,
  });

  final Services services;
  final Course course;
  final int number;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = course.lessons.length;
    final done = services.store.doneIn(course.lessons);
    final complete = total > 0 && done == total;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        leading: CircleAvatar(
          backgroundColor: complete
              ? scheme.primary
              : scheme.surfaceContainerHighest,
          foregroundColor: complete ? scheme.onPrimary : scheme.onSurface,
          child: complete ? const Icon(Icons.check) : Text('$number'),
        ),
        title: Text(course.title),
        subtitle: total == 0
            ? Text(
                count(
                  course.sections.expand((s) => s.items).length,
                  'extra file',
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$done of ${count(total, 'lesson')}'),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                    value: done / total,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ],
              ),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) =>
                CourseScreen(services: services, courseId: course.id),
          ),
        ),
      ),
    );
  }
}
