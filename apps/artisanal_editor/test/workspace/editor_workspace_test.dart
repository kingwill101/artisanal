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
import 'package:artisanal_editor/src/syntax/tree_sitter_navigation.dart';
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

  test(
    'switching away cancels pending highlight; inactive edits stay '
    'deferred until shown again',
    () async {
      await File(p.join(sandbox.path, 'a.dart')).writeAsString(
        'void aaa() {}\n',
      );
      await File(p.join(sandbox.path, 'b.dart')).writeAsString(
        'void bbb() {}\n',
      );
      final files = await repository.discover(sandbox.path);
      final highlighter = _CountingSyntaxHighlighter();
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
        syntaxHighlighter: highlighter,
      );
      addTearDown(workspace.dispose);

      final a = await workspace.open(
        files.firstWhere((f) => f.name == 'a.dart'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(
        a.controller.decorationsForLayer('artisanal-editor.tree-sitter'),
        hasLength(1),
      );
      expect(highlighter.calls, 1);

      // Edit while active (debounce pending), then switch away
      // before it fires: the pending highlight must never land.
      a.controller.text = 'void aaaa() {}\n';
      final b = await workspace.open(
        files.firstWhere((f) => f.name == 'b.dart'),
      );
      expect(workspace.activeBuffer, same(b));
      expect(a.isShown, isFalse);
      // The layer is retained while hidden (decorations are a pure
      // function of the text and edits keep ranges shifted-aligned),
      // so switching back never flashes plain text. The pending
      // highlight was still cancelled: it must not land while hidden.
      expect(
        a.controller.decorationsForLayer('artisanal-editor.tree-sitter'),
        hasLength(1),
      );
      final callsAtSwitch = highlighter.calls;
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(highlighter.calls, callsAtSwitch);

      // Editing the inactive buffer schedules no highlight either;
      // the retained layer just shifts with the edit.
      a.controller.text = 'void aaaa() { changed(); }\n';
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(highlighter.calls, callsAtSwitch);
      expect(
        a.controller.decorationsForLayer('artisanal-editor.tree-sitter'),
        hasLength(1),
      );

      // Showing it again recomputes decorations for the new text.
      workspace.activate(a);
      expect(a.isShown, isTrue);
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (highlighter.calls <= callsAtSwitch &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await Future<void>.delayed(Duration.zero);
      expect(
        a.controller.decorationsForLayer('artisanal-editor.tree-sitter'),
        hasLength(1),
      );
      expect(highlighter.calls, greaterThan(callsAtSwitch));
    },
  );

  test(
    'switching away and back without edits keeps the layer and '
    'skips re-highlighting',
    () async {
      await File(p.join(sandbox.path, 'a.dart')).writeAsString(
        'void a() {}\n',
      );
      await File(p.join(sandbox.path, 'b.dart')).writeAsString(
        'void b() {}\n',
      );
      final files = await repository.discover(sandbox.path);
      final highlighter = _CountingSyntaxHighlighter();
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
        syntaxHighlighter: highlighter,
      );
      addTearDown(workspace.dispose);

      final a = await workspace.open(
        files.firstWhere((f) => f.name == 'a.dart'),
      );
      await Future<void>.delayed(Duration.zero);
      final settled = a.controller.decorationsForLayer(
        'artisanal-editor.tree-sitter',
      );
      expect(settled, hasLength(1));
      expect(highlighter.calls, 1);

      final b = await workspace.open(
        files.firstWhere((f) => f.name == 'b.dart'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(highlighter.calls, 2);
      expect(a.isShown, isFalse);
      // Retained, same range instance, while hidden.
      expect(
        a.controller.decorationsForLayer('artisanal-editor.tree-sitter').single,
        same(settled.single),
      );

      // Repeated round trips with no edits: the layer is present
      // the moment the buffer is shown again (no flash window) and
      // no highlight call is spent.
      for (var i = 0; i < 3; i++) {
        workspace.activate(a);
        expect(
          a.controller
              .decorationsForLayer('artisanal-editor.tree-sitter')
              .single,
          same(settled.single),
        );
        workspace.activate(b);
        expect(
          a.controller
              .decorationsForLayer('artisanal-editor.tree-sitter')
              .single,
          same(settled.single),
        );
      }
      workspace.activate(a);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(highlighter.calls, 2);
      expect(
        a.controller.decorationsForLayer('artisanal-editor.tree-sitter').single,
        same(settled.single),
      );
    },
  );

  test(
    'edits while hidden keep the shifted layer; showing re-highlights once',
    () async {
      await File(p.join(sandbox.path, 'a.dart')).writeAsString(
        'void a() {}\n',
      );
      await File(p.join(sandbox.path, 'b.dart')).writeAsString(
        'void b() {}\n',
      );
      final files = await repository.discover(sandbox.path);
      final highlighter = _CountingSyntaxHighlighter();
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
        syntaxHighlighter: highlighter,
      );
      addTearDown(workspace.dispose);

      final a = await workspace.open(
        files.firstWhere((f) => f.name == 'a.dart'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(highlighter.calls, 1);
      await workspace.open(files.firstWhere((f) => f.name == 'b.dart'));
      await Future<void>.delayed(Duration.zero);
      expect(highlighter.calls, 2);
      expect(a.isShown, isFalse);

      // Edit while hidden: ranges shift with the text, but no
      // highlight runs until the buffer is shown again.
      a.controller.setCursor(0, 0);
      a.controller.dispatch(EditorCommandIds.insertText, argument: 'ab');
      var layer = a.controller.decorationsForLayer(
        'artisanal-editor.tree-sitter',
      );
      expect(layer, hasLength(1));
      expect((layer.single.startOffset, layer.single.endOffset), (2, 6));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(highlighter.calls, 2);
      layer = a.controller.decorationsForLayer(
        'artisanal-editor.tree-sitter',
      );
      expect((layer.single.startOffset, layer.single.endOffset), (2, 6));

      // On return the shifted layer is already visible; exactly one
      // re-highlight replaces it with ranges for the new text.
      workspace.activate(a);
      layer = a.controller.decorationsForLayer(
        'artisanal-editor.tree-sitter',
      );
      expect((layer.single.startOffset, layer.single.endOffset), (2, 6));
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (highlighter.calls < 3 && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await Future<void>.delayed(Duration.zero);
      expect(highlighter.calls, 3);
      layer = a.controller.decorationsForLayer(
        'artisanal-editor.tree-sitter',
      );
      expect(layer, hasLength(1));
      expect((layer.single.startOffset, layer.single.endOffset), (0, 4));
    },
  );

  test(
    'hiding with a debounce pending re-highlights on return',
    () async {
      await File(p.join(sandbox.path, 'a.dart')).writeAsString(
        'void a() {}\n',
      );
      await File(p.join(sandbox.path, 'b.dart')).writeAsString(
        'void b() {}\n',
      );
      final files = await repository.discover(sandbox.path);
      final highlighter = _CountingSyntaxHighlighter();
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
        syntaxHighlighter: highlighter,
      );
      addTearDown(workspace.dispose);

      final a = await workspace.open(
        files.firstWhere((f) => f.name == 'a.dart'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(highlighter.calls, 1);

      // Edit, then hide before the 120ms debounce fires: the
      // cancelled pending highlight must run on return instead.
      a.controller.setCursor(0, 0);
      a.controller.dispatch(EditorCommandIds.insertText, argument: 'ab');
      var layer = a.controller.decorationsForLayer(
        'artisanal-editor.tree-sitter',
      );
      expect((layer.single.startOffset, layer.single.endOffset), (2, 6));
      await workspace.open(files.firstWhere((f) => f.name == 'b.dart'));
      await Future<void>.delayed(Duration.zero);
      expect(highlighter.calls, 2);
      expect(a.isShown, isFalse);
      layer = a.controller.decorationsForLayer(
        'artisanal-editor.tree-sitter',
      );
      expect((layer.single.startOffset, layer.single.endOffset), (2, 6));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(highlighter.calls, 2);

      workspace.activate(a);
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (highlighter.calls < 3 && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await Future<void>.delayed(Duration.zero);
      expect(highlighter.calls, 3);
      layer = a.controller.decorationsForLayer(
        'artisanal-editor.tree-sitter',
      );
      expect((layer.single.startOffset, layer.single.endOffset), (0, 4));
    },
  );

  test(
    'highlight completing while hidden is dropped and redone on show',
    () async {
      await File(p.join(sandbox.path, 'a.dart')).writeAsString(
        'void a() {}\n',
      );
      await File(p.join(sandbox.path, 'b.dart')).writeAsString(
        'void b() {}\n',
      );
      final files = await repository.discover(sandbox.path);
      final highlighter = _GatedSyntaxHighlighter();
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
        syntaxHighlighter: highlighter,
      );
      addTearDown(workspace.dispose);

      final a = await workspace.open(
        files.firstWhere((f) => f.name == 'a.dart'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(highlighter.calls, 1);

      // Hide A while its highlight is still in flight, then let it
      // complete: the generation bump drops the result.
      await workspace.open(files.firstWhere((f) => f.name == 'b.dart'));
      expect(highlighter.calls, 2);
      expect(a.isShown, isFalse);
      highlighter.complete(0);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(highlighter.calls, 2);
      expect(
        a.controller.decorationsForLayer('artisanal-editor.tree-sitter'),
        isEmpty,
      );

      // Showing A re-runs the dropped highlight exactly once.
      workspace.activate(a);
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (highlighter.calls < 3 && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(highlighter.calls, 3);
      highlighter.complete(2);
      await Future<void>.delayed(Duration.zero);
      expect(
        a.controller.decorationsForLayer('artisanal-editor.tree-sitter'),
        hasLength(1),
      );
      expect(highlighter.calls, 3);
    },
  );

  test('pattern diagnostics defer while inactive and settle on show', () async {
    await File(p.join(sandbox.path, 'a.dart')).writeAsString('clean\n');
    await File(p.join(sandbox.path, 'b.dart')).writeAsString('void b() {}\n');
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    addTearDown(workspace.dispose);

    final a = await workspace.open(files.firstWhere((f) => f.name == 'a.dart'));
    await workspace.open(files.firstWhere((f) => f.name == 'b.dart'));
    expect(a.isShown, isFalse);

    a.controller.text = 'clean\n// TODO hidden\n';
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(a.controller.diagnostics, isEmpty);

    workspace.activate(a);
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (a.controller.diagnostics.isEmpty &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(
      a.controller.diagnostics.map((d) => d.code),
      contains('TODO'),
    );
  });

  test('visiblePaths keep split buffers shown while inactive', () async {
    await File(p.join(sandbox.path, 'a.dart')).writeAsString('void a() {}\n');
    await File(p.join(sandbox.path, 'b.dart')).writeAsString('void b() {}\n');
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      syntaxHighlighter: const _FakeSyntaxHighlighter(),
    );
    addTearDown(workspace.dispose);

    final a = await workspace.open(files.firstWhere((f) => f.name == 'a.dart'));
    final b = await workspace.open(files.firstWhere((f) => f.name == 'b.dart'));
    expect(a.isShown, isFalse);
    // Retained while hidden: visible-on-return beats dropping the
    // ranges (bounded by document size), and unchanged text needs
    // no reparse when shown again.
    expect(
      a.controller.decorationsForLayer('artisanal-editor.tree-sitter'),
      hasLength(1),
    );

    // A split leaf shows A: pushed visibility resumes its work even
    // though B stays active.
    workspace.setVisiblePaths({a.file.path, b.file.path});
    expect(a.isShown, isTrue);
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (a.controller
            .decorationsForLayer('artisanal-editor.tree-sitter')
            .isEmpty &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(
      a.controller.decorationsForLayer('artisanal-editor.tree-sitter'),
      hasLength(1),
    );

    // Leaf closed: A hides again; its layer is retained (not
    // dropped) so showing it later needs no reparse.
    workspace.setVisiblePaths({b.file.path});
    expect(a.isShown, isFalse);
    expect(b.isShown, isTrue);
    expect(
      a.controller.decorationsForLayer('artisanal-editor.tree-sitter'),
      hasLength(1),
    );
  });

  test(
    'language diagnostics store without emitting for hidden buffers; '
    'URI index tracks rename and close',
    () async {
      await File(p.join(sandbox.path, 'a.dart')).writeAsString(
        'void main() {}\n',
      );
      await File(p.join(sandbox.path, 'b.dart')).writeAsString('void b() {}\n');
      final files = await repository.discover(sandbox.path);
      final language = _UriFakeLanguageService();
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
        languageService: language,
      );
      addTearDown(workspace.dispose);
      final seen = <EditorWorkspaceEvent>[];
      final subscription = workspace.events.listen(seen.add);
      addTearDown(subscription.cancel);

      EditorLanguageDiagnostics diagnosticsFor(String path, String message) =>
          EditorLanguageDiagnostics(
            uri: Uri.file(path).toString(),
            diagnostics: [
              EditorLanguageDiagnostic(
                startLine: 0,
                startCharacter: 0,
                endLine: 0,
                endCharacter: 4,
                severity: TextDiagnosticSeverity.error,
                message: message,
                source: 'fake',
              ),
            ],
          );

      final a = await workspace.open(
        files.firstWhere((f) => f.name == 'a.dart'),
      );
      expect(workspace.isOpenPath(a.file.path), isTrue);
      expect(workspace.isOpenPath(p.join(sandbox.path, 'nope.dart')), isFalse);

      // Active buffer diagnostics store and emit.
      seen.clear();
      language.emit(diagnosticsFor(a.file.path, 'active'));
      expect(
        a.controller.diagnostics.map((d) => d.message),
        contains('active'),
      );
      expect(seen, hasLength(1));

      final b = await workspace.open(
        files.firstWhere((f) => f.name == 'b.dart'),
      );
      expect(workspace.isOpenPath(b.file.path), isTrue);

      // B is active now; A hidden: diagnostics still store, but no
      // workspace event fires for the hidden buffer.
      seen.clear();
      language.emit(diagnosticsFor(a.file.path, 'hidden'));
      expect(
        a.controller.diagnostics.map((d) => d.message),
        contains('hidden'),
      );
      expect(seen, isEmpty);

      // Rename reindexes the URI lookup: the old URI no longer
      // resolves, the new one does.
      final entry = await workspace.renameFile(a, 'renamed.dart');
      expect(workspace.isOpenPath(entry.path), isTrue);
      expect(workspace.isOpenPath(p.join(sandbox.path, 'a.dart')), isFalse);
      language.emit(diagnosticsFor(p.join(sandbox.path, 'a.dart'), 'stale'));
      expect(
        a.controller.diagnostics.map((d) => d.message),
        isNot(contains('stale')),
      );
      language.emit(diagnosticsFor(entry.path, 'renamed'));
      expect(
        a.controller.diagnostics.map((d) => d.message),
        contains('renamed'),
      );

      // Close removes the index entry; late diagnostics are ignored.
      workspace.close(a);
      expect(workspace.isOpenPath(entry.path), isFalse);
      language.emit(diagnosticsFor(entry.path, 'ghost'));
    },
  );

  test('canonical path index tracks open, rename, save-as and close', () async {
    await File(p.join(sandbox.path, 'a.dart')).writeAsString('void a() {}\n');
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    addTearDown(workspace.dispose);

    EditorBuffer? byPath(String path) =>
        workspace.bufferForCanonicalPath(p.canonicalize(path));

    final a = await workspace.open(
      files.firstWhere((f) => f.name == 'a.dart'),
    );
    expect(byPath(a.file.path), same(a));
    expect(byPath(p.join(sandbox.path, '.', 'a.dart')), same(a));
    expect(byPath(p.join(sandbox.path, 'nope.dart')), isNull);

    final oldPath = a.file.path;
    final renamed = await workspace.renameFile(a, 'renamed.dart');
    expect(byPath(oldPath), isNull);
    expect(byPath(renamed.path), same(a));

    final savedAs = await workspace.saveAs(a, 'copied.dart');
    expect(byPath(renamed.path), isNull);
    expect(byPath(savedAs.path), same(a));

    workspace.close(a);
    expect(byPath(savedAs.path), isNull);
  });

  test('suspend evicts derived document caches; text recomputes', () async {
    await File(p.join(sandbox.path, 'a.dart')).writeAsString('void a() {}\n');
    await File(p.join(sandbox.path, 'b.dart')).writeAsString('void b() {}\n');
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    addTearDown(workspace.dispose);

    final a = await workspace.open(files.firstWhere((f) => f.name == 'a.dart'));
    // Materialize the derived caches, then hide the buffer.
    expect(a.controller.document.text, contains('void a'));
    expect(a.controller.document.debugHasTextCache, isTrue);

    await workspace.open(files.firstWhere((f) => f.name == 'b.dart'));
    expect(a.isShown, isFalse);
    expect(a.controller.document.debugHasTextCache, isFalse);
    expect(
      a.controller.document.debugHasMaterializedLineTextCache,
      isFalse,
    );

    // Cached values recompute lazily from retained lines.
    expect(a.controller.document.text, contains('void a'));
    expect(a.controller.document.debugHasTextCache, isTrue);
  });

  test('dispose with pending suspended work fires no late callbacks', () async {
    await File(p.join(sandbox.path, 'a.dart')).writeAsString('void a() {}\n');
    await File(p.join(sandbox.path, 'b.dart')).writeAsString('void b() {}\n');
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      syntaxHighlighter: const _FakeSyntaxHighlighter(),
    );

    final a = await workspace.open(files.firstWhere((f) => f.name == 'a.dart'));
    await workspace.open(files.firstWhere((f) => f.name == 'b.dart'));
    a.controller.text = 'void a() { changed(); }\n';

    workspace.dispose();
    // Past every debounce: any late timer/effect callback would throw
    // or mutate disposed state and fail this test.
    await Future<void>.delayed(const Duration(milliseconds: 500));
  });

  test('close evicts the Tree-sitter singleton caches', () async {
    const text = 'void main() {\nhelper();\n}\n';
    final navigator = await TreeSitterNavigator.initialize();
    final highlighter = await TreeSitterSyntaxHighlighter.initialize();

    // Prime both singleton caches with this buffer's text.
    final primed = await navigator.computeFolds(
      languageId: 'dart',
      document: TextDocument(text: text),
    );
    expect(primed.map((f) => (f.startLine, f.endLine)).toList(), [(0, 2)]);
    final warm = await navigator.computeFolds(
      languageId: 'dart',
      document: TextDocument(text: text),
    );
    expect(identical(warm, primed), isTrue);
    List<String> sig(List<TextDecorationRange> decorations) => [
      for (final d in decorations)
        '${d.startOffset}:${d.endOffset}:${d.styleKey}',
    ];
    final decorationsBefore = sig(
      await highlighter.highlight(
        languageId: 'dart',
        document: TextDocument(text: text),
      ),
    );
    expect(decorationsBefore, isNotEmpty);

    final path = p.join(sandbox.path, 'main.dart');
    await File(path).writeAsString(text);
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      syntaxHighlighter: highlighter,
    );
    addTearDown(workspace.dispose);

    final buffer = await workspace.open(files.single);
    workspace.close(buffer);

    // The folds memo (observable cache seam) was evicted: an equal
    // copy recomputes a fresh list with the same spans, and a
    // same-length different text gets no stale folds.
    final copy = String.fromCharCodes(text.codeUnits);
    final after = await navigator.computeFolds(
      languageId: 'dart',
      document: TextDocument(text: copy),
    );
    expect(identical(after, primed), isFalse);
    expect(after.map((f) => (f.startLine, f.endLine)).toList(), [(0, 2)]);
    const singleLine = 'void main() { helper(); }\n';
    final padded = singleLine + ' ' * (text.length - singleLine.length);
    expect(
      await navigator.computeFolds(
        languageId: 'dart',
        document: TextDocument(text: padded),
      ),
      isEmpty,
    );
    // Highlighting is likewise unaffected by the eviction.
    expect(
      sig(
        await highlighter.highlight(
          languageId: 'dart',
          document: TextDocument(text: text),
        ),
      ),
      decorationsBefore,
    );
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

final class _CountingSyntaxHighlighter implements EditorSyntaxHighlighter {
  int calls = 0;

  @override
  bool supports(String languageId) => languageId == 'dart';

  @override
  Future<List<TextDecorationRange>> highlight({
    required String languageId,
    required TextDocument document,
  }) async {
    calls++;
    return const [
      TextDecorationRange(
        startOffset: 0,
        endOffset: 4,
        styleKey: 'syntax.keyword',
      ),
    ];
  }
}

/// Highlighter whose completions the test drives manually, so a
/// highlight can be in flight across a hide/show cycle.
final class _GatedSyntaxHighlighter implements EditorSyntaxHighlighter {
  final List<Completer<List<TextDecorationRange>>> _pending = [];

  int get calls => _pending.length;

  @override
  bool supports(String languageId) => languageId == 'dart';

  @override
  Future<List<TextDecorationRange>> highlight({
    required String languageId,
    required TextDocument document,
  }) {
    final completer = Completer<List<TextDecorationRange>>();
    _pending.add(completer);
    return completer.future;
  }

  void complete(int index) {
    _pending[index].complete(const [
      TextDecorationRange(
        startOffset: 0,
        endOffset: 4,
        styleKey: 'syntax.keyword',
      ),
    ]);
  }
}

/// Minimal language service for URI-diagnostics tests: only the event
/// stream and [supports] are real; document lifecycle calls land in
/// [noSuchMethod].
final class _UriFakeLanguageService implements EditorLanguageService {
  final StreamController<EditorLanguageEvent> _events =
      StreamController<EditorLanguageEvent>.broadcast(sync: true);

  @override
  Stream<EditorLanguageEvent> get events => _events.stream;

  @override
  bool supports(String languageId) => false;

  @override
  Future<void> dispose() => _events.close();

  void emit(EditorLanguageEvent event) => _events.add(event);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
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
