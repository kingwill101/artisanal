import 'dart:async';
import 'dart:io';

import 'package:artisanal/editor_core.dart'
    show
        EditorCommandIds,
        TextDecorationRange,
        TextDiagnosticSeverity,
        TextDocument,
        TextPositionDiagnosticRange;
import 'package:artisanal_editor/artisanal_editor.dart';
import 'package:artisanal_editor/src/lsp/generic_language_service.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../lsp/fake_language_server_process.dart';

void main() {
  late Directory sandbox;
  const repository = EditorFileRepository();

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('artisanal-workspace-');
  });

  tearDown(() async {
    if (await sandbox.exists()) {
      await sandbox.delete(recursive: true);
    }
  });

  test('keeps buffers alive across tabs and persists active edits', () async {
    final firstPath = p.join(sandbox.path, 'first.dart');
    final secondPath = p.join(sandbox.path, 'second.dart');
    await File(firstPath).writeAsString('// TODO: first\n');
    await File(secondPath).writeAsString('void second() {}\n');
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    addTearDown(workspace.dispose);

    final first = await workspace.open(files.first);
    expect(first.controller.diagnostics, hasLength(1));
    first.controller.insertText('// changed');
    expect(first.isDirty, isTrue);

    final second = await workspace.open(files.last);
    expect(workspace.activeBuffer, same(second));
    workspace.activate(first);
    expect(workspace.activeBuffer, same(first));
    expect(first.controller.text, contains('// changed'));

    await workspace.saveActive();
    expect(first.isDirty, isFalse);
    expect(await File(firstPath).readAsString(), contains('// changed'));
  });

  test('pattern diagnostics settle once after a rapid edit burst', () async {
    final path = p.join(sandbox.path, 'main.dart');
    await File(path).writeAsString('clean\n');
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    addTearDown(workspace.dispose);

    final buffer = await workspace.open(files.single);
    expect(buffer.controller.diagnostics, isEmpty);

    // Rapid successive edits with no settle in between: pattern
    // diagnostics stay at the previous state synchronously instead
    // of rescanning the whole text per keystroke.
    buffer.controller.text = 'clean\n// TODO one\n';
    buffer.controller.text = 'clean\n// TODO one\n// FIXME two\n';
    buffer.controller.text =
        'clean\n// TODO one\n// FIXME two\n// HACK three\n';
    expect(buffer.controller.diagnostics, isEmpty);

    // After the debounce settles, diagnostics match a direct scan
    // of the final text.
    final expectedText = buffer.controller.text;
    final expected = [
      for (final pattern in ['TODO', 'FIXME', 'HACK'])
        (
          code: pattern,
          start: expectedText.indexOf(pattern),
          end: expectedText.indexOf(pattern) + pattern.length,
        ),
    ];
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (true) {
      final actual = [
        for (final d in buffer.controller.diagnostics)
          (code: d.code, start: d.startOffset, end: d.endOffset),
      ];
      if (actual.length == expected.length &&
          actual.every((d) => expected.contains(d))) {
        break;
      }
      if (DateTime.now().isAfter(deadline)) {
        fail('Pattern diagnostics did not settle: $actual != $expected');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(
      buffer.controller.diagnostics.map((d) => d.severity).toList(),
      [
        TextDiagnosticSeverity.warning,
        TextDiagnosticSeverity.error,
        TextDiagnosticSeverity.info,
      ],
    );
  });

  test('opening a file does not create an undo step', () async {
    final path = p.join(sandbox.path, 'main.dart');
    const contents = 'void main() {}\n';
    await File(path).writeAsString(contents);
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    addTearDown(workspace.dispose);

    final buffer = await workspace.open(files.single);

    expect(buffer.controller.canUndo, isFalse);
    buffer.controller.dispatch(EditorCommandIds.undo);
    expect(buffer.controller.text, contents);
    expect(buffer.isDirty, isFalse);
  });

  test('keeps edits made during a save dirty', () async {
    final path = p.join(sandbox.path, 'main.dart');
    await File(path).writeAsString('initial');
    final repository = _DelayedWriteRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    addTearDown(workspace.dispose);
    final buffer = await workspace.open(files.single);
    buffer.controller.insertText(' first');

    final saving = workspace.save(buffer);
    await repository.waitForWriteCount(1);
    buffer.controller.insertText(' second');
    repository.complete(0);
    await saving;

    expect(await File(path).readAsString(), 'initial first');
    expect(buffer.controller.text, 'initial first second');
    expect(buffer.isDirty, isTrue);
  });

  test('serializes saves so older snapshots cannot win', () async {
    final path = p.join(sandbox.path, 'main.dart');
    await File(path).writeAsString('initial');
    final repository = _DelayedWriteRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    addTearDown(workspace.dispose);
    final buffer = await workspace.open(files.single);
    buffer.controller.insertText(' first');

    final firstSave = workspace.save(buffer);
    await repository.waitForWriteCount(1);
    buffer.controller.insertText(' second');
    final secondSave = workspace.save(buffer);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(repository.writes, hasLength(1));

    repository.complete(0);
    await firstSave;
    await repository.waitForWriteCount(2);
    expect(repository.writes[1].contents, 'initial first second');
    repository.complete(1);
    await secondSave;

    expect(await File(path).readAsString(), 'initial first second');
    expect(buffer.isDirty, isFalse);
  });

  test(
    'publishes app-provided syntax decorations on an independent layer',
    () async {
      final path = p.join(sandbox.path, 'main.dart');
      await File(path).writeAsString('void main() {}\n');
      final files = await repository.discover(sandbox.path);
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
        syntaxHighlighter: const _FakeSyntaxHighlighter(),
      );
      addTearDown(workspace.dispose);

      final buffer = await workspace.open(files.single);
      await Future<void>.delayed(Duration.zero);

      final decorations = buffer.controller.decorationsForLayer(
        'artisanal-editor.tree-sitter',
      );
      expect(decorations, hasLength(1));
      expect(decorations.single.styleKey, 'syntax.keyword');
    },
  );

  test(
    'edits shift syntax decorations and keep diagnostics until republish',
    () async {
      final path = p.join(sandbox.path, 'main.dart');
      await File(path).writeAsString('void main() {}\n');
      final files = await repository.discover(sandbox.path);
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
        syntaxHighlighter: const _FakeSyntaxHighlighter(),
      );
      addTearDown(workspace.dispose);

      final buffer = await workspace.open(files.single);
      await Future<void>.delayed(Duration.zero);
      buffer.setLanguageDiagnostics(const [
        TextPositionDiagnosticRange(
          startLine: 0,
          startColumn: 5,
          endLine: 0,
          endColumn: 9,
          severity: TextDiagnosticSeverity.warning,
          message: 'unused',
        ),
      ]);
      expect(buffer.controller.diagnostics, hasLength(1));

      // Insert two graphemes at the start (through the command
      // path real typing uses): the 0..4 keyword range shifts to
      // 2..6 instead of going stale until the reparse.
      buffer.controller.setCursor(0, 0);
      buffer.controller.dispatch(
        EditorCommandIds.insertText,
        argument: 'ab',
      );
      final shifted = buffer.controller.decorationsForLayer(
        'artisanal-editor.tree-sitter',
      );
      expect(shifted, hasLength(1));
      expect(shifted.single.startOffset, 2);
      expect(shifted.single.endOffset, 6);
      // Diagnostics are kept (not cleared) until the server
      // republishes, so underlines don't flicker per keystroke.
      expect(buffer.controller.diagnostics, hasLength(1));
    },
  );
  test(
    'edits keep unchanged prefix decoration ranges identical when shifting',
    () async {
      final path = p.join(sandbox.path, 'main.dart');
      await File(path).writeAsString('void main() { foo(); }\n');
      final files = await repository.discover(sandbox.path);
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
        syntaxHighlighter: const _TwoRangeSyntaxHighlighter(),
      );
      addTearDown(workspace.dispose);

      final buffer = await workspace.open(files.single);
      await Future<void>.delayed(Duration.zero);
      final before = buffer.controller.decorationsForLayer(
        'artisanal-editor.tree-sitter',
      );
      expect(before, hasLength(2));

      // Insert between the ranges: the first (0..4) is before the
      // edit and keeps its instance; the second shifts by +2.
      buffer.controller.setCursor(0, 10);
      buffer.controller.dispatch(EditorCommandIds.insertText, argument: 'ab');
      final after = buffer.controller.decorationsForLayer(
        'artisanal-editor.tree-sitter',
      );
      expect(after, hasLength(2));
      expect(after[0], same(before[0]));
      expect(after[0].startOffset, 0);
      expect(after[0].endOffset, 4);
      expect(after[1], isNot(same(before[1])));
      expect(after[1].startOffset, 16);
      expect(after[1].endOffset, 19);
    },
  );

  test(
    'edits after every decoration range leave all instances identical',
    () async {
      final path = p.join(sandbox.path, 'main.dart');
      await File(path).writeAsString('void main() { foo(); }\n');
      final files = await repository.discover(sandbox.path);
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
        syntaxHighlighter: const _TwoRangeSyntaxHighlighter(),
      );
      addTearDown(workspace.dispose);

      final buffer = await workspace.open(files.single);
      await Future<void>.delayed(Duration.zero);
      final before = buffer.controller.decorationsForLayer(
        'artisanal-editor.tree-sitter',
      );
      expect(before, hasLength(2));

      // Insert after both ranges: nothing shifts, so the layer is
      // left with the very same range instances.
      buffer.controller.setCursor(0, 20);
      buffer.controller.dispatch(EditorCommandIds.insertText, argument: 'ab');
      final after = buffer.controller.decorationsForLayer(
        'artisanal-editor.tree-sitter',
      );
      expect(after, hasLength(2));
      for (var i = 0; i < before.length; i++) {
        expect(after[i], same(before[i]));
      }
      expect(after.map((r) => (r.startOffset, r.endOffset)).toList(), [
        (0, 4),
        (14, 17),
      ]);
    },
  );

  test('createFile creates nested files and refreshes discovery', () async {
    final path = p.join(sandbox.path, 'main.dart');
    await File(path).writeAsString('void main() {}\n');
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    addTearDown(workspace.dispose);

    final entry = await workspace.createFile('lib/deep/new.dart');
    expect(await File(entry.path).readAsString(), '');
    expect(entry.relativePath, 'lib/deep/new.dart');
    expect(workspace.files.map((f) => f.relativePath), contains('lib/deep/new.dart'));

    await expectLater(
      workspace.createFile('lib/deep/new.dart'),
      throwsStateError,
    );
    await expectLater(
      workspace.createFile('../escape.dart'),
      throwsArgumentError,
    );
  });

  test('renameFile moves the open buffer identity', () async {
    final path = p.join(sandbox.path, 'main.dart');
    await File(path).writeAsString('void main() {}\n');
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    addTearDown(workspace.dispose);
    final buffer = await workspace.open(files.single);

    final entry = await workspace.renameFile(buffer, 'renamed.dart');

    expect(buffer.file.path, entry.path);
    expect(buffer.file.name, 'renamed.dart');
    expect(workspace.activeBuffer, same(buffer));
    expect(await File(path).exists(), isFalse);
    expect(await File(entry.path).exists(), isTrue);
    expect(workspace.files.map((f) => f.name), contains('renamed.dart'));
  });

  test('saveAs writes a copy and repoints the buffer', () async {
    final path = p.join(sandbox.path, 'main.dart');
    await File(path).writeAsString('void main() {}\n');
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    addTearDown(workspace.dispose);
    final buffer = await workspace.open(files.single);
    buffer.controller.text = 'void main() { changed(); }\n';
    expect(buffer.isDirty, isTrue);

    final entry = await workspace.saveAs(buffer, 'sub/copy.dart');

    expect(buffer.file.path, entry.path);
    expect(buffer.file.name, 'copy.dart');
    expect(buffer.isDirty, isFalse);
    expect(
      await File(entry.path).readAsString(),
      'void main() { changed(); }\n',
    );
    // Original file untouched; still discoverable.
    expect(await File(path).readAsString(), 'void main() {}\n');
    expect(workspace.openBuffers, [same(buffer)]);
    expect(workspace.files.map((f) => f.name), contains('copy.dart'));
  });

  test('saveAll persists every dirty buffer', () async {
    await File(p.join(sandbox.path, 'a.dart')).writeAsString('a\n');
    await File(p.join(sandbox.path, 'b.dart')).writeAsString('b\n');
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    addTearDown(workspace.dispose);
    final a = await workspace.open(
      files.firstWhere((f) => f.name == 'a.dart'),
    );
    final b = await workspace.open(
      files.firstWhere((f) => f.name == 'b.dart'),
    );
    a.controller.text = 'a2\n';
    b.controller.text = 'b2\n';

    await workspace.saveAll();

    expect(a.isDirty, isFalse);
    expect(b.isDirty, isFalse);
    expect(
      await File(p.join(sandbox.path, 'a.dart')).readAsString(),
      'a2\n',
    );
    expect(
      await File(p.join(sandbox.path, 'b.dart')).readAsString(),
      'b2\n',
    );
  });

  test('deleteFile removes the file and closes its buffer', () async {
    final path = p.join(sandbox.path, 'main.dart');
    await File(path).writeAsString('void main() {}\n');
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    addTearDown(workspace.dispose);
    final buffer = await workspace.open(files.single);

    await workspace.deleteFile(buffer.file);

    expect(await File(path).exists(), isFalse);
    expect(workspace.openBuffers, isEmpty);
    expect(workspace.files, isEmpty);
  });

  test('routes language requests to the per-language service', () async {
    await File(p.join(sandbox.path, 'main.py')).writeAsString('print(1)\n');
    await File(p.join(sandbox.path, 'main.dart')).writeAsString('void main() {}\n');
    final process = FakeLanguageServerProcess(
      hoverResult: {
        'contents': {'kind': 'markdown', 'value': 'python hover'},
      },
    );
    final python = GenericLanguageService(
      workspaceRoot: sandbox.path,
      languageId: 'python',
      commandParts: const ['fake-lsp'],
      processStarter: () async => process,
    );
    addTearDown(python.dispose);
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageServices: {'python': python},
    );
    addTearDown(workspace.dispose);

    final pyBuffer = await workspace.open(
      files.firstWhere((f) => f.name == 'main.py'),
    );
    final hover = await workspace.requestHoverAt(pyBuffer, 1);
    expect(hover?.contents, contains('python hover'));

    final dartBuffer = await workspace.open(
      files.firstWhere((f) => f.name == 'main.dart'),
    );
    expect(await workspace.requestHoverAt(dartBuffer, 1), isNull);
  });
}


final class _FakeSyntaxHighlighter implements EditorSyntaxHighlighter {
  const _FakeSyntaxHighlighter();

  @override
  bool supports(String languageId) => languageId == 'dart';

  @override
  Future<List<TextDecorationRange>> highlight({
    required String languageId,
    required TextDocument document,
  }) async {
    return const [
      TextDecorationRange(
        startOffset: 0,
        endOffset: 4,
        styleKey: 'syntax.keyword',
      ),
    ];
  }
}

final class _TwoRangeSyntaxHighlighter implements EditorSyntaxHighlighter {
  const _TwoRangeSyntaxHighlighter();

  @override
  bool supports(String languageId) => languageId == 'dart';

  @override
  Future<List<TextDecorationRange>> highlight({
    required String languageId,
    required TextDocument document,
  }) async {
    return const [
      TextDecorationRange(
        startOffset: 0,
        endOffset: 4,
        styleKey: 'syntax.keyword',
      ),
      TextDecorationRange(
        startOffset: 14,
        endOffset: 17,
        styleKey: 'syntax.function',
      ),
    ];
  }
}

final class _DelayedWriteRepository extends EditorFileRepository {
  final List<_PendingWrite> writes = [];

  @override
  Future<void> write(EditorFileEntry file, String contents) async {
    final pending = _PendingWrite(contents);
    writes.add(pending);
    await pending.allowed.future;
    await super.write(file, contents);
  }

  @override
  Future<void> writeDocument(
    EditorFileEntry file,
    TextDocument document,
  ) async {
    final pending = _PendingWrite(document.text);
    writes.add(pending);
    await pending.allowed.future;
    await super.writeDocument(file, document);
  }

  Future<void> waitForWriteCount(int count) async {
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (writes.length < count) {
      if (DateTime.now().isAfter(deadline)) {
        fail('Timed out waiting for $count writes.');
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  void complete(int index) => writes[index].allowed.complete();
}

final class _PendingWrite {
  _PendingWrite(this.contents);

  final String contents;
  final Completer<void> allowed = Completer();
}
