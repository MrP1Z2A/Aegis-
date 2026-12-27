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

  test('handouts go next to the videos of their lesson', () {
    final course = buildCourses(
      folder(
        'Course',
        folders: [
          folder(
            'Tools',
            files: [
              '(Archived) X1 Lesson 2 - Old.pdf',
              'X1-L1-Getting-Started.pdf',
              'X1-L2-The Trend.pdf',
              'Lesson 2.1 Scripts.zip',
              'Summary.pdf',
              '.DS_Store',
            ],
            folders: [
              folder('Newsletter (Archived Content)', files: ['May.pdf']),
            ],
          ),
          folder(
            'Video',
            files: [
              'Webinar 9 Feb.mp4',
              'L10.1_Last.mp4',
              'L2.3_Trend.mp4',
              'L2.1_Trend.mp4',
              'L1.1_Intro.mp4',
            ],
          ),
        ],
      ),
    ).single;
    expect(course.sections.map((s) => s.title), [
      'Lesson 1: Getting Started',
      'Lesson 2: The Trend',
      'Lesson 10',
      'More',
      'Newsletter (Archived Content)',
    ]);
    expect(course.lessons.map((l) => l.name), [
      'L1.1_Intro.mp4',
      'X1-L1-Getting-Started.pdf',
      'L2.1_Trend.mp4',
      'L2.3_Trend.mp4',
      'X1-L2-The Trend.pdf',
      'L10.1_Last.mp4',
      'Webinar 9 Feb.mp4',
      'Summary.pdf',
    ]);
    expect(course.sections[1].missing, [2]);
    expect(course.sections[1].extras, hasLength(2));
    final copy = Course.fromJson(course.toJson());
    expect(copy.lessons, hasLength(8));
    expect(copy.sections[1].missing, [2]);
  });

  test('parts come in order inside a lesson folder', () {
    final course = buildCourses(
      folder(
        'Course',
        folders: [
          folder(
            'Lesson 5 Signals',
            files: ['Handout.pdf', 'LESSON~2.mp4', 'Lesson 5 Part 1_ A.mp4'],
          ),
          folder('Lesson 6', files: ['SLIDES~1.PDF', 'LESSON~1.mp4']),
        ],
      ),
    ).single;
    expect(course.lessons.map((l) => cleanName(l.name)), [
      'Lesson 5 Part 1: A',
      'Part 2',
      'Handout',
      'Part 1',
      'Slides',
    ]);
  });

  test('levels with their own lessons are separate courses', () {
    FolderNode level(int n) => folder(
      'Level $n',
      folders: [
        folder('Tools', files: ['Lesson 1.pdf']),
        folder('Video', files: ['Lesson 1.mp4']),
      ],
    );
    final courses = buildCourses(
      folder(
        'All',
        folders: [
          folder('1. Charts Level 1 & 2', folders: [level(2), level(1)]),
          folder(
            '2. Basics',
            files: ['cd2.mp3', 'cd1.mp3', 'CD01 - Start.pdf'],
          ),
        ],
      ),
    );
    expect(courses.map((c) => c.title), ['Level 1', 'Level 2', 'Basics']);
    expect(courses.last.sections.map((s) => s.title), ['CD 1: Start', 'CD 2']);
    expect(courses.last.lessons.first.name, 'cd1.mp3');
  });

  test('an exported chat does not become lessons', () {
    final course = buildCourses(
      folder(
        'Course',
        files: ['Lesson 1.mp4'],
        folders: [
          folder(
            'Chat',
            files: ['messages.html'],
            folders: [
              folder('photos', files: ['1.jpg', '2.jpg']),
              folder('files', files: ['Report.pdf']),
            ],
          ),
        ],
      ),
    ).single;
    expect(course.lessons.map((l) => l.name), ['Lesson 1.mp4']);
    final chat = course.sections.firstWhere((s) => s.title == 'Chat');
    expect(chat.extras.map((e) => e.name), ['Chat', 'Report.pdf']);
  });

  test('scripts are not videos', () {
    const script = DriveItem(id: '1', name: 'a.ts', mimeType: 'text/plain');
    const video = DriveItem(id: '2', name: 'a.TS', mimeType: 'video/mp2t');
    expect(script.isVideo, isFalse);
    expect(video.isVideo, isTrue);
    expect(file('a.mp3').isLesson, isTrue);
  });
}
