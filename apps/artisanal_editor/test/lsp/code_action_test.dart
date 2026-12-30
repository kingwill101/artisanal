import 'dart:async';
import 'dart:io';

import 'package:artisanal_editor/src/lsp/dart_language_service.dart';
import 'package:artisanal_editor/src/lsp/editor_language_service.dart';
import 'package:artisanal_editor/src/workspace/editor_file_repository.dart';
import 'package:artisanal_editor/src/workspace/editor_workspace.dart';
import 'package:path/path.dart' as p;

import 'fake_language_server_process.dart';
import 'package:test/test.dart';

void main() {
  group('DartLanguageService code actions', () {
    test('parses CodeAction edits and bare Commands', () async {
      final root = Directory.current.path;
      final target = '$root/lib/target.dart';
      final process = FakeLanguageServerProcess(
        codeActionResult: [
          {
            'title': 'Fix it',
            'kind': 'quickfix',
            'isPreferred': true,
            'edit': {
              'changes': {
                Uri.file(target).toString(): [
                  {
                    'range': {
                      'start': {'line': 0, 'character': 0},
                      'end': {'line': 0, 'character': 3},
                    },
                    'newText': 'fixed',
                  },
                ],
              },
            },
          },
          {'title': 'Run thing', 'command': 'dart.doThing', 'arguments': [1]},
        ],
      );
      final service = DartLanguageService(
        workspaceRoot: root,
        startProcess: () async => process,
      );
      addTearDown(service.dispose);
      final ready = _readyOf(service);
      final path = '$root/main.dart';
      service.openDocument(
        path: path,
        languageId: 'dart',
        text: 'void main() {}',
      );
      await ready;

      final actions = await service.provideCodeActions(
        path: path,
        documentText: 'void main() {}',
        request: EditorCodeActionRequest(
          start: EditorLanguagePosition(line: 0, character: 5),
          end: EditorLanguagePosition(line: 0, character: 5),
        ),
      );

      expect(actions, hasLength(2));
      expect(actions[0].title, 'Fix it');
      expect(actions[0].kind, 'quickfix');
      expect(actions[0].isPreferred, isTrue);
      final edits = actions[0].edit!.editsByPath[target]!;
      expect(edits, hasLength(1));
      expect(edits.single.newText, 'fixed');
      expect(edits.single.endCharacter, 3);
      expect(actions[1].command?.name, 'dart.doThing');
      expect(actions[1].command?.arguments, [1]);
      expect(process.requestMethods, contains('textDocument/codeAction'));

      await service.executeCommand(name: 'dart.doThing', arguments: [1]);
      expect(process.requestMethods, contains('workspace/executeCommand'));
      expect(process.executedCommand, 'dart.doThing');
    });

    test('parses references and formatting results', () async {
      final root = Directory.current.path;
      final target = '$root/lib/target.dart';
      final process = FakeLanguageServerProcess(
        referencesResult: [
          {
            'uri': Uri.file(target).toString(),
            'range': {
              'start': {'line': 2, 'character': 5},
              'end': {'line': 2, 'character': 11},
            },
          },
        ],
        formattingResult: [
          {
            'range': {
              'start': {'line': 0, 'character': 0},
              'end': {'line': 0, 'character': 0},
            },
            'newText': '// fmt\n',
          },
        ],
      );
      final service = DartLanguageService(
        workspaceRoot: root,
        startProcess: () async => process,
      );
      addTearDown(service.dispose);
      final ready = _readyOf(service);
      final path = '$root/main.dart';
      service.openDocument(
        path: path,
        languageId: 'dart',
        text: 'void main() {}',
      );
      await ready;

      final references = await service.provideReferences(
        path: path,
        documentText: 'void main() {}',
        cursorOffset: 5,
      );
      expect(references, hasLength(1));
      expect(references.single.path, target);
      expect(references.single.line, 2);
      expect(references.single.character, 5);

      final edits = await service.provideFormatting(
        path: path,
        documentText: 'void main() {}',
      );
      expect(edits, hasLength(1));
      expect(edits.single.newText, '// fmt\n');
      expect(process.requestMethods, containsAll(<String>[
        'textDocument/references',
        'textDocument/formatting',
      ]));
    });

    test('parses rename edits and hierarchical document symbols', () async {
      final root = Directory.current.path;
      final target = '$root/main.dart';
      final process = FakeLanguageServerProcess(
        renameResult: {
          'changes': {
            Uri.file(target).toString(): [
              {
                'range': {
                  'start': {'line': 0, 'character': 5},
                  'end': {'line': 0, 'character': 11},
                },
                'newText': 'assist',
              },
            ],
          },
        },
        documentSymbolsResult: [
          {
            'name': 'helper',
            'kind': 12,
            'range': {
              'start': {'line': 0, 'character': 0},
              'end': {'line': 0, 'character': 20},
            },
            'selectionRange': {
              'start': {'line': 0, 'character': 5},
              'end': {'line': 0, 'character': 11},
            },
            'children': [
              {
                'name': 'inner',
                'kind': 12,
                'range': {
                  'start': {'line': 1, 'character': 2},
                  'end': {'line': 1, 'character': 16},
                },
                'selectionRange': {
                  'start': {'line': 1, 'character': 7},
                  'end': {'line': 1, 'character': 12},
                },
              },
            ],
          },
        ],
      );
      final service = DartLanguageService(
        workspaceRoot: root,
        startProcess: () async => process,
      );
      addTearDown(service.dispose);
      final ready = _readyOf(service);
      final path = '$root/main.dart';
      service.openDocument(
        path: path,
        languageId: 'dart',
        text: 'void helper() {}',
      );
      await ready;

      final edit = await service.renameSymbol(
        path: path,
        documentText: 'void helper() {}',
        cursorOffset: 7,
        newName: 'assist',
      );
      expect(edit, isNotNull);
      expect(edit!.editsByPath[target]!.single.newText, 'assist');
      expect(edit.editsByPath[target]!.single.startCharacter, 5);

      final symbols = await service.documentSymbols(
        path: path,
        documentText: 'void helper() {}',
      );
      expect(symbols, hasLength(2));
      expect(symbols[0].name, 'helper');
      expect(symbols[0].kind, 'function');
      expect(symbols[0].depth, 0);
      expect(symbols[0].location.character, 5);
      expect(symbols[1].name, 'inner');
      expect(symbols[1].depth, 1);
      expect(symbols[1].location.line, 1);
      expect(process.requestMethods, containsAll(<String>[
        'textDocument/rename',
        'textDocument/documentSymbol',
      ]));
    });

    test('parses signature help with offset parameter labels', () async {
      final root = Directory.current.path;
      final process = FakeLanguageServerProcess(
        signatureHelpResult: {
          'signatures': [
            {
              'label': 'helper(int count, String name)',
              'parameters': [
                {'label': [7, 16]},
                {'label': 'String name'},
              ],
            },
          ],
          'activeSignature': 0,
          'activeParameter': 1,
        },
      );
      final service = DartLanguageService(
        workspaceRoot: root,
        startProcess: () async => process,
      );
      addTearDown(service.dispose);
      final ready = _readyOf(service);
      final path = '$root/main.dart';
      service.openDocument(
        path: path,
        languageId: 'dart',
        text: 'void main() { helper( }',
      );
      await ready;

      final help = await service.provideSignatureHelp(
        path: path,
        documentText: 'void main() { helper( }',
        cursorOffset: 21,
      );

      expect(help, isNotNull);
      expect(help!.active!.label, 'helper(int count, String name)');
      expect(help.active!.parameters[0].label, 'int count');
      expect(help.active!.parameters[1].label, 'String name');
      expect(help.active!.activeParameter, 1);
      expect(process.requestMethods, contains('textDocument/signatureHelp'));
    });

    test('parses inlay hints with string and part-list labels', () async {
      final root = Directory.current.path;
      final process = FakeLanguageServerProcess(
        inlayHintResult: [
          {
            'position': {'line': 0, 'character': 5},
            'label': ': int',
            'kind': 1,
            'paddingLeft': true,
          },
          {
            'position': {'line': 1, 'character': 2},
            'label': [
              {'value': 'count: '},
              {'value': 'int'},
            ],
            'kind': 2,
            'paddingRight': true,
          },
        ],
      );
      final service = DartLanguageService(
        workspaceRoot: root,
        startProcess: () async => process,
      );
      addTearDown(service.dispose);
      final ready = _readyOf(service);
      final path = '$root/main.dart';
      service.openDocument(
        path: path,
        languageId: 'dart',
        text: 'void main() {\nfoo();\n}',
      );
      await ready;

      final hints = await service.provideInlayHints(
        path: path,
        documentText: 'void main() {\nfoo();\n}',
        start: const EditorLanguagePosition(line: 0, character: 0),
        end: const EditorLanguagePosition(line: 2, character: 1),
      );

      expect(hints, hasLength(2));
      expect(hints[0].line, 0);
      expect(hints[0].character, 5);
      expect(hints[0].text, ' : int');
      expect(hints[1].line, 1);
      expect(hints[1].character, 2);
      expect(hints[1].text, 'count: int ');
      expect(process.requestMethods, contains('textDocument/inlayHint'));
    });
  });

  test('workspace applies edits to open and unopened files', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-ca-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final aFile = File(p.join(sandbox.path, 'a.dart'));
    await aFile.writeAsString('void a() {}\n');
    final bFile = File(p.join(sandbox.path, 'b.dart'));
    await bFile.writeAsString('void b() {}\nvoid c() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    addTearDown(workspace.dispose);
    final aBuffer = await workspace.open(
      files.singleWhere((f) => f.name == 'a.dart'),
    );

    final result = await workspace.applyWorkspaceEdit(
      EditorLanguageWorkspaceEdit(
        fileOperationCount: 1,
        editsByPath: {
          aFile.path: const [
            EditorLanguageTextEdit(
              startLine: 0,
              startCharacter: 5,
              endLine: 0,
              endCharacter: 6,
              newText: 'alpha',
            ),
          ],
          bFile.path: const [
            EditorLanguageTextEdit(
              startLine: 0,
              startCharacter: 0,
              endLine: 1,
              endCharacter: 4,
              newText: 'void replaced() {}',
            ),
          ],
        },
      ),
    );

    expect(result.applied, 2);
    expect(result.skippedFileOps, 1);
    expect(aBuffer.controller.text, 'void alpha() {}\n');
    // Range (0,0)-(1,4) replaced by 'void replaced() {}'; the
    // suffix of line 1 from column 4 survives.
    expect(await bFile.readAsString(), 'void replaced() {} c() {}\n');
    // Unopened file was edited on disk without becoming a buffer.
    expect(workspace.openBuffers, [same(aBuffer)]);
  });
}

Future<void> _readyOf(DartLanguageService service) {
  final ready = Completer<void>();
  service.events.listen((event) {
    if (event is EditorLanguageStatus &&
        event.ready == true &&
        !ready.isCompleted) {
      ready.complete();
    }
  });
  return ready.future;
}
