import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A fake language-server process speaking Content-Length framed
/// JSON-RPC over in-memory stdio, for editor LSP service tests.
/// Configure canned results per method via constructor fields;
/// verbs without a configured result answer `null`.
final class FakeLanguageServerProcess implements Process {
  FakeLanguageServerProcess({
    this.codeActionResult,
    this.inlayHintResult,
    this.referencesResult,
    this.formattingResult,
    this.renameResult,
    this.documentSymbolsResult,
    this.signatureHelpResult,
    this.hoverResult,
    this.completionResult,
    this.definitionResult,
    this.declarationResult,
    this.typeDefinitionResult,
    this.implementationResult,
    this.callHierarchyPrepareResult,
    this.callHierarchyIncomingResult,
    this.callHierarchyOutgoingResult,
    this.errorMethods = const {},
  });

  final Object? codeActionResult;
  final Object? inlayHintResult;
  final Object? referencesResult;
  final Object? formattingResult;
  final Object? renameResult;
  final Object? documentSymbolsResult;
  final Object? signatureHelpResult;
  final Object? hoverResult;
  final Object? completionResult;
  final Object? definitionResult;
  final Object? declarationResult;
  final Object? typeDefinitionResult;
  final Object? implementationResult;
  final Object? callHierarchyPrepareResult;
  final Object? callHierarchyIncomingResult;
  final Object? callHierarchyOutgoingResult;

  /// Methods answered with a `-32601` (method not found) error
  /// instead of their canned result.
  final Set<String> errorMethods;
  late final FakeLanguageServerConsumer _consumer = FakeLanguageServerConsumer(this);
  final StreamController<List<int>> _stdout = StreamController();
  late final IOSink _stdin = IOSink(_consumer);
  final Completer<int> _exitCode = Completer();

  final List<String> requestMethods = [];
  String? executedCommand;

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

  void respondError(Object? id, int code, String message) {
    final response = jsonEncode({
      'jsonrpc': '2.0',
      'id': id,
      'error': {'code': code, 'message': message},
    });
    final bytes = utf8.encode(response);
    _stdout.add(utf8.encode('Content-Length: ${bytes.length}\r\n\r\n'));
    _stdout.add(bytes);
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

/// Parses Content-Length framed JSON-RPC and answers `initialize`,
/// `textDocument/codeAction`, and `workspace/executeCommand`.
final class FakeLanguageServerConsumer implements StreamConsumer<List<int>> {
  FakeLanguageServerConsumer(this.process);

  final FakeLanguageServerProcess process;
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
      final length =
          int.tryParse(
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
    if (id == null) return;
    if (method != null && process.errorMethods.contains(method)) {
      process.respondError(id, -32601, 'method not found: $method');
      return;
    }
    switch (method) {
      case 'initialize':
        process.respond(id, {'capabilities': <String, Object?>{}});
      case 'textDocument/codeAction':
        process.respond(id, process.codeActionResult);
      case 'textDocument/inlayHint':
        process.respond(id, process.inlayHintResult);
      case 'textDocument/references':
        process.respond(id, process.referencesResult);
      case 'textDocument/formatting':
        process.respond(id, process.formattingResult);
      case 'textDocument/rename':
        process.respond(id, process.renameResult);
      case 'textDocument/documentSymbol':
        process.respond(id, process.documentSymbolsResult);
      case 'textDocument/signatureHelp':
        process.respond(id, process.signatureHelpResult);
      case 'textDocument/hover':
        process.respond(id, process.hoverResult);
      case 'textDocument/completion':
        process.respond(id, process.completionResult);
      case 'textDocument/definition':
        process.respond(id, process.definitionResult);
      case 'textDocument/declaration':
        process.respond(id, process.declarationResult);
      case 'textDocument/typeDefinition':
        process.respond(id, process.typeDefinitionResult);
      case 'textDocument/implementation':
        process.respond(id, process.implementationResult);
      case 'textDocument/prepareCallHierarchy':
        process.respond(id, process.callHierarchyPrepareResult);
      case 'callHierarchy/incomingCalls':
        process.respond(id, process.callHierarchyIncomingResult);
      case 'callHierarchy/outgoingCalls':
        process.respond(id, process.callHierarchyOutgoingResult);
      case 'workspace/executeCommand':
        final params = message['params'] as Map<String, dynamic>?;
        process.executedCommand = params?['command'] as String?;
        process.respond(id, null);
      default:
        process.respond(id, null);
    }
  }

  @override
  Future<void> close() async {}
}
