import 'package:aegis/models.dart';
import 'package:aegis/study/catalog.dart';
import 'package:flutter_test/flutter_test.dart';

DriveItem file(String name) => DriveItem(id: name, name: name, mimeType: '');
FolderNode folder(
  String name, {
  List<String> files = const [],
  List<FolderNode> folders = const [],
}) => FolderNode(DriveItem(id: name, name: name, mimeType: folderMime), [
  for (final f in files) file(f),
], folders);

void main() {
  List<String> sorted(List<String> names) => [...names]..sort(compareNames);

  test('numbers sort as numbers, whatever the punctuation', () {
    const order = [
      'Welcome.mp4',
      'Lesson 0   Start.mp4',
      'Lesson 1 Part 2 - Why.mp4',
      'Lesson 2 - Part 1.mp4',
      'Lesson 6_ Part 1 Entries.mp4',
      'Lesson 6 Part 2_ Practice.mp4',
      'LESSON~7.mp4',
      'Lesson 10 Part 1.mp4',
      'Lesson 12_ Part 1_Charts.mp4',
      'Placing orders.mp4',
      'Bonus 1.mp4',
    ];
    expect(sorted(order.reversed.toList()), order);
    expect(sorted(['L2b - B.mp4', 'L10.mp4', 'L1_ A.mp4']), [
      'L1_ A.mp4',
      'L2b - B.mp4',
      'L10.mp4',
    ]);
  });

  test('names become readable', () {
    expect(
      cleanName('Lesson 6 Part 2_ Do _ See.mp4'),
      'Lesson 6 Part 2: Do & See',
    );
    expect(
      cleanName('Lesson 12_ Part 1_Charts.mp4'),
      'Lesson 12: Part 1: Charts',
    );
    expect(cleanName('04. Level 1 & 2'), '04. Level 1 & 2');
    expect(courseTitle('01. Trading'), 'Trading');
  });

  test('a folder of courses gives one course each, in order', () {
    final courses = buildCourses(
      folder(
        'All',
        files: ['Log.xlsx'],
        folders: [
          folder('10. Ten', files: ['Lesson 1.mp4']),
          folder('e-Books', files: ['Book.pdf']),
          folder('02. Two', files: ['Lesson 1.mp4']),
          folder('03. Empty'),
        ],
      ),
    );
    expect(courses.map((c) => c.title), ['Two', 'Ten', 'e-Books', 'All']);
    expect(courses.last.lessons, isEmpty);
  });

  test('a folder of lessons is one course', () {
    final course = buildCourses(
      folder(
        'Course',
        files: ['Lesson 3.mp4', 'Lesson 1.mp4', 'Lesson 1.pdf'],
        folders: [
          folder('Lesson 2', files: ['b.mp4', 'a.mp4', 'sheet.xlsx']),
        ],
      ),
    ).single;
    expect(course.lessons.map((l) => l.name), [
      'Lesson 1.mp4',
      'Lesson 1.pdf',
      'a.mp4',
      'b.mp4',
      'Lesson 3.mp4',
    ]);
    expect(course.sections.map((s) => s.title), ['', 'Lesson 2', '']);
    expect(course.sections[1].extras.single.name, 'sheet.xlsx');
  });

  test('small copies of pictures are left out', () {
    final course = buildCourses(
      folder('C', files: ['a.jpg', 'a_thumb.jpg', 'b_thumb.jpg', 'v.mp4']),
    ).single;
    expect(course.sections.single.extras.map((e) => e.name), [
      'a.jpg',
      'b_thumb.jpg',
    ]);
  });
}
