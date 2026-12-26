import 'package:path/path.dart' as p;

import '../models.dart';

/// A folder with everything found below it.
class FolderNode {
  FolderNode(this.folder, this.files, this.folders);

  final DriveItem folder;
  final List<DriveItem> files;
  final List<FolderNode> folders;
}

/// A run of files that belong together: one lesson, or one folder.
class Section {
  const Section(
    this.title,
    this.items, {
    this.optional = false,
    this.missing = const [],
  });

  /// Empty for files directly in the course folder.
  final String title;
  final List<DriveItem> items;

  /// Background material such as an archive, which is not part of the lessons.
  final bool optional;

  /// Parts that the numbering says exist but that are not in the folder.
  final List<int> missing;

  bool _isLesson(DriveItem i) =>
      !optional && i.isLesson && !_archive.hasMatch(i.name);

  Iterable<DriveItem> get lessons => items.where(_isLesson);
  Iterable<DriveItem> get extras => items.where((i) => !_isLesson(i));

  Map<String, dynamic> toJson() => {
    'title': title,
    'items': [for (final i in items) i.toJson()],
    'optional': optional,
    'missing': missing,
  };

  factory Section.fromJson(Map<String, dynamic> json) => Section(
    json['title'] as String,
    [
      for (final i in json['items'] as List)
        DriveItem.fromJson(i as Map<String, dynamic>),
    ],
    optional: json['optional'] as bool? ?? false,
    missing: (json['missing'] as List? ?? const []).cast<int>(),
  );
}

class Course {
  Course({
    required this.id,
    required this.rootId,
    required this.title,
    required this.sections,
  });

  final String id;

  /// The pasted folder this course came from.
  final String rootId;
  final String title;
  final List<Section> sections;

  /// Every lesson in study order.
  late final List<DriveItem> lessons = [for (final s in sections) ...s.lessons];

  Section? sectionOf(String id) =>
      sections.where((s) => s.items.any((i) => i.id == id)).firstOrNull;

  Map<String, dynamic> toJson() => {
    'id': id,
    'rootId': rootId,
    'title': title,
    'sections': [for (final s in sections) s.toJson()],
  };

  factory Course.fromJson(Map<String, dynamic> json) => Course(
    id: json['id'] as String,
    rootId: json['rootId'] as String,
    title: json['title'] as String,
    sections: [
      for (final s in json['sections'] as List)
        Section.fromJson(s as Map<String, dynamic>),
    ],
  );
}

/// A folder of courses gives one course per subfolder; a folder that holds the
/// lessons themselves is a single course.
List<Course> buildCourses(FolderNode root) {
  Course course(FolderNode node, {bool filesOnly = false}) => Course(
    id: node.folder.id,
    rootId: root.folder.id,
    title: courseTitle(node.folder.name),
    sections: filesOnly
        ? [Section('', _studyOrder(node.files))]
        : _sections(node, ''),
  );

  final partNames = RegExp(
    r'^\W*(\d+\W*)?(lesson|module|chapter|section|part|unit|week|day|video|'
    r'tool|resource|material|slide|note|pdf|bonus)',
    caseSensitive: false,
  );
  // "Trading Level 1 & 2" with a full course in each folder is two courses.
  List<Course> split(FolderNode node) {
    final separate =
        node.files.isEmpty &&
        node.folders.length > 1 &&
        node.folders.every(
          (f) => f.folders.isNotEmpty && !partNames.hasMatch(f.folder.name),
        );
    if (!separate) return [course(node)];
    final folders = [...node.folders]
      ..sort((a, b) => compareNames(a.folder.name, b.folder.name));
    return [for (final f in folders) course(f)];
  }

  final parts = root.folders
      .where((f) => partNames.hasMatch(f.folder.name))
      .length;
  final single =
      root.folders.isEmpty ||
      parts * 2 > root.folders.length ||
      root.files.any((f) => f.isMedia);
  if (single) return [course(root)];

  final folders = [...root.folders]
    ..sort((a, b) => compareNames(a.folder.name, b.folder.name));
  return [
    for (final f in folders) ...split(f),
    if (root.files.isNotEmpty) course(root, filesOnly: true),
  ].where((c) => c.sections.any((s) => s.items.isNotEmpty)).toList();
}

/// Walks files and subfolders together in name order, so that "Lesson 2" the
/// folder comes between "Lesson 1.mp4" and "Lesson 3.mp4".
List<Section> _sections(FolderNode node, String title) {
  if (node.files.any((f) => f.name == 'messages.html')) {
    return [_chatExport(node, title)];
  }
  if (_archive.hasMatch(node.folder.name)) {
    return [
      Section(title, _studyOrder(_allFiles(node).toList()), optional: true),
    ];
  }

  // Many courses keep the videos in one folder and the handouts in another.
  // Put them back together, lesson by lesson.
  final kinds = node.folders
      .where((f) => _kindFolder.hasMatch(f.folder.name))
      .toList();
  if (kinds.length + (node.files.isEmpty ? 0 : 1) > 1) {
    return [
      ..._byLesson([...node.files, for (final k in kinds) ...k.files], title),
      for (final f in [
        ...node.folders.where((f) => !kinds.contains(f)),
        for (final k in kinds) ...k.folders,
      ]..sort((a, b) => compareNames(a.folder.name, b.folder.name)))
        ..._sections(f, _join(title, cleanName(f.folder.name))),
    ];
  }
  if (node.folders.isEmpty && node.files.isNotEmpty) {
    // The number of the course itself, as in "07. Charts", is no lesson.
    if (title.isNotEmpty && _number(node.folder.name) != null) {
      final items = _lessonOrder(node.files);
      return [Section(title, items, missing: _missing(items))];
    }
    if (node.files.any((f) => f.isMedia) && node.files.any((f) => f.isPdf)) {
      return _byLesson(node.files, title);
    }
  }

  final sections = <Section>[];
  var run = <DriveItem>[];
  void close() {
    if (run.isNotEmpty) sections.add(Section(title, run));
    run = [];
  }

  final folders = [...node.folders]
    ..sort((a, b) => compareNames(a.folder.name, b.folder.name));
  final files = _studyOrder(node.files);
  // A folder around everything else adds nothing to the title.
  final wrapper = files.isEmpty && folders.length == 1;
  var i = 0;
  for (final folder in folders) {
    while (i < files.length &&
        compareNames(files[i].name, folder.folder.name) <= 0) {
      run.add(files[i++]);
    }
    close();
    final name = cleanName(folder.folder.name);
    sections.addAll(_sections(folder, wrapper ? title : _join(title, name)));
  }
  run.addAll(files.skip(i));
  close();
  return sections;
}

List<DriveItem> _studyOrder(List<DriveItem> files) {
  final names = {for (final f in files) f.name.toLowerCase()};
  return files
      // Chat exports keep a small "_thumb" copy next to each picture.
      .where(
        (f) =>
            !f.name.startsWith('.') &&
            (!f.name.contains('_thumb.') ||
                !names.contains(
                  f.name.toLowerCase().replaceFirst('_thumb.', '.'),
                )),
      )
      .toList()
    ..sort((a, b) {
      final byName = compareNames(a.name, b.name);
      if (byName != 0) return byName;
      if (a.isMedia != b.isMedia) return a.isMedia ? -1 : 1;
      return a.name.compareTo(b.name);
    });
}

final _archive = RegExp(r'\barchived?\b', caseSensitive: false);

/// Folders named after a kind of file instead of a subject.
final _kindFolder = RegExp(
  r'^\W*(\d+\W*)?(videos?|audios?|tools?|resources?|materials?|slides?|pdfs?|'
  r'notes?|handouts?|documents?|worksheets?|downloads?)\W*$',
  caseSensitive: false,
);

String _join(String title, String name) =>
    title.isEmpty ? name : '$title › $name';

Iterable<DriveItem> _allFiles(FolderNode node) => [
  ...node.files,
  for (final f in node.folders) ..._allFiles(f),
];

/// An exported chat holds thousands of loose pictures. Its documents and
/// videos are listed; the rest is one tap away in Google Drive.
Section _chatExport(FolderNode node, String title) => Section(title, [
  node.folder,
  ..._studyOrder([
    for (final f in _allFiles(node))
      if (f.isLesson) f,
  ]),
], optional: true);

typedef _Number = ({String label, int lesson, int end});

/// The lesson a name belongs to: "3) Charts", "FX1-L3-Charts", "Lesson 3
/// Part 2" and "cd3" all say 3.
_Number? _number(String name) {
  final lead = RegExp(r'^\s*(\d{1,3})\s*[).-]').firstMatch(name);
  if (lead != null) {
    return (label: 'Lesson', lesson: int.parse(lead[1]!), end: lead.end);
  }
  final m = RegExp(
    r'(?<![a-z])(lesson|module|chapter|week|day|unit|class|session)'
    r'[\s_.-]*(\d{1,3})(?!\d)|(cd)\s*(\d{1,3})(?!\d)|'
    r'(?<![a-z])l(\d{1,3})(?!\d)',
    caseSensitive: false,
  ).firstMatch(name);
  if (m == null) return null;
  final word = m[1] ?? 'lesson';
  return (
    label: m[3] != null
        ? 'CD'
        : '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}',
    lesson: int.parse(m[2] ?? m[4] ?? m[5]!),
    end: m.end,
  );
}

/// The 2 in "Lesson 6 Part 2", "L6.2" and the shortened "LESSON~2".
int? _part(String name) {
  final stem = _stem(name);
  final number = _number(stem);
  final m = number == null
      ? RegExp(r'~(\d+)$').firstMatch(stem)
      : RegExp(
          r'^(?:[\s_.:-]*part\s*|\.)(\d+)',
          caseSensitive: false,
        ).firstMatch(stem.substring(number.end));
  return m == null ? null : int.parse(m[1]!);
}

/// The files of one lesson: first what you watch, by part, then what you read.
List<DriveItem> _lessonOrder(Iterable<DriveItem> files) {
  int kind(DriveItem f) => f.isMedia
      ? 0
      : f.isPdf
      ? 1
      : 2;
  final seen = <String>{};
  return _studyOrder([
    // The same handout is sometimes in both folders.
    for (final f in files)
      if (seen.add('${kind(f)} ${cleanName(f.name).toLowerCase()}')) f,
  ])..sort((a, b) {
    final byKind = kind(a) - kind(b);
    if (byKind != 0) return byKind;
    final x = _part(a.name), y = _part(b.name);
    if (x != y) return x == null ? 1 : (y == null ? -1 : x - y);
    return compareNames(a.name, b.name);
  });
}

List<int> _missing(List<DriveItem> items) {
  final parts = {
    for (final i in items)
      if (i.isMedia) ?_part(i.name),
  };
  final last = parts.fold(0, (a, b) => a > b ? a : b);
  return [
    for (var n = 1; n < last; n++)
      if (!parts.contains(n)) n,
  ];
}

/// One section per lesson number, and everything without a number at the end.
List<Section> _byLesson(List<DriveItem> files, String title) {
  final lessons = <int, List<DriveItem>>{};
  final labels = <int, String>{};
  final rest = <DriveItem>[];
  for (final f in files) {
    final number = _number(f.name);
    if (number == null) {
      rest.add(f);
    } else {
      lessons.putIfAbsent(number.lesson, () => []).add(f);
      labels[number.lesson] ??= number.label;
    }
  }
  final more = _lessonOrder(rest);
  return [
    for (final n in lessons.keys.toList()..sort())
      if (_lessonOrder(lessons[n]!) case final items)
        Section(
          _join(title, ['${labels[n]} $n', ?_topic(items)].join(': ')),
          items,
          missing: _missing(items),
        ),
    if (more.isNotEmpty)
      Section(lessons.isEmpty ? title : _join(title, 'More'), more),
  ];
}

/// Videos are often called just "Lesson 3 Part 1", so the subject comes from
/// the handout.
String? _topic(List<DriveItem> items) {
  for (final i in items) {
    if (!i.isPdf || _archive.hasMatch(i.name)) continue;
    final stem = _stem(i.name);
    var text = stem.substring(_number(stem)!.end);
    // "L2a", "L2b": several subjects in one lesson.
    if (RegExp(r'^[a-z]\b', caseSensitive: false).hasMatch(text)) return null;
    if (_number(text) case final again?) text = text.substring(again.end);
    if (!text.trim().contains(' ')) text = text.replaceAll('-', ' ');
    text = cleanName(
      text
          .replaceFirst(RegExp(r'^\.\d+'), '')
          .replaceAll(RegExp(r'\[.*?\]|\(\d+\)|\b\d{6,8}$'), '')
          .replaceFirst(RegExp(r'^[\s_.:-]+'), ''),
    );
    if (RegExp('[A-Za-z]{3}').hasMatch(text)) return text;
  }
  return null;
}

/// Compares names the way a person numbers lessons: 2 comes before 10,
/// punctuation does not matter, introductions go first and bonuses last.
int compareNames(String a, String b) {
  final x = _tokens(a), y = _tokens(b);
  final rank = _rank(x) - _rank(y);
  if (rank != 0) return rank;
  for (var i = 0; i < x.length && i < y.length; i++) {
    final m = BigInt.tryParse(x[i]), n = BigInt.tryParse(y[i]);
    final c = m != null && n != null
        ? m.compareTo(n)
        : m != null
        ? -1
        : n != null
        ? 1
        : x[i].compareTo(y[i]);
    if (c != 0) return c;
  }
  return x.length - y.length;
}

List<String> _tokens(String name) => [
  for (final m in RegExp(
    r'\d+|[^\W\d_]+',
    unicode: true,
  ).allMatches(_stem(name).toLowerCase()))
    m[0]!,
];

int _rank(List<String> tokens) => switch (tokens.firstOrNull) {
  'intro' || 'introduction' || 'welcome' || 'start' || 'readme' => 0,
  'bonus' || 'bonuses' || 'appendix' || 'extra' || 'extras' => 2,
  _ => 1,
};

/// The name without its file extension. "01. Forex" has none.
String _stem(String name) =>
    RegExp(r'^\.[A-Za-z][A-Za-z0-9]{1,4}$').hasMatch(p.extension(name))
    ? p.basenameWithoutExtension(name)
    : name;

/// A file or folder name made readable: "Lesson 6 Part 1 Entries _ Exits.mp4"
/// becomes "Lesson 6 Part 1 Entries & Exits".
String cleanName(String name) {
  // Names that Windows once shortened to 8 characters.
  final short = RegExp(r'^(\w+)~(\d+)\.(\w+)$').firstMatch(name);
  if (short != null) {
    if (short[3]!.toLowerCase() == 'pdf') {
      return short[2] == '1' ? 'Slides' : 'Slides ${short[2]}';
    }
    if (short[1]!.toLowerCase() == 'lesson') return 'Part ${short[2]}';
  }
  final text = _stem(name)
      .replaceAll(' _ ', ' & ')
      .replaceAllMapped(RegExp(r'(\w)_\s*(?=\S)'), (m) {
        final before = m[1]!;
        return RegExp(r'\d').hasMatch(before) ? '$before: ' : '$before ';
      })
      .replaceAll(RegExp(r'[_~]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return text.isEmpty ? name : text;
}

/// Folder numbering such as "03. " is left out; the list shows the order.
String courseTitle(String name) {
  final text = cleanName(name);
  final bare = text.replaceFirst(RegExp(r'^\d+\s*[.)-]\s*'), '');
  return bare.isEmpty ? text : bare;
}
