import 'package:flutter/material.dart';

import '../app.dart';
import '../study/catalog.dart';
import 'common.dart';
import 'lesson_screen.dart';

class NotesTab extends StatefulWidget {
  const NotesTab({super.key, required this.services});

  final Services services;

  @override
  State<NotesTab> createState() => _NotesTabState();
}

class _NotesTabState extends State<NotesTab> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final store = widget.services.store;
    final all = store.notes;
    if (all.isEmpty) {
      return const EmptyState(
        title: 'No notes yet',
        text:
            'Write notes next to a lesson. They all come together here, and '
            'one tap takes you back to that moment in the video.',
      );
    }
    final query = _query.toLowerCase();
    final rows =
        [
          for (final note in all)
            if (store.courseOf(note.lessonId) case final course)
              (
                note: note,
                course: course,
                lesson: course?.sections
                    .expand((s) => s.items)
                    .where((i) => i.id == note.lessonId)
                    .firstOrNull,
              ),
        ].where(
          (r) =>
              r.note.text.toLowerCase().contains(query) ||
              cleanName(r.lesson?.name ?? '').toLowerCase().contains(query),
        );
    return PageList(
      children: [
        Text('Notes', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 12),
        TextField(
          onChanged: (q) => setState(() => _query = q.trim()),
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.search),
            hintText: 'Search your notes',
          ),
        ),
        const SizedBox(height: 8),
        if (rows.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('Nothing found.', textAlign: TextAlign.center),
          ),
        for (final (:note, :course, :lesson) in rows)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            title: Text(note.text),
            subtitle: Text(
              [
                if (lesson != null) cleanName(lesson.name),
                if (note.at != null) clock(note.at!),
                shortDate(note.created),
              ].join(' · '),
            ),
            trailing: lesson == null ? null : const Icon(Icons.chevron_right),
            onTap: lesson == null
                ? null
                : () => Navigator.push(
                    context,
                    lessonRoute(widget.services, course!, lesson, at: note.at),
                  ),
          ),
      ],
    );
  }
}
