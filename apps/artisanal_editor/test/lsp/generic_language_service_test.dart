import 'dart:async';
import 'dart:io';

import 'package:artisanal/editor_core.dart'
    show
        EditorCompletionRequest,
        FixedEditorClipboardProvider,
        TextSelectionRange;
import 'package:artisanal_editor/src/lsp/editor_language_service.dart';
import 'package:artisanal_editor/src/lsp/generic_language_service.dart';
import 'package:test/test.dart';

import 'fake_language_server_process.dart';

void main() {
  group('GenericLanguageService', () {
    test('supports only its configured language', () {
      final service = GenericLanguageService(
        workspaceRoot: Directory.current.path,
        languageId: 'python',
        commandParts: const ['pylsp'],
        processStarter: () async => throw StateError('unused'),
      );
      addTearDown(service.dispose);
      expect(service.supports('python'), isTrue);
      expect(service.supports('dart'), isFalse);
    });

    test('hover, definition and completion map through', () async {
      final root = Directory.current.path;
      final path = '$root/main.py';
      final process = FakeLanguageServerProcess(
        hoverResult: {
          'contents': {
            'kind': 'markdown',
            'value': '**print** builtin',
          },
          'range': {
            'start': {'line': 1, 'character': 0},
            'end': {'line': 1, 'character': 5},
          },
        },
        definitionResult: {
          'uri': path,
          'range': {
            'start': {'line': 2, 'character': 4},
            'end': {'line': 2, 'character': 9},
          },
        },
        completionResult: {
          'isIncomplete': false,
          'items': [
            {
              'label': 'print',
              'kind': 3,
              'detail': 'builtin',
              'insertText': 'print',
            },
          ],
        },
      );
      final service = GenericLanguageService(
        workspaceRoot: root,
        languageId: 'python',
        commandParts: const ['pylsp'],
        processStarter: () async => process,
      );
      addTearDown(service.dispose);
      final ready = _readyOf(service);
      service.openDocument(
        path: path,
        languageId: 'python',
        text: 'x = 1\nprint(x)\ndef helper():\n    pass\n',
      );
      await ready;

      final hover = await service.provideHover(
        path: path,
        documentText: 'x = 1\nprint(x)\ndef helper():\n    pass\n',
        cursorOffset: 8,
      );
      expect(hover?.contents, contains('print'));
      expect(hover?.startOffset, 6);
      expect(hover?.endOffset, 11);

      final definition = await service.provideDefinition(
        path: path,
        documentText: 'x = 1\nprint(x)\ndef helper():\n    pass\n',
        cursorOffset: 8,
      );
      expect(definition?.path, path);
      expect(definition?.line, 2);
      expect(definition?.character, 4);

      final completions = await service.provideCompletions(
        path: path,
        request: const EditorCompletionRequest(
          documentText: 'x = 1\nprint(x)\ndef helper():\n    pass\n',
          cursorOffset: 8,
          documentVersion: 1,
        ),
      );
      expect(completions.items, hasLength(1));
      expect(completions.items.single.label, 'print');
      expect(completions.items.single.insertText, 'print');
      expect(completions.items.single.detail, 'builtin');
      expect(
        process.requestMethods,
        containsAll([
          'textDocument/hover',
          'textDocument/definition',
          'textDocument/completion',
        ]),
      );
    });

    test('snippet variables resolve from document context', () async {
      final root = Directory.current.path;
      final path = '$root/main.py';
      final process = FakeLanguageServerProcess(
        completionResult: {
          'isIncomplete': false,
          'items': [
            {
              'label': 'stamp',
              'insertTextFormat': 2,
              'insertText': r'${CURRENT_YEAR}-$TM_CURRENT_WORD-${1:x}',
            },
          ],
        },
      );
      final service = GenericLanguageService(
        workspaceRoot: root,
        languageId: 'python',
        commandParts: const ['pylsp'],
        processStarter: () async => process,
      );
      addTearDown(service.dispose);
      final ready = _readyOf(service);
      service.openDocument(
        path: path,
        languageId: 'python',
        text: 'x = 1\nprint(x)\n',
      );
      await ready;

      final completions = await service.provideCompletions(
        path: path,
        request: const EditorCompletionRequest(
          documentText: 'x = 1\nprint(x)\n',
          cursorOffset: 8,
          documentVersion: 1,
        ),
      );
      final year = DateTime.now().year;
      final item = completions.items.single;
      expect(item.insertText, '$year-print-x');
      expect(item.snippetTabstops.single.startOffset, '$year-print-'.length);
      expect(item.snippetTabstops.single.endOffset, '$year-print-x'.length);
    });

    test('snippet completions carry tabstops', () async {
      final root = Directory.current.path;
      final path = '$root/main.py';
      final process = FakeLanguageServerProcess(
        completionResult: {
          'isIncomplete': false,
          'items': [
            {
              'label': 'foo',
              'insertTextFormat': 2,
              'insertText': r'foo(${1:aa}, $2)$0',
            },
          ],
        },
      );
      final service = GenericLanguageService(
        workspaceRoot: root,
        languageId: 'python',
        commandParts: const ['pylsp'],
        processStarter: () async => process,
      );
      addTearDown(service.dispose);
      final ready = _readyOf(service);
      service.openDocument(
        path: path,
        languageId: 'python',
        text: 'x = 1\nprint(x)\n',
      );
      await ready;

      final completions = await service.provideCompletions(
        path: path,
        request: const EditorCompletionRequest(
          documentText: 'x = 1\nprint(x)\n',
          cursorOffset: 6,
          documentVersion: 1,
        ),
      );
      expect(completions.items, hasLength(1));
      final item = completions.items.single;
      expect(item.insertText, 'foo(aa, )');
      expect(item.snippetTabstops, hasLength(3));
      expect(item.snippetTabstops[0].index, 1);
      expect(item.snippetTabstops[0].startOffset, 4);
      expect(item.snippetTabstops[0].endOffset, 6);
      expect(item.snippetTabstops[1].index, 2);
      expect(item.snippetTabstops[1].startOffset, 8);
      expect(item.snippetTabstops[2].isFinal, isTrue);
      expect(item.snippetTabstops[2].startOffset, 9);
    });

    test('SELECTION and configured variables reach snippets', () async {
      final root = Directory.current.path;
      final path = '$root/main.py';
      final process = FakeLanguageServerProcess(
        completionResult: {
          'isIncomplete': false,
          'items': [
            {
              'label': 'stamp',
              'insertTextFormat': 2,
              'insertText': r'$CLIPBOARD-$SELECTION-${1:x}',
            },
          ],
        },
      );
      final service = GenericLanguageService(
        workspaceRoot: root,
        languageId: 'python',
        commandParts: const ['pylsp'],
        processStarter: () async => process,
        snippetVariables: const {'CLIPBOARD': 'clip'},
      );
      addTearDown(service.dispose);
      final ready = _readyOf(service);
      service.openDocument(
        path: path,
        languageId: 'python',
        text: 'x = 1\nprint(x)\n',
      );
      await ready;

      final completions = await service.provideCompletions(
        path: path,
        request: const EditorCompletionRequest(
          documentText: 'x = 1\nprint(x)\n',
          cursorOffset: 8,
          documentVersion: 1,
          selectionStartOffset: 6,
          selectionEndOffset: 11,
        ),
      );
      final item = completions.items.single;
      expect(item.insertText, 'clip-print-x');
      expect(item.snippetTabstops.single.startOffset, 'clip-print-'.length);
    });

    test('clipboard provider resolves \$CLIPBOARD; settings win', () async {
      final root = Directory.current.path;
      final path = '$root/main.py';

      Future<String> resolve({
        Map<String, String> settings = const {},
        String? providerText,
      }) async {
        final process = FakeLanguageServerProcess(
          completionResult: {
            'isIncomplete': false,
            'items': [
              {
                'label': 'stamp',
                'insertTextFormat': 2,
                'insertText': r'$CLIPBOARD-${1:x}',
              },
            ],
          },
        );
        final service = GenericLanguageService(
          workspaceRoot: root,
          languageId: 'python',
          commandParts: const ['pylsp'],
          processStarter: () async => process,
          snippetVariables: settings,
          clipboardProvider: FixedEditorClipboardProvider(providerText),
        );
        addTearDown(service.dispose);
        final ready = _readyOf(service);
        service.openDocument(
          path: path,
          languageId: 'python',
          text: 'x = 1\nprint(x)\n',
        );
        await ready;
        final completions = await service.provideCompletions(
          path: path,
          request: const EditorCompletionRequest(
            documentText: 'x = 1\nprint(x)\n',
            cursorOffset: 8,
            documentVersion: 1,
          ),
        );
        return completions.items.single.insertText;
      }

      // Provider supplies the clipboard when nothing is configured.
      expect(
        await resolve(providerText: 'from-provider'),
        'from-provider-x',
      );
      // A configured snippet variable wins over the provider.
      expect(
        await resolve(
          settings: const {'CLIPBOARD': 'configured'},
          providerText: 'from-provider',
        ),
        'configured-x',
      );
      // No provider text and no configuration: expands empty.
      expect(await resolve(), '-x');
    });

    test('request clipboard text (OSC 52) beats the provider', () async {
      final root = Directory.current.path;
      final path = '$root/main.py';
      final process = FakeLanguageServerProcess(
        completionResult: {
          'isIncomplete': false,
          'items': [
            {
              'label': 'stamp',
              'insertTextFormat': 2,
              'insertText': r'$CLIPBOARD-${1:x}',
            },
          ],
        },
      );
      final service = GenericLanguageService(
        workspaceRoot: root,
        languageId: 'python',
        commandParts: const ['pylsp'],
        processStarter: () async => process,
        clipboardProvider: const FixedEditorClipboardProvider('provider'),
      );
      addTearDown(service.dispose);
      final ready = _readyOf(service);
      service.openDocument(
        path: path,
        languageId: 'python',
        text: 'x = 1\nprint(x)\n',
      );
      await ready;

      final completions = await service.provideCompletions(
        path: path,
        request: const EditorCompletionRequest(
          documentText: 'x = 1\nprint(x)\n',
          cursorOffset: 8,
          documentVersion: 1,
          clipboardText: 'from-osc52',
        ),
      );
      expect(completions.items.single.insertText, 'from-osc52-x');
    });

    test('multi-selection \$SELECTION joins ranges with newlines', () async {
      final root = Directory.current.path;
      final path = '$root/main.py';
      final process = FakeLanguageServerProcess(
        completionResult: {
          'isIncomplete': false,
          'items': [
            {
              'label': 'stamp',
              'insertTextFormat': 2,
              'insertText': r'$SELECTION|${1:x}',
            },
          ],
        },
      );
      final service = GenericLanguageService(
        workspaceRoot: root,
        languageId: 'python',
        commandParts: const ['pylsp'],
        processStarter: () async => process,
      );
      addTearDown(service.dispose);
      final ready = _readyOf(service);
      service.openDocument(
        path: path,
        languageId: 'python',
        text: 'x = 1\nprint(x)\n',
      );
      await ready;

      final completions = await service.provideCompletions(
        path: path,
        request: const EditorCompletionRequest(
          documentText: 'x = 1\nprint(x)\n',
          cursorOffset: 8,
          documentVersion: 1,
          // Legacy pair (primary only) must lose to the ranges.
          selectionStartOffset: 6,
          selectionEndOffset: 11,
          selectionRanges: [
            TextSelectionRange(startOffset: 0, endOffset: 1),
            TextSelectionRange(startOffset: 6, endOffset: 11),
          ],
        ),
      );
      final item = completions.items.single;
      expect(item.insertText, 'x\nprint|x');
      expect(item.snippetTabstops.single.startOffset, 'x\nprint|'.length);
    });

    Map<String, Object?> locationJson(String uri, int line) => {
      'uri': uri,
      'range': {
        'start': {'line': line, 'character': 2},
        'end': {'line': line, 'character': 5},
      },
    };

    Map<String, Object?> hierarchyItemJson(
      String name,
      int line, {
      String detail = '',
    }) => {
      'name': name,
      'kind': 12,
      'uri': 'file:///work/main.py',
      'range': {
        'start': {'line': line, 'character': 0},
        'end': {'line': line, 'character': 9},
      },
      'selectionRange': {
        'start': {'line': line, 'character': 4},
        'end': {'line': line, 'character': 4 + name.length},
      },
      if (detail.isNotEmpty) 'detail': detail,
    };

    test('goto declaration/type/implementation map through', () async {
      final root = Directory.current.path;
      final path = '$root/main.py';
      final process = FakeLanguageServerProcess(
        declarationResult: [
          locationJson('file:///work/decl.py', 10),
        ],
        typeDefinitionResult: [
          locationJson('file:///work/types.py', 20),
        ],
        implementationResult: [
          locationJson('file:///work/impl.py', 30),
        ],
      );
      final service = GenericLanguageService(
        workspaceRoot: root,
        languageId: 'python',
        commandParts: const ['pylsp'],
        processStarter: () async => process,
      );
      addTearDown(service.dispose);
      final ready = _readyOf(service);
      service.openDocument(
        path: path,
        languageId: 'python',
        text: 'x = 1\nprint(x)\n',
      );
      await ready;

      Future<EditorLanguageLocation?> goto_(
        Future<EditorLanguageLocation?> Function() request,
      ) => request();

      final declaration = await goto_(
        () => service.provideDeclaration(
          path: path,
          documentText: 'x = 1\nprint(x)\n',
          cursorOffset: 8,
        ),
      );
      expect(declaration!.path, '/work/decl.py');
      expect(declaration.line, 10);
      expect(declaration.character, 2);

      final typeDefinition = await service.provideTypeDefinition(
        path: path,
        documentText: 'x = 1\nprint(x)\n',
        cursorOffset: 8,
      );
      expect(typeDefinition!.path, '/work/types.py');
      expect(typeDefinition.line, 20);

      final implementation = await service.provideImplementation(
        path: path,
        documentText: 'x = 1\nprint(x)\n',
        cursorOffset: 8,
      );
      expect(implementation!.path, '/work/impl.py');
      expect(implementation.line, 30);

      expect(
        process.requestMethods,
        containsAll([
          'textDocument/declaration',
          'textDocument/typeDefinition',
          'textDocument/implementation',
        ]),
      );
    });

    test('goto and hierarchy tolerate method-not-found', () async {
      final root = Directory.current.path;
      final path = '$root/main.py';
      final process = FakeLanguageServerProcess(
        errorMethods: const {
          'textDocument/declaration',
          'textDocument/typeDefinition',
          'textDocument/implementation',
          'textDocument/prepareCallHierarchy',
        },
      );
      final service = GenericLanguageService(
        workspaceRoot: root,
        languageId: 'python',
        commandParts: const ['pylsp'],
        processStarter: () async => process,
      );
      addTearDown(service.dispose);
      final ready = _readyOf(service);
      service.openDocument(
        path: path,
        languageId: 'python',
        text: 'x = 1\nprint(x)\n',
      );
      await ready;

      expect(
        await service.provideDeclaration(
          path: path,
          documentText: 'x = 1\nprint(x)\n',
          cursorOffset: 8,
        ),
        isNull,
      );
      expect(
        await service.provideTypeDefinition(
          path: path,
          documentText: 'x = 1\nprint(x)\n',
          cursorOffset: 8,
        ),
        isNull,
      );
      expect(
        await service.provideImplementation(
          path: path,
          documentText: 'x = 1\nprint(x)\n',
          cursorOffset: 8,
        ),
        isNull,
      );
      expect(
        await service.provideCallHierarchy(
          path: path,
          documentText: 'x = 1\nprint(x)\n',
          cursorOffset: 8,
          direction: EditorCallHierarchyDirection.incoming,
        ),
        isEmpty,
      );
    });

    test('call hierarchy builds trees with a cycle guard', () async {
      final root = Directory.current.path;
      final path = '$root/main.py';
      final foo = hierarchyItemJson('foo', 0, detail: 'def foo()');
      final bar = hierarchyItemJson('bar', 1);
      final mainFn = hierarchyItemJson('main', 2);
      final process = FakeLanguageServerProcess(
        callHierarchyPrepareResult: [foo],
        // The fake answers the same list for every item: `foo`
        // reappearing as its own caller must be cycle-guarded.
        callHierarchyIncomingResult: [
          {
            'from': bar,
            'fromRanges': [
              {
                'start': {'line': 1, 'character': 4},
                'end': {'line': 1, 'character': 7},
              },
            ],
          },
          {
            'from': foo,
            'fromRanges': [
              {
                'start': {'line': 0, 'character': 4},
                'end': {'line': 0, 'character': 7},
              },
            ],
          },
        ],
        callHierarchyOutgoingResult: [
          {
            'to': mainFn,
            'fromRanges': [
              {
                'start': {'line': 0, 'character': 12},
                'end': {'line': 0, 'character': 16},
              },
            ],
          },
          {
            'to': foo,
            'fromRanges': [
              {
                'start': {'line': 0, 'character': 12},
                'end': {'line': 0, 'character': 15},
              },
            ],
          },
        ],
      );
      final service = GenericLanguageService(
        workspaceRoot: root,
        languageId: 'python',
        commandParts: const ['pylsp'],
        processStarter: () async => process,
      );
      addTearDown(service.dispose);
      final ready = _readyOf(service);
      service.openDocument(
        path: path,
        languageId: 'python',
        text: 'foo()\nbar()\nmain()\n',
      );
      await ready;

      final incoming = await service.provideCallHierarchy(
        path: path,
        documentText: 'foo()\nbar()\nmain()\n',
        cursorOffset: 1,
        direction: EditorCallHierarchyDirection.incoming,
      );
      expect(incoming, hasLength(1));
      expect(incoming.single.name, 'foo');
      expect(incoming.single.detail, 'def foo()');
      expect(incoming.single.location.path, '/work/main.py');
      expect(incoming.single.location.line, 0);
      expect(incoming.single.location.character, 4);
      // Only `bar` survives; `foo` is the root (already visited).
      expect(incoming.single.children.map((c) => c.name), ['bar']);
      expect(incoming.single.children.single.location.line, 1);
      // Depth-2 expansion of `bar` finds only visited items.
      expect(incoming.single.children.single.children, isEmpty);

      final outgoing = await service.provideCallHierarchy(
        path: path,
        documentText: 'foo()\nbar()\nmain()\n',
        cursorOffset: 1,
        direction: EditorCallHierarchyDirection.outgoing,
      );
      expect(outgoing.single.name, 'foo');
      expect(outgoing.single.children.map((c) => c.name), ['main']);
      expect(outgoing.single.children.single.location.line, 2);
      expect(outgoing.single.children.single.children, isEmpty);

      expect(
        process.requestMethods,
        containsAll([
          'textDocument/prepareCallHierarchy',
          'callHierarchy/incomingCalls',
          'callHierarchy/outgoingCalls',
        ]),
      );
    });
  });
}

Future<void> _readyOf(GenericLanguageService service) {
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
