import 'dart:io';

import 'package:artisanal_editor/src/workspace/editor_file_repository.dart';
import 'package:artisanal_editor/src/workspace/editor_workspace.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('search finds literal matches across files with positions', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-search-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(p.join(sandbox.path, 'a.dart')).writeAsString(
      'void helper() {}\nvoid main() { helper(); helper(); }\n',
    );
    await File(p.join(sandbox.path, 'b.md')).writeAsString(
      '# helper docs\nno match here\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    addTearDown(workspace.dispose);

    expect(await workspace.search(''), isEmpty);

    final results = await workspace.search('helper');
    expect(results, hasLength(4));
    expect(results.map((m) => m.file.name), ['a.dart', 'a.dart', 'a.dart', 'b.md']);
    expect(results[0].line, 0);
    expect(results[0].column, 5);
    expect(results[1].line, 1);
    expect(results[1].column, 14);
    expect(results[2].column, 24);
    expect(results[3].line, 0);
    expect(results[3].column, 2);
    expect(results[3].lineText, '# helper docs');

    // Offsets land on the match in the file document.
    final aText = await File(p.join(sandbox.path, 'a.dart')).readAsString();
    for (final match in results.where((m) => m.file.name == 'a.dart')) {
      expect(aText.substring(match.offset, match.offset + 6), 'helper');
    }
  });

  test('search uses live buffer text and respects the limit', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-search-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'a.dart'),
    ).writeAsString('one\ntwo\nthree\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    addTearDown(workspace.dispose);
    final buffer = await workspace.open(files.single);
    buffer.controller.text = 'draft needle\nneedle needle\n';

    final results = await workspace.search('needle', limit: 2);
    expect(results, hasLength(2));
    expect(results.first.line, 0);

    // openMatch activates the (already open) buffer at the offset.
    final (opened, offset) = await workspace.openMatch(results[1]);
    expect(opened, same(buffer));
    expect(offset, 'draft needle\n'.length);
  });
}
