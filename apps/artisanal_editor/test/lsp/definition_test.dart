import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:artisanal_editor/src/lsp/dart_language_service.dart';
import 'package:artisanal_editor/src/lsp/editor_language_service.dart';
import 'package:artisanal_editor/src/workspace/editor_file_repository.dart';
import 'package:artisanal_editor/src/workspace/editor_workspace.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('DartLanguageService.provideDefinition', () {
    test('maps a Location result to an editor location', () async {
      final root = Directory.current.path;
      final target = '$root/lib/target.dart';
      final process = _FakeLanguageServerProcess(
        definitionResult: {
          'uri': Uri.file(target).toString(),
          'range': {
            'start': {'line': 3, 'character': 6},
            'end': {'line': 3, 'character': 12},
          },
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
        text: 'void main() { helper(); }',
      );
      await ready;

      final location = await service.provideDefinition(
        path: path,
        documentText: 'void main() { helper(); }',
        cursorOffset: 16,
      );

      expect(location, isNotNull);
      expect(location!.path, target);
      expect(location.line, 3);
      expect(location.character, 6);
      expect(process.requestMethods, contains('textDocument/definition'));
    });

    test('maps a LocationLink result to its selection range', () async {
      final root = Directory.current.path;
      final target = '$root/lib/target.dart';
      final process = _FakeLanguageServerProcess(
        definitionResult: [
          {
            'targetUri': Uri.file(target).toString(),
            'targetRange': {
              'start': {'line': 10, 'character': 0},
              'end': {'line': 12, 'character': 1},
            },
            'targetSelectionRange': {
              'start': {'line': 10, 'character': 7},
              'end': {'line': 10, 'character': 13},
            },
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
        text: 'void main() { helper(); }',
      );
      await ready;

      final location = await service.provideDefinition(
        path: path,
        documentText: 'void main() { helper(); }',
        cursorOffset: 16,
      );

      expect(location?.path, target);
      expect(location?.line, 10);
      expect(location?.character, 7);
    });

    test('returns null when the server has no definition', () async {
      final root = Directory.current.path;
      final process = _FakeLanguageServerProcess();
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

      expect(
        await service.provideDefinition(
          path: path,
          documentText: 'void main() {}',
          cursorOffset: 5,
        ),
        isNull,
      );
    });
  });

  test('workspace openLocation opens the target and converts offset', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-def-ws-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final targetFile = File(p.join(sandbox.path, 'target.dart'));
    await targetFile.writeAsString('// a\n// b\nvoid helper() {}\n');
    final mainFile = File(p.join(sandbox.path, 'main.dart'));
    await mainFile.writeAsString('void main() { helper(); }\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    addTearDown(workspace.dispose);
    final mainEntry = files.firstWhere((f) => f.name == 'main.dart');
    await workspace.open(mainEntry);

    final (buffer, offset) = await workspace.openLocation(
      EditorLanguageLocation(
        path: targetFile.path,
        line: 2,
        character: 5,
      ),
    );

    expect(buffer.file.name, 'target.dart');
    expect(buffer.controller.document.positionForOffset(offset).line, 2);
    expect(buffer.controller.document.positionForOffset(offset).column, 5);
    expect(workspace.activeBuffer, same(buffer));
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

final class _FakeLanguageServerProcess implements Process {
  _FakeLanguageServerProcess({this.definitionResult});

  final Object? definitionResult;
  late final _LanguageServerConsumer _consumer = _LanguageServerConsumer(this);
  final StreamController<List<int>> _stdout = StreamController();
  late final IOSink _stdin = IOSink(_consumer);
  final Completer<int> _exitCode = Completer();

  final List<String> requestMethods = [];

  @override
  Stream<List<int>> get stdout => _stdout.stream;

  @override
  IOSink get stdin => _stdin;

  @override
  Stream<List<int>> get stderr => Stream.empty();

  @override
  Future<int> get exitCode => _exitCode.future;

  @override
  int get pid => 1;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    if (!_exitCode.isCompleted) _exitCode.complete(0);
    return true;
  }

  void respond(Object? id, Object? result) {
    final response = jsonEncode({
      'jsonrpc': '2.0',
      'id': id,
      'result': result,
    });
    final bytes = utf8.encode(response);
    _stdout.add(utf8.encode('Content-Length: ${bytes.length}\r\n\r\n'));
    _stdout.add(bytes);
  }
}

/// Parses Content-Length framed JSON-RPC and answers `initialize`
/// and `textDocument/definition` requests.
final class _LanguageServerConsumer implements StreamConsumer<List<int>> {
  _LanguageServerConsumer(this.process);

  final _FakeLanguageServerProcess process;
  final _buffer = <int>[];

  @override
  Future<bool> addStream(Stream<List<int>> stream) async {
    await for (final chunk in stream) {
      _buffer.addAll(chunk);
      _drainFrames();
    }
    return true;
  }

  void _drainFrames() {
    while (true) {
      final headerEnd = _findHeaderEnd();
      if (headerEnd == null) return;
      final header = utf8.decode(_buffer.sublist(0, headerEnd));
      final length = int.tryParse(
            RegExp(r'Content-Length: (\d+)').firstMatch(header)?.group(1) ?? '',
          ) ??
          0;
      final bodyStart = headerEnd + 4;
      if (_buffer.length < bodyStart + length) return;
      final body = utf8.decode(_buffer.sublist(bodyStart, bodyStart + length));
      _buffer.removeRange(0, bodyStart + length);
      _handle(body);
    }
  }

  int? _findHeaderEnd() {
    for (var i = 0; i + 3 < _buffer.length; i++) {
      if (_buffer[i] == 13 &&
          _buffer[i + 1] == 10 &&
          _buffer[i + 2] == 13 &&
          _buffer[i + 3] == 10) {
        return i;
      }
    }
    return null;
  }

  void _handle(String body) {
    final message = jsonDecode(body) as Map<String, dynamic>;
    final method = message['method'] as String?;
    final id = message['id'];
    if (method != null) process.requestMethods.add(method);
    if (id == null) return; // notification
    switch (method) {
      case 'initialize':
        process.respond(id, {'capabilities': <String, Object?>{}});
      case 'textDocument/definition':
        process.respond(id, process.definitionResult);
      default:
        process.respond(id, null);
    }
  }

  @override
  Future<void> close() async {}
}
