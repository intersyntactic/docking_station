import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';

import '../tool/check_entries_are_published.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

void main() {
  test('the same files with the same bytes have no difference', () {
    expect(
      differencesBetween(
        here: {'lib/a.dart': _bytes('a')},
        published: {'lib/a.dart': _bytes('a')},
      ),
      isEmpty,
    );
  });

  test('a changed file, a file only here and a file only published are each '
      'named', () {
    expect(
      differencesBetween(
        here: {'lib/a.dart': _bytes('a'), 'lib/new.dart': _bytes('')},
        published: {'lib/a.dart': _bytes('b'), 'lib/old.dart': _bytes('')},
      ),
      [
        '  lib/a.dart: differs',
        '  lib/new.dart: not in the published version',
        '  lib/old.dart: only in the published version',
      ],
    );
  });

  test('pub leaves out what a dot hides, at any depth', () {
    expect(isPublished('.gitignore'), isFalse);
    expect(isPublished('lib/.hidden/a.dart'), isFalse);
    expect(isPublished('lib/a.dart'), isTrue);
  });

  test('reads the package version alone, not a dependency\'s', () {
    expect(
      versionIn('name: x\nversion: 1.2.3\ndependencies:\n  version: 9.9.9\n'),
      '1.2.3',
    );
    expect(versionIn('name: x\n'), isNull);
  });
}
