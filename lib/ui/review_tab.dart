import 'package:flutter/material.dart';

import '../app.dart';
import '../study/catalog.dart';
import 'common.dart';
import 'lesson_screen.dart';

class ReviewTab extends StatefulWidget {
  const ReviewTab({super.key, required this.services});

  final Services services;

  @override
  State<ReviewTab> createState() => _ReviewTabState();
}

class _ReviewTabState extends State<ReviewTab> {
  /// The card whose answer is showing.
  String? _shown;

  @override
  Widget build(BuildContext context) {
    final store = widget.services.store;
    final due = store.due;
    if (due.isEmpty) {
      final next = store.nextDue;
      return next == null
          ? const EmptyState(
              title: 'No questions yet',
              text:
                  'After a lesson, write a question about it. It comes back '
                  'here after 1 day, then 3, 7, 16 and 35, just before you '
                  'would forget it.',
            )
          : EmptyState(
              title: 'All reviewed',
              text:
                  'Next review: ${shortDate(next)}. You have '
                  '${count(store.cardCount, 'question')}.',
            );
    }
    final card = due.first;
    final text = Theme.of(context).textTheme;
    final shown = _shown == card.id;
    final course = store.courseOf(card.lessonId);
    final lesson = course?.sections
        .expand((s) => s.items)
        .where((i) => i.id == card.lessonId)
        .firstOrNull;
    void answer(bool remembered) {
      setState(() => _shown = null);
      store.answerCard(card, remembered: remembered);
    }

    return PageList(
      children: [
        Text('Review', style: text.headlineMedium),
        const SizedBox(height: 4),
        Text('${count(due.length, 'question')} left'),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(card.question, style: text.titleLarge),
                if (shown) ...[
                  const Divider(height: 40),
                  Text(card.answer, style: text.bodyLarge),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (!shown)
          FilledButton(
            onPressed: () => setState(() => _shown = card.id),
            child: const Text('Show answer'),
          )
        else
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => answer(false),
                  child: const Text('Forgot'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: () => answer(true),
                  child: const Text('Remembered'),
                ),
              ),
            ],
          ),
        if (shown && lesson != null) ...[
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Navigator.push(
              context,
              lessonRoute(widget.services, course!, lesson),
            ),
            child: Text('Open ${cleanName(lesson.name)}'),
          ),
        ],
      ],
    );
  }
}
