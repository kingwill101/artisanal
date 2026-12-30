import 'dart:io';

import 'package:test/test.dart';

import '../../fixtures/document.dart';

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('editor-fixture-'));
  tearDown(() => temp.deleteSync(recursive: true));

  test('matches the scaling probe across batch boundaries', () {
    for (final lines in [2, 8192, 8193, 8194, 18000]) {
      final file = File('${temp.path}/nested/$lines.txt');
      writeDocumentFixture(file, lines);
      expect(
        file.readAsStringSync(),
        '$fixtureRow\n' * (lines - 1) + fixtureRow,
      );
    }
  });

  test('rejects invalid counts and preserves existing files', () {
    final file = File('${temp.path}/existing.txt');
    expect(() => writeDocumentFixture(file, 1), throwsArgumentError);
    expect(file.existsSync(), isFalse);
    file.writeAsStringSync('edited');
    expect(
      () => writeDocumentFixture(file, 2),
      throwsA(isA<FileSystemException>()),
    );
    expect(file.readAsStringSync(), 'edited');
  });
}
