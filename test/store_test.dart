import 'dart:io';

import 'package:aegis/models.dart';
import 'package:aegis/study/catalog.dart';
import 'package:aegis/study/store.dart';
import 'package:flutter_test/flutter_test.dart';

DriveItem video(String id) =>
    DriveItem(id: id, name: '$id.mp4', mimeType: 'video/mp4');
const root = DriveItem(id: 'root', name: 'Root', mimeType: folderMime);
Course course(String id, List<String> lessons) => Course(
  id: id,
  rootId: 'root',
  title: id,
  sections: [Section('', lessons.map(video).toList())],
);

void main() {
  late Directory dir;
  var now = DateTime(2026, 3, 1, 9);
  final stores = <StudyStore>[];
  StudyStore open([String name = 'study.json']) {
    final store = StudyStore(File('${dir.path}/$name'), now: () => now);
    stores.add(store);
    return store;
  }

  setUp(() async {
    now = DateTime(2026, 3, 1, 9);
    dir = await Directory.systemTemp.createTemp('aegis_store');
  });
  tearDown(() async {
    // Windows does not delete a file that is still being written.
    await Future.wait(stores.map((s) => s.flush()));
    stores.clear();
    await dir.delete(recursive: true);
  });

  test('up next follows the order, starting with the open course', () {
    final a = course('a', ['a1', 'a2']), b = course('b', ['b1']);
    final store = open()..putCourses(root, [a, b]);
    expect(store.upNext!.lesson.id, 'a1');
    store.setDone('a1', true);
    expect(store.upNext!.lesson.id, 'a2');
    store.opened(b);
    expect(store.upNext!.lesson.id, 'b1');
    store.setDone('b1', true);
    expect(store.upNext!.lesson.id, 'a2');
    store.setDone('a2', true);
    expect(store.upNext, isNull);
  });

  test('checking for new lessons keeps progress and course order', () {
    final store = open()
      ..putCourses(root, [
        course('a', ['a1']),
        course('b', ['b1']),
      ])
      ..moveCourse(1, 0)
      ..setDone('a1', true)
      ..putCourses(root, [
        course('a', ['a1', 'a2']),
        course('b', ['b1']),
        course('c', ['c1']),
      ]);
    expect(store.courses.map((c) => c.id), ['b', 'a', 'c']);
    expect(store.doneIn(store.courses[1].lessons), 1);
    store.putCourses(root, [
      course('a', ['a1']),
    ]);
    expect(store.courses.map((c) => c.id), ['a']);
  });

  test('streak, daily goal and finish date', () {
    final store = open()
      ..putCourses(root, [
        course('a', [...'123456'.split('')]),
      ]);
    store.setDone('1', true);
    now = DateTime(2026, 3, 2, 23);
    expect(store.streak, 1);
    store.setDone('2', true);
    expect(store.streak, 2);
    expect(store.doneToday, 1);
    // 4 left at 2 a day: today and tomorrow.
    expect(store.finishDate, DateTime(2026, 3, 3));
    now = DateTime(2026, 3, 4);
    expect(store.streak, 0);
  });

  test('questions return at growing intervals and restart when forgotten', () {
    final store = open()..addCard('a1', 'Q', 'A');
    expect(store.due, isEmpty);
    now = DateTime(2026, 3, 2);
    store.answerCard(store.due.single, remembered: true);
    expect(store.nextDue, DateTime(2026, 3, 5));
    now = DateTime(2026, 3, 5, 8);
    store.answerCard(store.due.single, remembered: false);
    expect(store.due, hasLength(1));
    store.answerCard(store.due.single, remembered: true);
    expect(store.nextDue, DateTime(2026, 3, 6));
    for (var i = 0; i < 9; i++) {
      now = store.nextDue!;
      store.answerCard(store.due.single, remembered: true);
    }
    expect(store.nextDue!.difference(now).inHours, closeTo(90 * 24, 1));
  });

  test('everything survives a restart', () async {
    final store = open()
      ..putCourses(root, [
        course('a', ['a1']),
      ])
      ..setDone('a1', true)
      ..addNote('a1', 'note', at: const Duration(seconds: 5))
      ..addCard('a1', 'Q', 'A')
      ..goal = 5
      ..speed = 1.5
      ..recall = false;
    await store.flush();
    final again = open();
    await again.load();
    expect(again.backup(), store.backup());
    expect(again.notesOf('a1').single.at, const Duration(seconds: 5));
  });

  test('a backup merges into another device', () {
    final phone = open('phone')
      ..putCourses(root, [
        course('a', ['a1', 'a2']),
      ])
      ..setDone('a1', true)
      ..addNote('a1', 'from phone');
    final pc = open('pc')
      ..setDone('a2', true)
      ..addNote('a2', 'from pc')
      ..restore(phone.backup());
    expect(pc.courses, hasLength(1));
    expect(pc.isDone('a1') && pc.isDone('a2'), isTrue);
    expect(pc.notes, hasLength(2));
    final before = pc.backup();
    expect(() => pc.restore('{"version":1}'), throwsFormatException);
    expect(() => pc.restore('hello'), throwsFormatException);
    expect(pc.backup(), before);
  });
}
