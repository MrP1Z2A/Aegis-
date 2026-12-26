import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models.dart';
import 'catalog.dart';

class Note {
  const Note({
    required this.id,
    required this.lessonId,
    required this.text,
    required this.created,
    this.at,
  });

  final String id;
  final String lessonId;
  final String text;
  final DateTime created;

  /// The moment in the video this note is about.
  final Duration? at;

  Map<String, dynamic> toJson() => {
    'id': id,
    'lesson': lessonId,
    'text': text,
    'created': created.toIso8601String(),
    'at': at?.inMilliseconds,
  };

  factory Note.fromJson(Map<String, dynamic> json) => Note(
    id: json['id'] as String,
    lessonId: json['lesson'] as String,
    text: json['text'] as String,
    created: DateTime.parse(json['created'] as String),
    at: switch (json['at']) {
      final int ms => Duration(milliseconds: ms),
      _ => null,
    },
  );
}

/// A question you wrote, which comes back at growing intervals.
class ReviewCard {
  const ReviewCard({
    required this.id,
    required this.lessonId,
    required this.question,
    required this.answer,
    required this.due,
    this.step = 0,
  });

  final String id;
  final String lessonId;
  final String question;
  final String answer;
  final DateTime due;

  /// Place in [StudyStore.intervals]; -1 right after it was forgotten.
  final int step;

  ReviewCard scheduled(int step, DateTime due) => ReviewCard(
    id: id,
    lessonId: lessonId,
    question: question,
    answer: answer,
    due: due,
    step: step,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'lesson': lessonId,
    'question': question,
    'answer': answer,
    'due': due.toIso8601String(),
    'step': step,
  };

  factory ReviewCard.fromJson(Map<String, dynamic> json) => ReviewCard(
    id: json['id'] as String,
    lessonId: json['lesson'] as String,
    question: json['question'] as String,
    answer: json['answer'] as String,
    due: DateTime.parse(json['due'] as String),
    step: json['step'] as int,
  );
}

/// The courses and everything you did with them.
class StudyStore extends ChangeNotifier {
  StudyStore(this._file, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  /// Days until a card returns after each success in a row.
  static const intervals = [1, 3, 7, 16, 35, 90];

  final File _file;
  final DateTime Function() _now;

  final Map<String, DriveItem> _roots = {};
  List<Course> _courses = [];
  final Map<String, DateTime> _done = {};
  final Map<String, Note> _notes = {};
  final Map<String, ReviewCard> _cards = {};
  String? _currentCourse;
  int _goal = 2;
  double _speed = 1;
  bool _recall = true;
  Future<void> _saving = Future.value();

  /// In study order.
  List<Course> get courses => List.unmodifiable(_courses);
  List<DriveItem> get roots => List.unmodifiable(_roots.values);
  int get goal => _goal;
  double get speed => _speed;
  bool get recall => _recall;

  set goal(int value) => _set(() => _goal = value);
  set speed(double value) => _set(() => _speed = value);
  set recall(bool value) => _set(() => _recall = value);

  void _set(VoidCallback change) {
    change();
    notifyListeners();
    unawaited(_save());
  }

  // Courses

  /// Adds the courses of [root], or updates them when it was added before.
  /// Progress, notes and your own course order stay.
  void putCourses(DriveItem root, List<Course> found) => _set(() {
    _roots[root.id] = root;
    final fresh = {for (final c in found) c.id: c};
    _courses = [
      for (final c in _courses)
        if (fresh.remove(c.id) case final update?)
          update
        else if (c.rootId != root.id)
          c,
      ...fresh.values,
    ];
  });

  /// Removes a pasted folder with its courses. Notes, questions and progress
  /// are kept, and are back when the folder is added again.
  void removeRoot(String rootId) => _set(() {
    _roots.remove(rootId);
    _courses = _courses.where((c) => c.rootId != rootId).toList();
  });

  void moveCourse(int from, int to) => _set(() {
    final list = [..._courses];
    list.insert(to, list.removeAt(from));
    _courses = list;
  });

  Course? courseOf(String lessonId) {
    bool has(Course c) =>
        c.sections.any((s) => s.items.any((i) => i.id == lessonId));
    final current = _courses.where((c) => c.id == _currentCourse).firstOrNull;
    if (current != null && has(current)) return current;
    return _courses.where(has).firstOrNull;
  }

  void opened(Course course) {
    if (_currentCourse != course.id) _set(() => _currentCourse = course.id);
  }

  /// The first unfinished lesson of the course you are in, or of the first
  /// unfinished course.
  ({Course course, DriveItem lesson})? get upNext {
    final order = [
      ..._courses.where((c) => c.id == _currentCourse),
      ..._courses,
    ];
    for (final course in order) {
      for (final lesson in course.lessons) {
        if (!isDone(lesson.id)) return (course: course, lesson: lesson);
      }
    }
    return null;
  }

  // Progress

  bool isDone(String id) => _done.containsKey(id);

  void setDone(String id, bool done) {
    if (done == isDone(id)) return;
    _set(() => done ? _done[id] = _now() : _done.remove(id));
  }

  int doneIn(Iterable<DriveItem> lessons) =>
      lessons.where((l) => isDone(l.id)).length;

  static DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

  int get doneToday {
    final today = _day(_now());
    return _done.values.where((t) => _day(t) == today).length;
  }

  /// Days in a row with a finished lesson. Today only adds to it.
  int get streak {
    final days = {for (final t in _done.values) _day(t)};
    var day = _day(_now());
    if (!days.contains(day)) day = DateTime(day.year, day.month, day.day - 1);
    var count = 0;
    while (days.contains(day)) {
      count++;
      day = DateTime(day.year, day.month, day.day - 1);
    }
    return count;
  }

  int get lessonsLeft => {
    for (final c in _courses)
      for (final l in c.lessons)
        if (!isDone(l.id)) l.id,
  }.length;

  /// When everything is finished at the daily goal.
  DateTime get finishDate {
    final today = _day(_now());
    final days = max(0, (lessonsLeft / _goal).ceil() - 1);
    return DateTime(today.year, today.month, today.day + days);
  }

  // Notes

  List<Note> notesOf(String lessonId) =>
      _notes.values.where((n) => n.lessonId == lessonId).toList()..sort(
        (a, b) => a.at != null && b.at != null
            ? a.at!.compareTo(b.at!)
            : a.created.compareTo(b.created),
      );

  /// Newest first.
  List<Note> get notes =>
      _notes.values.toList()..sort((a, b) => b.created.compareTo(a.created));

  void addNote(String lessonId, String text, {Duration? at}) => _set(() {
    final id = _newId();
    _notes[id] = Note(
      id: id,
      lessonId: lessonId,
      text: text,
      created: _now(),
      at: at,
    );
  });

  void deleteNote(Note note) => _set(() => _notes.remove(note.id));

  // Review

  List<ReviewCard> cardsOf(String lessonId) =>
      _cards.values.where((c) => c.lessonId == lessonId).toList();

  int get cardCount => _cards.length;

  /// Longest overdue first.
  List<ReviewCard> get due {
    final now = _now();
    return _cards.values.where((c) => !c.due.isAfter(now)).toList()
      ..sort((a, b) => a.due.compareTo(b.due));
  }

  DateTime? get nextDue => _cards.values
      .map((c) => c.due)
      .fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);

  /// A new question first comes back tomorrow.
  void addCard(String lessonId, String question, String answer) => _set(() {
    final id = _newId();
    _cards[id] = ReviewCard(
      id: id,
      lessonId: lessonId,
      question: question,
      answer: answer,
      due: _inDays(1),
    );
  });

  void answerCard(ReviewCard card, {required bool remembered}) => _set(() {
    if (remembered) {
      final step = card.step + 1;
      _cards[card.id] = card.scheduled(
        step,
        _inDays(intervals[min(step, intervals.length - 1)]),
      );
    } else {
      // Due again now, behind the cards that were already waiting.
      _cards[card.id] = card.scheduled(-1, _now());
    }
  });

  void deleteCard(ReviewCard card) => _set(() => _cards.remove(card.id));

  DateTime _inDays(int days) {
    final today = _now();
    return DateTime(today.year, today.month, today.day + days);
  }

  String _newId() =>
      '${_now().microsecondsSinceEpoch.toRadixString(36)}'
      '${Random().nextInt(1 << 30).toRadixString(36)}';

  // Saving

  Map<String, dynamic> _toJson() => {
    'version': 1,
    'roots': [for (final r in _roots.values) r.toJson()],
    'courses': [for (final c in _courses) c.toJson()],
    'done': {for (final e in _done.entries) e.key: e.value.toIso8601String()},
    'notes': [for (final n in _notes.values) n.toJson()],
    'cards': [for (final c in _cards.values) c.toJson()],
    'current': _currentCourse,
    'goal': _goal,
    'speed': _speed,
    'recall': _recall,
  };

  Future<void> load() async {
    if (!await _file.exists()) return;
    try {
      final json = jsonDecode(await _file.readAsString()) as Map;
      _merge(json.cast<String, dynamic>());
      _currentCourse = json['current'] as String?;
      _goal = json['goal'] as int;
      _speed = (json['speed'] as num).toDouble();
      _recall = json['recall'] as bool;
    } catch (e) {
      debugPrint('Could not read the study file: $e');
      await _file.copy('${_file.path}.broken');
    }
    notifyListeners();
  }

  void _merge(Map<String, dynamic> json) {
    // Read all of it before changing anything, so bad data changes nothing.
    List<T> list<T>(String key, T Function(Map<String, dynamic>) read) => [
      for (final e in json[key] as List) read(e as Map<String, dynamic>),
    ];
    final roots = list('roots', DriveItem.fromJson);
    final courses = list('courses', Course.fromJson);
    final notes = list('notes', Note.fromJson);
    final cards = list('cards', ReviewCard.fromJson);
    final done = {
      for (final e in (json['done'] as Map).entries)
        e.key as String: DateTime.parse(e.value as String),
    };

    final known = {for (final c in _courses) c.id};
    for (final r in roots) {
      _roots.putIfAbsent(r.id, () => r);
    }
    _courses = [..._courses, ...courses.where((c) => !known.contains(c.id))];
    for (final n in notes) {
      _notes[n.id] = n;
    }
    for (final c in cards) {
      final mine = _cards[c.id];
      // The copy that is scheduled further ahead was reviewed last.
      if (mine == null || c.due.isAfter(mine.due)) _cards[c.id] = c;
    }
    for (final MapEntry(:key, :value) in done.entries) {
      final mine = _done[key];
      if (mine == null || value.isBefore(mine)) _done[key] = value;
    }
  }

  /// Everything as text, to keep or to move to another device.
  String backup() => jsonEncode(_toJson());

  /// Adds a [backup] to what is here. Throws [FormatException] for any other
  /// text.
  void restore(String text) {
    try {
      final json = jsonDecode(text) as Map<String, dynamic>;
      if (json['version'] != 1) throw const FormatException();
      _merge(json);
    } catch (_) {
      throw const FormatException('That is not an Aegis backup.');
    }
    _set(() {});
  }

  Future<void> _save() => _saving = _saving.then((_) async {
    try {
      final temp = File('${_file.path}.tmp');
      await temp.writeAsString(jsonEncode(_toJson()), flush: true);
      await temp.rename(_file.path);
    } catch (e) {
      debugPrint('Could not save the study file: $e');
    }
  });

  /// Completes when everything so far is on disk.
  Future<void> flush() => _saving;
}
