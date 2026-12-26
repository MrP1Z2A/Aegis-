import 'package:path/path.dart' as p;

import '../models.dart';

/// A folder with everything found below it.
class FolderNode {
  FolderNode(this.folder, this.files, this.folders);

  final DriveItem folder;
  final List<DriveItem> files;
  final List<FolderNode> folders;
}

/// A run of files that belong together, usually one folder.
class Section {
  const Section(this.title, this.items);

  /// Empty for files directly in the course folder.
  final String title;
  final List<DriveItem> items;

  Iterable<DriveItem> get lessons => items.where((i) => i.isLesson);
  Iterable<DriveItem> get extras => items.where((i) => !i.isLesson);

  Map<String, dynamic> toJson() => {
    'title': title,
    'items': [for (final i in items) i.toJson()],
  };

  factory Section.fromJson(Map<String, dynamic> json) =>
      Section(json['title'] as String, [
        for (final i in json['items'] as List)
          DriveItem.fromJson(i as Map<String, dynamic>),
      ]);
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
  final parts = root.folders
      .where((f) => partNames.hasMatch(f.folder.name))
      .length;
  final single =
      root.folders.isEmpty ||
      parts * 2 > root.folders.length ||
      root.files.any((f) => f.isVideo);
  if (single) return [course(root)];

  final folders = [...root.folders]
    ..sort((a, b) => compareNames(a.folder.name, b.folder.name));
  return [
    for (final f in folders) course(f),
    if (root.files.isNotEmpty) course(root, filesOnly: true),
  ].where((c) => c.sections.any((s) => s.items.isNotEmpty)).toList();
}

/// Walks files and subfolders together in name order, so that "Lesson 2" the
/// folder comes between "Lesson 1.mp4" and "Lesson 3.mp4".
List<Section> _sections(FolderNode node, String title) {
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
    sections.addAll(
      _sections(
        folder,
        wrapper
            ? title
            : title.isEmpty
            ? name
            : '$title › $name',
      ),
    );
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
            !f.name.contains('_thumb.') ||
            !names.contains(f.name.toLowerCase().replaceFirst('_thumb.', '.')),
      )
      .toList()
    ..sort((a, b) {
      final byName = compareNames(a.name, b.name);
      if (byName != 0) return byName;
      if (a.isVideo != b.isVideo) return a.isVideo ? -1 : 1;
      return a.name.compareTo(b.name);
    });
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
