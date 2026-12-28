/// Checks that packages/entries at this commit is on pub.dev, at the same
/// version and with the same contents: the service is built from the copy in
/// this repo, and every program that reads its entries from the published one.
/// Run from the repo root, on a clean checkout:
///
///   dart run packages/service/tool/check_entries_are_published.dart
///
/// Exits 0 when they are the same, 1 with each difference printed when they
/// are not, and 69 when the version can't be downloaded, which is also what
/// happens when it was never published.
library;

import 'dart:io';
import 'dart:typed_data';

const _package = 'is_docking_station_entries';
const _directory = 'packages/entries';

Future<void> main() async {
  final version = versionIn(
    File('$_directory/pubspec.yaml').readAsStringSync(),
  );
  if (version == null) {
    stderr.writeln('$_directory/pubspec.yaml has no version');
    exitCode = 1;
    return;
  }
  final downloads = Directory.systemTemp.createTempSync('published_entries');
  try {
    final unpacked = await Process.run('dart', [
      'pub',
      'unpack',
      '$_package:$version',
      '--no-resolve',
      '--output=${downloads.path}',
    ]);
    if (unpacked.exitCode != 0) {
      stderr.writeln(
        'cannot download $_package $version, so it may not be published:\n'
        '${unpacked.stderr}',
      );
      exitCode = 69;
      return;
    }
    final published = Directory('${downloads.path}/$_package-$version');
    final differences = differencesBetween(
      here: _read(_directory, await _trackedFiles()),
      published: _read(published.path, [
        for (final file in published.listSync(recursive: true))
          if (file is File) file.path.substring(published.path.length + 1),
      ]),
    );
    if (differences.isEmpty) {
      print('$_directory is $_package $version as published');
      return;
    }
    stderr.writeln('$_directory is not $_package $version as published:');
    differences.forEach(stderr.writeln);
    exitCode = 1;
  } finally {
    downloads.deleteSync(recursive: true);
  }
}

/// The version [pubspec] gives its package; null when it gives none.
String? versionIn(String pubspec) =>
    RegExp(r'^version:\s*(\S+)\s*$', multiLine: true).firstMatch(pubspec)?[1];

/// Whether pub publishes the tracked file at [path]: it leaves out every
/// file and folder whose name starts with a dot.
bool isPublished(String path) =>
    !path.split('/').any((name) => name.startsWith('.'));

/// One line for each file that is only in one of [here] and [published], or
/// has other bytes, by path; empty when they are the same.
List<String> differencesBetween({
  required Map<String, Uint8List> here,
  required Map<String, Uint8List> published,
}) => [
  for (final path in {...here.keys, ...published.keys}.toList()..sort())
    if (switch ((here[path], published[path])) {
          (_?, null) => 'not in the published version',
          (null, _?) => 'only in the published version',
          (final a?, final b?) when !_sameBytes(a, b) => 'differs',
          _ => null,
        }
        case final difference?)
      '  $path: $difference',
];

bool _sameBytes(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Future<List<String>> _trackedFiles() async {
  final listed = await Process.run('git', ['-C', _directory, 'ls-files', '-z']);
  if (listed.exitCode != 0) {
    throw ProcessException('git', ['ls-files'], '${listed.stderr}');
  }
  return [
    for (final path in '${listed.stdout}'.split('\x00'))
      if (path.isNotEmpty && isPublished(path)) path,
  ];
}

Map<String, Uint8List> _read(String directory, List<String> paths) => {
  for (final path in paths) path: File('$directory/$path').readAsBytesSync(),
};
