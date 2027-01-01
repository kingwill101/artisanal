import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:artisanal/editor_core.dart'
    show
        EditorClipboardProvider,
        EditorCompletionItem,
        EditorCompletionKind,
        EditorCompletionRequest,
        EditorCompletionResult,
        TextDiagnosticSeverity,
        TextDocument,
        TextSelectionRange,
        parseSnippet;
import 'package:artisanal/style.dart' show EllipsisChars;
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart';
import 'package:stream_channel/stream_channel.dart';

import 'editor_language_service.dart';

typedef LanguageServerProcessStarter = Future<Process> Function();

/// [EditorClipboardProvider] backed by the platform clipboard tool
/// (`pbpaste` on macOS, `wl-paste`/`xclip`/`xsel` on Linux,
/// PowerShell `Get-Clipboard` on Windows). Returns null when no
/// tool is available or exits non-zero.
final class SystemEditorClipboardProvider implements EditorClipboardProvider {
  const SystemEditorClipboardProvider();

  @override
  Future<String?> readText() async {
    for (final command in _clipboardReadCommands()) {
      try {
        final result = await Process.run(command.$1, command.$2);
        if (result.exitCode == 0) return result.stdout as String;
      } catch (_) {
        continue;
      }
    }
    return null;
  }
}

List<(String, List<String>)> _clipboardReadCommands() {
  if (Platform.isLinux) {
    return const <(String, List<String>)>[
      ('wl-paste', <String>[]),
      ('xclip', <String>['-selection', 'clipboard', '-o']),
      ('xsel', <String>['--clipboard', '--output']),
    ];
  }
  if (Platform.isMacOS) {
    return const <(String, List<String>)>[('pbpaste', <String>[])];
  }
  if (Platform.isWindows) {
    return const <(String, List<String>)>[
      (
        'powershell',
        <String>['-NoProfile', '-Command', 'Get-Clipboard'],
      ),
    ];
  }
  return const <(String, List<String>)>[];
}

/// LSP client for the Dart language server shipped with the Dart SDK.
///
/// Protocol framing, typed messages, requests, and lifecycle state are
/// delegated to `package:pro_lsp`.
class DartLanguageService implements EditorLanguageService, EditorInlayHintProvider {
  DartLanguageService({
    required this.workspaceRoot,
    this._startProcess,
    this.changeDebounce = const Duration(milliseconds: 180),
    this.snippetVariables = const {},
    EditorClipboardProvider? clipboardProvider,
  }) : clipboardProvider =
           clipboardProvider ?? const SystemEditorClipboardProvider();

  /// Extra snippet variables, merged over the computed context —
  /// explicit entries win (including a configured `$CLIPBOARD`).
  final Map<String, String> snippetVariables;

  /// Clipboard source for snippet `$CLIPBOARD` when the request did
  /// not already resolve it. Defaults to the system clipboard tool.
  final EditorClipboardProvider clipboardProvider;

  final String workspaceRoot;
  final LanguageServerProcessStarter? _startProcess;
  final Duration changeDebounce;
  final StreamController<EditorLanguageEvent> _events =
      StreamController.broadcast(sync: true);
  final Map<String, _DartDocument> _documents = {};

  Future<LspClient>? _startingClient;
  LspClient? _client;
  // Stop sending on local disposal, process exit, or an observed closed-client
  // error. The send guard also covers transport closure before process exit.
  bool _clientCanSendNotifications = false;
  Process? _process;
  StreamSubscription<String>? _stderrSubscription;
  bool _disposed = false;

  @override
  Stream<EditorLanguageEvent> get events => _events.stream;

  /// The language id this service owns. Subclasses override to
  /// serve another language over the same LSP machinery.
  String get serviceLanguageId => 'dart';

  /// LSP `languageId` sent in `didOpen` for documents.
  LanguageKind get documentLanguageKind => LanguageKind.dart;

  /// Human-readable service name for status messages.
  String get serviceLabel => 'Dart';

  String get _serviceLabelText => '$serviceLabel LSP';

  /// Fallback diagnostic source when the server omits one.
  String get diagnosticSourceFallback => 'dart';

  /// Starts the language server process. Subclasses override to
  /// launch their server command instead of `dart language-server`.
  Future<Process> startLanguageServerProcess() =>
      _startProcess?.call() ??
      Process.start('dart', const [
        'language-server',
        '--protocol=lsp',
      ], workingDirectory: workspaceRoot);

  @override
  bool supports(String languageId) => languageId == serviceLanguageId;

  @override
  void openDocument({
    required String path,
    required String languageId,
    required String text,
  }) {
    if (_disposed || !supports(languageId) || _documents.containsKey(path)) {
      return;
    }
    final document = _DartDocument(path: path, text: text);
    _documents[path] = document;
    final opening = _openDocument(document);
    document.opening = opening;
    unawaited(opening);
  }

  Future<void> _openDocument(_DartDocument document) async {
    try {
      final client = await _ensureClient();
      if (_disposed || !_documents.containsKey(document.path)) return;
      final sent = _trySendNotification(client, () {
        client.server.textDocument.didOpen(
          DidOpenTextDocumentParams(
            textDocument: TextDocumentItem(
              uri: document.uri,
              languageId: documentLanguageKind,
              version: document.version,
              text: document.text,
            ),
          ),
        );
      });
      if (!sent) return;
      document.opened = true;
      document.lastSentVersion = document.version;
    } catch (error) {
      _emit(EditorLanguageStatus('$_serviceLabelText failed: $error', ready: false));
    }
  }

  @override
  void changeDocument({required String path, required String text}) {
    final document = _documents[path];
    if (_disposed || document == null || document.text == text) return;
    document
      ..text = text
      ..version += 1
      ..changeTimer?.cancel()
      ..changeTimer = Timer(changeDebounce, () => _publishChange(document));
  }

  void _publishChange(_DartDocument document) {
    final client = _client;
    if (_disposed ||
        client == null ||
        !document.opened ||
        document.lastSentVersion == document.version) {
      return;
    }
    final sent = _trySendNotification(client, () {
      client.server.textDocument.didChange(
        DidChangeTextDocumentParams(
          textDocument: VersionedTextDocumentIdentifier(
            uri: document.uri,
            version: document.version,
          ),
          contentChanges: [
            TextDocumentContentChangeEvent.textDocumentContentChangeWholeDocument(
              TextDocumentContentChangeWholeDocument(text: document.text),
            ),
          ],
        ),
      );
    });
    if (sent) document.lastSentVersion = document.version;
  }

  @override
  void closeDocument(String path) {
    final document = _documents.remove(path);
    if (document == null) return;
    document.changeTimer?.cancel();
    if (document.opened) {
      final client = _client;
      if (client != null) {
        _trySendNotification(client, () {
          client.server.textDocument.didClose(
            DidCloseTextDocumentParams(
              textDocument: TextDocumentIdentifier(uri: document.uri),
            ),
          );
        });
      }
    }
  }

  @override
  void saveDocument({required String path, required String text}) {
    final document = _documents[path];
    if (document == null || !document.opened) return;
    final client = _client;
    if (client == null) return;
    _trySendNotification(client, () {
      client.server.textDocument.didSave(
        DidSaveTextDocumentParams(
          textDocument: TextDocumentIdentifier(uri: document.uri),
          text: text,
        ),
      );
    });
  }

  /// Whether [error] is the LSP `ContentModified` (-32801)
  /// response: the server's document snapshot went stale while the
  /// request was being processed (e.g. rust-analyzer still indexing
  /// after `didOpen`). Callers treat it as "no result yet" and may
  /// retry; it is never a user-facing failure.
  static bool _isContentModified(Object error) =>
      error is LspException && error.code == LspErrorCodes.contentModified;

  /// Whether [error] is the LSP `MethodNotFound` (-32601)
  /// response: the server does not implement the request (e.g.
  /// call hierarchy on servers without it). Treated like an
  /// unsupported feature: callers return no result.
  static bool _isMethodNotFound(Object error) =>
      error is LspException && error.code == LspErrorCodes.methodNotFound;

  static bool _isUnavailable(Object error) =>
      _isContentModified(error) || _isMethodNotFound(error);

  /// Sends a notification unless the transport has already disconnected.
  ///
  /// The explicit `StateError` check handles the small synchronous window
  /// between checking our lifecycle flag and `json_rpc_2` checking its own
  /// closed flag. Other errors remain visible to the caller.
  bool _trySendNotification(LspClient client, void Function() send) {
    if (_disposed ||
        !identical(_client, client) ||
        !_clientCanSendNotifications) {
      return false;
    }
    try {
      send();
      return true;
    } on StateError catch (error) {
      if (error.message != 'The client is closed.') rethrow;
      _clientCanSendNotifications = false;
      return false;
    }
  }

  @override
  Future<EditorCompletionResult> provideCompletions({
    required String path,
    required EditorCompletionRequest request,
  }) async {
    final document = _documents[path];
    if (_disposed || document == null) return const EditorCompletionResult();

    changeDocument(path: path, text: request.documentText);
    await document.opening;
    final client = _client;
    if (_disposed || client == null || !document.opened) {
      return const EditorCompletionResult();
    }

    document.changeTimer?.cancel();
    _publishChange(document);
    final editorDocument = TextDocument(text: request.documentText);
    final position = toEditorLanguagePosition(
      editorDocument,
      request.cursorOffset,
    );
    final CompletionResult result;
    try {
      result = await client.server.textDocument.completion(
        CompletionParams(
          textDocument: TextDocumentIdentifier(uri: document.uri),
          position: Position(line: position.line, character: position.character),
        ),
        timeout: const Duration(seconds: 5),
      );
    } on LspException catch (error) {
      if (_isContentModified(error)) return const EditorCompletionResult();
      rethrow;
    }
    if (result.isNull) return const EditorCompletionResult();

    final completionList = result.asCompletionList;
    final items =
        completionList?.items ??
        result.asCompletionItemList ??
        const <CompletionItem>[];

    // Resolve `$CLIPBOARD` once for snippet items that reference
    // it: request-resolved text wins, then the configured variable
    // (already in snippetVariables), then the clipboard provider.
    var clipboardText = request.clipboardText;
    if (clipboardText == null &&
        !snippetVariables.containsKey('CLIPBOARD') &&
        items.any(
          (item) =>
              item.insertTextFormat == InsertTextFormat.snippet &&
              (item.insertText ?? item.label).contains('CLIPBOARD'),
        )) {
      try {
        clipboardText = await clipboardProvider.readText();
      } catch (_) {
        clipboardText = null;
      }
    }

    return EditorCompletionResult(
      items: [
        for (final item in items)
          _toEditorCompletion(
            editorDocument,
            request.cursorOffset,
            item,
            path,
            selectionStart: request.selectionStartOffset,
            selectionEnd: request.selectionEndOffset,
            selectionRanges: request.selectionRanges,
            clipboardText: clipboardText,
            extraVariables: snippetVariables,
          ),
      ],
      isIncomplete: completionList?.isIncomplete ?? false,
    );
  }

  @override
  Future<EditorLanguageHover?> provideHover({
    required String path,
    required String documentText,
    required int cursorOffset,
  }) async {
    final document = _documents[path];
    if (_disposed || document == null) return null;

    changeDocument(path: path, text: documentText);
    await document.opening;
    final client = _client;
    if (_disposed || client == null || !document.opened) return null;

    document.changeTimer?.cancel();
    _publishChange(document);
    final editorDocument = TextDocument(text: documentText);
    final position = toEditorLanguagePosition(editorDocument, cursorOffset);
    final Hover? hover;
    try {
      hover = await client.server.textDocument.hover(
        HoverParams(
          textDocument: TextDocumentIdentifier(uri: document.uri),
          position: Position(line: position.line, character: position.character),
        ),
        timeout: const Duration(seconds: 5),
      );
    } on LspException catch (error) {
      if (_isContentModified(error)) return null;
      rethrow;
    }
    if (hover == null) return null;

    final contents = _hoverContents(hover.contents.toJson()).trim();
    if (contents.isEmpty) return null;
    final range = hover.range;
    return EditorLanguageHover(
      contents: contents,
      startOffset: range == null
          ? null
          : editorOffsetForLanguagePosition(
              editorDocument,
              range.start.line,
              range.start.character,
            ),
      endOffset: range == null
          ? null
          : editorOffsetForLanguagePosition(
              editorDocument,
              range.end.line,
              range.end.character,
              roundUp: true,
            ),
    );
  }

  @override
  Future<List<EditorInlayHint>> provideInlayHints({
    required String path,
    required String documentText,
    required EditorLanguagePosition start,
    required EditorLanguagePosition end,
  }) async {
    final document = _documents[path];
    if (_disposed || document == null) return const [];
    changeDocument(path: path, text: documentText);
    await document.opening;
    final client = _client;
    if (_disposed || client == null || !document.opened) return const [];

    document.changeTimer?.cancel();
    _publishChange(document);
    final hints = await client.server.textDocument.inlayHint(
      InlayHintParams(
        textDocument: TextDocumentIdentifier(uri: document.uri),
        range: Range(
          start: Position(line: start.line, character: start.character),
          end: Position(line: end.line, character: end.character),
        ),
      ),
      timeout: const Duration(seconds: 5),
    );
    if (hints == null) return const [];
    return [
      for (final hint in hints)
        EditorInlayHint(
          line: hint.position.line,
          character: hint.position.character,
          text:
              '${hint.paddingLeft == true ? ' ' : ''}'
              '${hint.label.asString ?? hint.label.asPartList?.map((part) => part.value).join() ?? ''}'
              '${hint.paddingRight == true ? ' ' : ''}',
        ),
    ];
  }

  @override
  Future<EditorLanguageLocation?> provideDefinition({
    required String path,
    required String documentText,
    required int cursorOffset,
  }) async {
    final document = _documents[path];
    if (_disposed || document == null) return null;

    changeDocument(path: path, text: documentText);
    await document.opening;
    final client = _client;
    if (_disposed || client == null || !document.opened) return null;

    document.changeTimer?.cancel();
    _publishChange(document);
    final editorDocument = TextDocument(text: documentText);
    final position = toEditorLanguagePosition(editorDocument, cursorOffset);
    final DefinitionResult result;
    try {
      result = await client.server.textDocument.definition(
        DefinitionParams(
          textDocument: TextDocumentIdentifier(uri: document.uri),
          position: Position(line: position.line, character: position.character),
        ),
        timeout: const Duration(seconds: 5),
      );
    } on LspException catch (error) {
      if (_isContentModified(error)) return null;
      rethrow;
    }
    if (result.isNull) return null;
    return _parseDefinitionResult(result.toJson());
  }

  /// Shared preparation for position-based requests: syncs the
  /// document, then returns the client/document/position triple,
  /// or null when the document is not (yet) open.
  Future<
    ({
      _DartDocument document,
      LspClient client,
      TextDocument editorDocument,
      EditorLanguagePosition position,
    })?
  >
  _prepareRequest(String path, String documentText, int cursorOffset) async {
    final document = _documents[path];
    if (_disposed || document == null) return null;

    changeDocument(path: path, text: documentText);
    await document.opening;
    final client = _client;
    if (_disposed || client == null || !document.opened) return null;

    document.changeTimer?.cancel();
    _publishChange(document);
    final editorDocument = TextDocument(text: documentText);
    return (
      document: document,
      client: client,
      editorDocument: editorDocument,
      position: toEditorLanguagePosition(editorDocument, cursorOffset),
    );
  }

  Future<EditorLanguageLocation?> _provideGotoLocation(
    String path,
    String documentText,
    int cursorOffset,
    Future<EditorLanguageLocation?> Function(
      LspClient client,
      _DartDocument document,
      Position position,
    )
    request,
  ) async {
    final prepared = await _prepareRequest(path, documentText, cursorOffset);
    if (prepared == null) return null;
    try {
      return await request(
        prepared.client,
        prepared.document,
        Position(
          line: prepared.position.line,
          character: prepared.position.character,
        ),
      );
    } on LspException catch (error) {
      if (_isUnavailable(error)) return null;
      rethrow;
    }
  }

  @override
  Future<EditorLanguageLocation?> provideDeclaration({
    required String path,
    required String documentText,
    required int cursorOffset,
  }) => _provideGotoLocation(path, documentText, cursorOffset, (
    client,
    document,
    position,
  ) async {
    final result = await client.server.textDocument.declaration(
      DeclarationParams(
        textDocument: TextDocumentIdentifier(uri: document.uri),
        position: position,
      ),
      timeout: const Duration(seconds: 5),
    );
    return result.isNull ? null : _parseDefinitionResult(result.toJson());
  });

  @override
  Future<EditorLanguageLocation?> provideTypeDefinition({
    required String path,
    required String documentText,
    required int cursorOffset,
  }) => _provideGotoLocation(path, documentText, cursorOffset, (
    client,
    document,
    position,
  ) async {
    final result = await client.server.textDocument.typeDefinition(
      TypeDefinitionParams(
        textDocument: TextDocumentIdentifier(uri: document.uri),
        position: position,
      ),
      timeout: const Duration(seconds: 5),
    );
    return result.isNull ? null : _parseDefinitionResult(result.toJson());
  });

  @override
  Future<EditorLanguageLocation?> provideImplementation({
    required String path,
    required String documentText,
    required int cursorOffset,
  }) => _provideGotoLocation(path, documentText, cursorOffset, (
    client,
    document,
    position,
  ) async {
    final result = await client.server.textDocument.implementation(
      ImplementationParams(
        textDocument: TextDocumentIdentifier(uri: document.uri),
        position: position,
      ),
      timeout: const Duration(seconds: 5),
    );
    return result.isNull ? null : _parseDefinitionResult(result.toJson());
  });

  @override
  Future<List<EditorCallHierarchyItem>> provideCallHierarchy({
    required String path,
    required String documentText,
    required int cursorOffset,
    required EditorCallHierarchyDirection direction,
    int maxDepth = 3,
  }) async {
    final prepared = await _prepareRequest(path, documentText, cursorOffset);
    if (prepared == null || maxDepth < 1) return const [];
    final client = prepared.client;
    final document = prepared.document;

    final List<CallHierarchyItem>? roots;
    try {
      roots = await client.server.textDocument.prepareCallHierarchy(
        CallHierarchyPrepareParams(
          textDocument: TextDocumentIdentifier(uri: document.uri),
          position: Position(
            line: prepared.position.line,
            character: prepared.position.character,
          ),
        ),
        timeout: const Duration(seconds: 5),
      );
    } on LspException catch (error) {
      if (_isUnavailable(error)) return const [];
      rethrow;
    }
    if (roots == null || roots.isEmpty) return const [];

    String keyFor(CallHierarchyItem item) =>
        '${item.uri}:${item.selectionRange.start.line}:'
        '${item.selectionRange.start.character}:${item.name}';

    final visited = <String>{};
    Future<EditorCallHierarchyItem> build(
      CallHierarchyItem item,
      int depth,
    ) async {
      visited.add(keyFor(item));
      var children = const <EditorCallHierarchyItem>[];
      if (depth < maxDepth) {
        try {
          final List<CallHierarchyItem> childItems;
          if (direction == EditorCallHierarchyDirection.incoming) {
            final calls = await client.server.callHierarchy.incomingCalls(
              CallHierarchyIncomingCallsParams(item: item),
              timeout: const Duration(seconds: 5),
            );
            childItems = [for (final call in calls ?? const []) call.from];
          } else {
            final calls = await client.server.callHierarchy.outgoingCalls(
              CallHierarchyOutgoingCallsParams(item: item),
              timeout: const Duration(seconds: 5),
            );
            childItems = [for (final call in calls ?? const []) call.to];
          }
          children = [
            for (final child in childItems)
              if (!visited.contains(keyFor(child))) await build(child, depth + 1),
          ];
        } on LspException catch (error) {
          if (!_isUnavailable(error)) rethrow;
        }
      }
      return EditorCallHierarchyItem(
        name: item.name,
        location: _toEditorLocation(
          item.uri,
          item.selectionRange.start,
        ),
        detail: item.detail ?? '',
        children: children,
      );
    }

    return [for (final root in roots) await build(root, 1)];
  }

  @override
  Future<List<EditorLanguageCodeAction>> provideCodeActions({
    required String path,
    required String documentText,
    required EditorCodeActionRequest request,
  }) async {
    final document = _documents[path];
    if (_disposed || document == null) return const [];

    changeDocument(path: path, text: documentText);
    await document.opening;
    final client = _client;
    if (_disposed || client == null || !document.opened) return const [];

    document.changeTimer?.cancel();
    _publishChange(document);
    final raw = await client.server.textDocument.codeAction(
      CodeActionParams(
        textDocument: TextDocumentIdentifier(uri: document.uri),
        range: Range(
          start: Position(
            line: request.start.line,
            character: request.start.character,
          ),
          end: Position(
            line: request.end.line,
            character: request.end.character,
          ),
        ),
        context: CodeActionContext(
          diagnostics: [
            for (final d in request.diagnostics)
              Diagnostic(
                range: Range(
                  start: Position(line: d.startLine, character: d.startCharacter),
                  end: Position(line: d.endLine, character: d.endCharacter),
                ),
                severity: _lspSeverity(d.severity),
                message: DiagnosticMessage.string(d.message),
                code: d.code == null ? null : DiagnosticCode.string(d.code!),
                source: d.source,
              ),
          ],
        ),
      ),
      timeout: const Duration(seconds: 5),
    );
    if (raw == null) return const [];
    return [for (final item in raw) if (item is Map) _parseCodeAction(item)];
  }

  EditorLanguageCodeAction _parseCodeAction(Map<dynamic, dynamic> item) {
    final map = item.cast<String, dynamic>();
    final title = map['title'] as String? ?? 'Code action';
    final rawCommand = map['command'];
    // A bare Command has a string `command`; a CodeAction's is an object.
    if (rawCommand is String) {
      return EditorLanguageCodeAction(
        title: title,
        command: EditorLanguageCommand(
          title: title,
          name: rawCommand,
          arguments: _objectList(map['arguments']),
        ),
      );
    }
    final action = CodeAction.fromJson(map);
    return EditorLanguageCodeAction(
      title: action.title,
      kind: action.kind?.value,
      isPreferred: action.isPreferred ?? false,
      edit: action.edit == null ? null : _parseWorkspaceEdit(action.edit!.toJson()),
      command: action.command == null
          ? null
          : EditorLanguageCommand(
              title: action.command!.title,
              name: action.command!.command,
              arguments: [
                for (final arg in action.command!.arguments ?? const [])
                  arg.toJson(),
              ],
            ),
    );
  }

  EditorLanguageWorkspaceEdit _parseWorkspaceEdit(Map<String, dynamic> edit) {
    final byPath = <String, List<EditorLanguageTextEdit>>{};
    var fileOperations = 0;

    void addEdits(String uri, List<dynamic> edits) {
      final parsed = Uri.parse(uri);
      final path = parsed.isScheme('file') ? parsed.toFilePath() : uri;
      byPath.putIfAbsent(path, () => []).addAll(edits.map(_parseTextEdit));
    }

    final changes = edit['changes'];
    if (changes is Map) {
      changes.forEach((uri, edits) {
        if (edits is List) addEdits(uri as String, edits);
      });
    }
    final documentChanges = edit['documentChanges'];
    if (documentChanges is List) {
      for (final item in documentChanges) {
        if (item is! Map) continue;
        final kind = item['kind'] as String?;
        if (kind == 'create' || kind == 'rename' || kind == 'delete') {
          fileOperations++;
          continue;
        }
        final textDocument = item['textDocument'];
        final edits = item['edits'];
        if (textDocument is Map && edits is List) {
          addEdits(textDocument['uri'] as String, edits);
        }
      }
    }
    return EditorLanguageWorkspaceEdit(
      editsByPath: byPath,
      fileOperationCount: fileOperations,
    );
  }

  EditorLanguageTextEdit _parseTextEdit(dynamic raw) {
    final edit = TextEdit.fromJson((raw as Map).cast<String, dynamic>());
    return EditorLanguageTextEdit(
      startLine: edit.range.start.line,
      startCharacter: edit.range.start.character,
      endLine: edit.range.end.line,
      endCharacter: edit.range.end.character,
      newText: edit.newText,
    );
  }

  List<Object?> _objectList(Object? raw) {
    if (raw is! List) return const [];
    return [for (final item in raw) item is Map || item is List ? item : item];
  }

  @override
  Future<void> executeCommand({
    required String name,
    List<Object?> arguments = const [],
  }) async {
    final client = _client;
    if (_disposed || client == null) return;
    await client.server.workspace.executeCommand(
      ExecuteCommandParams(
        command: name,
        arguments: [for (final arg in arguments) LSPAny.fromJson(arg)],
      ),
      timeout: const Duration(seconds: 5),
    );
  }

  /// Parses a raw `textDocument/definition` result.
  ///
  /// The generated union accessors cannot be used for link results
  /// received over the wire (`asDefinitionLinkList` checks the
  /// decoded value against `List<DefinitionLink>`, and
  /// `asDefinition` then misreads links as locations), so dispatch
  /// on the raw JSON shape instead: a map is a Location, a list of
  /// `targetUri` maps is LocationLinks, any other list is Locations.
  EditorLanguageLocation? _parseDefinitionResult(Object? raw) {
    if (raw is Map<String, dynamic>) {
      final location = Location.fromJson(raw);
      return _toEditorLocation(location.uri, location.range.start);
    }
    if (raw is List && raw.isNotEmpty) {
      final first = raw.first;
      if (first is Map && first.containsKey('targetUri')) {
        final link = DefinitionLink.fromJson(
          Map<String, dynamic>.from(first),
        );
        return _toEditorLocation(
          link.targetUri,
          link.targetSelectionRange.start,
        );
      }
      if (first is Map) {
        final location = Location.fromJson(Map<String, dynamic>.from(first));
        return _toEditorLocation(location.uri, location.range.start);
      }
    }
    return null;
  }

  @override
  Future<List<EditorLanguageLocation>> provideReferences({
    required String path,
    required String documentText,
    required int cursorOffset,
    bool includeDeclaration = true,
  }) async {
    final document = _documents[path];
    if (_disposed || document == null) return const [];

    changeDocument(path: path, text: documentText);
    await document.opening;
    final client = _client;
    if (_disposed || client == null || !document.opened) return const [];

    document.changeTimer?.cancel();
    _publishChange(document);
    final editorDocument = TextDocument(text: documentText);
    final position = toEditorLanguagePosition(editorDocument, cursorOffset);
    final result = await client.server.textDocument.references(
      ReferenceParams(
        textDocument: TextDocumentIdentifier(uri: document.uri),
        position: Position(line: position.line, character: position.character),
        context: ReferenceContext(includeDeclaration: includeDeclaration),
      ),
      timeout: const Duration(seconds: 5),
    );
    if (result == null) return const [];
    return [
      for (final location in result)
        _toEditorLocation(location.uri, location.range.start),
    ];
  }

  @override
  Future<List<EditorLanguageTextEdit>> provideFormatting({
    required String path,
    required String documentText,
    int tabSize = 2,
    bool insertSpaces = true,
  }) async {
    final document = _documents[path];
    if (_disposed || document == null) return const [];

    changeDocument(path: path, text: documentText);
    await document.opening;
    final client = _client;
    if (_disposed || client == null || !document.opened) return const [];

    document.changeTimer?.cancel();
    _publishChange(document);
    final result = await client.server.textDocument.formatting(
      DocumentFormattingParams(
        textDocument: TextDocumentIdentifier(uri: document.uri),
        options: FormattingOptions(tabSize: tabSize, insertSpaces: insertSpaces),
      ),
      timeout: const Duration(seconds: 5),
    );
    if (result == null) return const [];
    return [
      for (final edit in result)
        EditorLanguageTextEdit(
          startLine: edit.range.start.line,
          startCharacter: edit.range.start.character,
          endLine: edit.range.end.line,
          endCharacter: edit.range.end.character,
          newText: edit.newText,
        ),
    ];
  }

  @override
  Future<EditorLanguageWorkspaceEdit?> renameSymbol({
    required String path,
    required String documentText,
    required int cursorOffset,
    required String newName,
  }) async {
    final document = _documents[path];
    if (_disposed || document == null) return null;

    changeDocument(path: path, text: documentText);
    await document.opening;
    final client = _client;
    if (_disposed || client == null || !document.opened) return null;

    document.changeTimer?.cancel();
    _publishChange(document);
    final editorDocument = TextDocument(text: documentText);
    final position = toEditorLanguagePosition(editorDocument, cursorOffset);
    final edit = await client.server.textDocument.rename(
      RenameParams(
        textDocument: TextDocumentIdentifier(uri: document.uri),
        position: Position(line: position.line, character: position.character),
        newName: newName,
      ),
      timeout: const Duration(seconds: 5),
    );
    if (edit == null) return null;
    return _parseWorkspaceEdit(edit.toJson());
  }

  @override
  Future<List<EditorDocumentSymbol>> documentSymbols({
    required String path,
    required String documentText,
  }) async {
    final document = _documents[path];
    if (_disposed || document == null) return const [];

    changeDocument(path: path, text: documentText);
    await document.opening;
    final client = _client;
    if (_disposed || client == null || !document.opened) return const [];

    document.changeTimer?.cancel();
    _publishChange(document);
    final result = await client.server.textDocument.documentSymbol(
      DocumentSymbolParams(textDocument: TextDocumentIdentifier(uri: document.uri)),
      timeout: const Duration(seconds: 5),
    );
    final hierarchical = result.asDocumentSymbolList;
    if (hierarchical != null) {
      final flattened = <EditorDocumentSymbol>[];
      void visit(DocumentSymbol symbol, int depth) {
        flattened.add(
          EditorDocumentSymbol(
            name: symbol.name,
            kind: _symbolKindName(symbol.kind),
            depth: depth,
            location: _toEditorLocation(
              document.uri,
              symbol.selectionRange.start,
            ),
          ),
        );
        for (final child in symbol.children ?? const <DocumentSymbol>[]) {
          visit(child, depth + 1);
        }
      }

      for (final symbol in hierarchical) {
        visit(symbol, 0);
      }
      return flattened;
    }
    final flat = result.asSymbolInformationList;
    if (flat == null) return const [];
    return [
      for (final symbol in flat)
        EditorDocumentSymbol(
          name: symbol.name,
          kind: _symbolKindName(symbol.kind),
          location: _toEditorLocation(
            symbol.location.uri,
            symbol.location.range.start,
          ),
        ),
    ];
  }

  @override
  Future<EditorLanguageSignatureHelp?> provideSignatureHelp({
    required String path,
    required String documentText,
    required int cursorOffset,
  }) async {
    final document = _documents[path];
    if (_disposed || document == null) return null;

    changeDocument(path: path, text: documentText);
    await document.opening;
    final client = _client;
    if (_disposed || client == null || !document.opened) return null;

    document.changeTimer?.cancel();
    _publishChange(document);
    final editorDocument = TextDocument(text: documentText);
    final position = toEditorLanguagePosition(editorDocument, cursorOffset);
    final result = await client.server.textDocument.signatureHelp(
      SignatureHelpParams(
        textDocument: TextDocumentIdentifier(uri: document.uri),
        position: Position(line: position.line, character: position.character),
      ),
      timeout: const Duration(seconds: 5),
    );
    if (result == null || result.signatures.isEmpty) return null;
    return EditorLanguageSignatureHelp(
      activeSignature: result.activeSignature ?? 0,
      signatures: [
        for (final signature in result.signatures)
          EditorLanguageSignature(
            label: signature.label,
            documentation: signature.documentation == null
                ? null
                : _hoverContents(signature.documentation!.toJson()),
            activeParameter:
                signature.activeParameter ??
                result.activeParameter ??
                0,
            parameters: [
              for (final parameter in signature.parameters ?? const [])
                EditorLanguageParameter(
                  label: _parameterLabelText(
                    signature.label,
                    parameter.label,
                  ),
                  documentation: parameter.documentation == null
                      ? null
                      : _hoverContents(parameter.documentation!.toJson()),
                ),
            ],
          ),
      ],
    );
  }

  String _parameterLabelText(
    String signatureLabel,
    ParameterInformationLabel label,
  ) {
    final text = label.asString;
    if (text != null) return text;
    final tuple = label.asTuple;
    if (tuple == null) return '';
    final start = tuple.$1.clamp(0, signatureLabel.length);
    final end = tuple.$2.clamp(start, signatureLabel.length);
    return signatureLabel.substring(start, end);
  }

  String _symbolKindName(SymbolKind kind) {
    return switch (kind.value) {
      5 => 'class',
      6 => 'method',
      9 => 'constructor',
      10 => 'enum',
      11 => 'interface',
      12 => 'function',
      13 => 'variable',
      14 => 'constant',
      23 => 'struct',
      _ => 'symbol',
    };
  }

  EditorLanguageLocation _toEditorLocation(String uri, Position position) {
    final parsed = Uri.parse(uri);
    return EditorLanguageLocation(
      path: parsed.isScheme('file') ? parsed.toFilePath() : uri,
      line: position.line,
      character: position.character,
    );
  }

  Future<LspClient> _ensureClient() {
    final client = _client;
    if (client != null) return Future.value(client);
    return _startingClient ??= _startClient().whenComplete(() {
      _startingClient = null;
    });
  }

  Future<LspClient> _startClient() async {
    _emit(
      const EditorLanguageStatus(
        'Starting Dart LSP${EllipsisChars.horizontal}',
        ready: false,
      ),
    );
    final process = await startLanguageServerProcess();
    _process = process;
    final stderrSubscription = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (line.trim().isNotEmpty) {
            _emit(EditorLanguageStatus('$_serviceLabelText: $line'));
          }
        });
    _stderrSubscription = stderrSubscription;

    final client = LspClient.fromChannel(
      StreamChannel<List<int>>(process.stdout, process.stdin),
    );
    client.onError = (error, _) =>
        _emit(EditorLanguageStatus('$_serviceLabelText error: $error', ready: false));
    client.textDocument.onPublishDiagnostics(_handleDiagnostics);
    client.workspace.onInlayHintRefresh((_) async {
      _emit(const EditorLanguageInlayHintRefresh());
    });
    try {
      await client.start(
        capabilities: const ClientCapabilities(
          textDocument: TextDocumentClientCapabilities(
            inlayHint: InlayHintClientCapabilities(dynamicRegistration: true),
          ),
          workspace: WorkspaceClientCapabilities(
            inlayHint: InlayHintWorkspaceClientCapabilities(
              refreshSupport: true,
            ),
          ),
        ),
        rootUri: Uri.directory(workspaceRoot).toString(),
        clientInfo: const ClientInfo(
          name: 'artisanal-editor',
          version: '0.1.0-dev.1',
        ),
      );
    } catch (_) {
      try {
        await client.close();
      } on Object {
        // Continue cleaning up the failed process and subscriptions.
      }
      try {
        await stderrSubscription.cancel();
      } on Object {
        // Continue cleaning up the failed process.
      }
      process.kill();
      if (identical(_client, client)) _client = null;
      if (identical(_process, process)) _process = null;
      if (identical(_stderrSubscription, stderrSubscription)) {
        _stderrSubscription = null;
      }
      rethrow;
    }
    if (_disposed) {
      await client.close();
      throw StateError('Language service disposed during startup.');
    }
    _client = client;
    _clientCanSendNotifications = true;
    _emit(EditorLanguageStatus('$_serviceLabelText ready', ready: true));
    unawaited(
      process.exitCode.then((code) {
        if (identical(_client, client)) _clientCanSendNotifications = false;
        if (!_disposed) {
          _emit(
            EditorLanguageStatus(
              '$_serviceLabelText exited with code $code',
              ready: false,
            ),
          );
        }
      }),
    );
    return client;
  }

  Future<void> _handleDiagnostics(
    PublishDiagnosticsParams params,
    LspRequest _,
  ) async {
    final document = _documents.values
        .where((candidate) => candidate.uri == params.uri)
        .firstOrNull;
    if (document == null || document.changeTimer?.isActive == true) return;
    final version = params.version;
    if (version != null && version < document.lastSentVersion) return;
    _emit(
      EditorLanguageDiagnostics(
        uri: params.uri,
        version: version,
        diagnostics: [
          for (final diagnostic in params.diagnostics)
            EditorLanguageDiagnostic(
              startLine: diagnostic.range.start.line,
              startCharacter: diagnostic.range.start.character,
              endLine: diagnostic.range.end.line,
              endCharacter: diagnostic.range.end.character,
              severity: _severity(diagnostic.severity),
              message:
                  diagnostic.message.asString ??
                  diagnostic.message.asMarkupContent?.value ??
                  'Language server diagnostic',
              code:
                  diagnostic.code?.asString ??
                  diagnostic.code?.asInt?.toString(),
              source: diagnostic.source ?? diagnosticSourceFallback,
            ),
        ],
      ),
    );
  }

  void _emit(EditorLanguageEvent event) {
    if (!_disposed) _events.add(event);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _clientCanSendNotifications = false;
    for (final document in _documents.values) {
      document.changeTimer?.cancel();
    }
    _documents.clear();

    final client = _client;
    if (client != null) {
      // Closing an owned language server is inherently racy: the child can
      // close stdin between a lifecycle check and an LSP shutdown write. Close
      // our transport without another write, then terminate the owned process.
      try {
        await client.close();
      } on Object {
        // The process may already have closed the transport.
      }
    }
    _process?.kill();
    await _stderrSubscription?.cancel();
    await _events.close();
  }
}

DiagnosticSeverity _lspSeverity(TextDiagnosticSeverity severity) {
  return switch (severity) {
    TextDiagnosticSeverity.error => DiagnosticSeverity.error,
    TextDiagnosticSeverity.warning => DiagnosticSeverity.warning,
    TextDiagnosticSeverity.info => DiagnosticSeverity.information,
    TextDiagnosticSeverity.hint => DiagnosticSeverity.hint,
  };
}

TextDiagnosticSeverity _severity(DiagnosticSeverity? severity) {
  return switch (severity) {
    DiagnosticSeverity.error => TextDiagnosticSeverity.error,
    DiagnosticSeverity.warning => TextDiagnosticSeverity.warning,
    DiagnosticSeverity.information => TextDiagnosticSeverity.info,
    DiagnosticSeverity.hint || null => TextDiagnosticSeverity.hint,
  };
}

/// Builds the snippet variable context (environment plus
/// VS Code-style `TM_*` document variables and date helpers).
Map<String, String> _snippetVariables(
  TextDocument document,
  int cursorOffset,
  String path, {
  int? selectionStart,
  int? selectionEnd,
  List<TextSelectionRange> selectionRanges = const [],
  String? clipboardText,
  Map<String, String> extraVariables = const {},
}) {
  final position = document.positionForOffset(
    cursorOffset.clamp(0, document.length),
  );
  final line = position.line.clamp(0, document.lineCount - 1);
  final lineGraphemes = document.lineGraphemesAt(line);
  bool isWordChar(String grapheme) {
    if (grapheme.length != 1) return false;
    final code = grapheme.codeUnitAt(0);
    return (code >= 0x41 && code <= 0x5a) ||
        (code >= 0x61 && code <= 0x7a) ||
        (code >= 0x30 && code <= 0x39) ||
        code == 0x5f ||
        code == 0x24;
  }

  var wordStart = position.column.clamp(0, lineGraphemes.length);
  var wordEnd = wordStart;
  while (wordStart > 0 && isWordChar(lineGraphemes[wordStart - 1])) {
    wordStart--;
  }
  while (wordEnd < lineGraphemes.length && isWordChar(lineGraphemes[wordEnd])) {
    wordEnd++;
  }
  final word = lineGraphemes.sublist(wordStart, wordEnd).join();
  final now = DateTime.now();
  String two(int value) => value.toString().padLeft(2, '0');
  const weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  final random = Random.secure();
  String uuid() {
    final bytes = [for (var i = 0; i < 16; i++) random.nextInt(256)];
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int start, int count) =>
        bytes.sublist(start, start + count).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex(0, 4)}-${hex(4, 2)}-${hex(6, 2)}-${hex(8, 2)}-${hex(10, 6)}';
  }

  String textForRange(int start, int end) => document.textInRange(
    startOffset: start.clamp(0, document.length),
    endOffset: end.clamp(0, document.length),
  );

  // Multi-selection ranges join with newlines (document order);
  // the legacy single pair is the fallback.
  final selectionText = selectionRanges.isNotEmpty
      ? [
          for (final range in selectionRanges)
            if (range.endOffset > range.startOffset)
              textForRange(range.startOffset, range.endOffset),
        ].join('\n')
      : selectionStart != null &&
            selectionEnd != null &&
            selectionEnd > selectionStart
      ? textForRange(selectionStart, selectionEnd)
      : '';
  return {
    ...Platform.environment,
    'SELECTION': selectionText,
    'CLIPBOARD': clipboardText ?? '',
    'TM_CURRENT_LINE': document.lineAt(line),
    'TM_CURRENT_WORD': word,
    'TM_LINE_INDEX': '$line',
    'TM_LINE_NUMBER': '${line + 1}',
    'TM_FILENAME': p.basename(path),
    'TM_FILENAME_BASE': p.basenameWithoutExtension(path),
    'TM_FILEPATH': path,
    'TM_DIRECTORY': p.dirname(path),
    'CURRENT_YEAR': '${now.year}',
    'CURRENT_YEAR_SHORT': two(now.year % 100),
    'CURRENT_MONTH': two(now.month),
    'CURRENT_DATE': two(now.day),
    'CURRENT_HOUR': two(now.hour),
    'CURRENT_MINUTE': two(now.minute),
    'CURRENT_SECOND': two(now.second),
    'CURRENT_DAY_NAME': weekdays[now.weekday - 1],
    'CURRENT_MONTH_NAME': months[now.month - 1],
    'RANDOM': '${random.nextInt(1000000000)}',
    'RANDOM_HEX': random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0'),
    'UUID': uuid(),
    ...extraVariables,
  };
}

EditorCompletionItem _toEditorCompletion(
  TextDocument document,
  int cursorOffset,
  CompletionItem item,
  String path, {
  int? selectionStart,
  int? selectionEnd,
  List<TextSelectionRange> selectionRanges = const [],
  String? clipboardText,
  Map<String, String> extraVariables = const {},
}) {
  final edit = _completionEdit(item);
  final sourceText = edit?.newText ?? item.insertText ?? item.label;
  final parsedSnippet = item.insertTextFormat == InsertTextFormat.snippet
      ? parseSnippet(
          sourceText,
          variables: _snippetVariables(
            document,
            cursorOffset,
            path,
            selectionStart: selectionStart,
            selectionEnd: selectionEnd,
            selectionRanges: selectionRanges,
            clipboardText: clipboardText,
            extraVariables: extraVariables,
          ),
        )
      : null;
  final insertText = parsedSnippet?.text ?? sourceText;
  final range = edit?.range;
  final replacementStart = range == null
      ? _identifierReplacementStart(document, cursorOffset)
      : editorOffsetForLanguagePosition(
          document,
          range.start.line,
          range.start.character,
        );
  final replacementEnd = range == null
      ? cursorOffset
      : editorOffsetForLanguagePosition(
          document,
          range.end.line,
          range.end.character,
          roundUp: true,
        );
  return EditorCompletionItem(
    label: item.label,
    insertText: insertText,
    kind: _completionKind(item.kind),
    detail: item.detail ?? '',
    documentation:
        item.documentation?.asString ??
        item.documentation?.asMarkupContent?.value ??
        '',
    filterText: item.filterText,
    sortText: item.sortText,
    replacementStart: replacementStart,
    replacementEnd: replacementEnd,
    snippetTabstops: parsedSnippet?.tabstops ?? const [],
  );
}

({String newText, Range range})? _completionEdit(CompletionItem item) {
  final textEdit = item.textEdit?.asTextEdit;
  if (textEdit != null) {
    return (newText: textEdit.newText, range: textEdit.range);
  }
  final insertReplaceEdit = item.textEdit?.asInsertReplaceEdit;
  if (insertReplaceEdit != null) {
    return (
      newText: insertReplaceEdit.newText,
      range: insertReplaceEdit.replace,
    );
  }
  return null;
}

int _identifierReplacementStart(TextDocument document, int cursorOffset) {
  final position = document.positionForOffset(cursorOffset);
  final graphemes = document.lineGraphemesAt(position.line);
  var column = position.column;
  while (column > 0 && _isIdentifierGrapheme(graphemes[column - 1])) {
    column--;
  }
  return document.lineStartOffset(position.line) + column;
}

bool _isIdentifierGrapheme(String grapheme) =>
    RegExp(r'^[A-Za-z0-9_$]$').hasMatch(grapheme);

EditorCompletionKind _completionKind(CompletionItemKind? kind) {
  return switch (kind) {
    CompletionItemKind.method => EditorCompletionKind.method,
    CompletionItemKind.function => EditorCompletionKind.function,
    CompletionItemKind.constructor => EditorCompletionKind.constructor,
    CompletionItemKind.field => EditorCompletionKind.field,
    CompletionItemKind.variable => EditorCompletionKind.variable,
    CompletionItemKind.class$ ||
    CompletionItemKind.interface$ ||
    CompletionItemKind.enum$ ||
    CompletionItemKind.struct ||
    CompletionItemKind.typeParameter => EditorCompletionKind.type,
    CompletionItemKind.module => EditorCompletionKind.module,
    CompletionItemKind.property => EditorCompletionKind.property,
    CompletionItemKind.keyword => EditorCompletionKind.keyword,
    CompletionItemKind.snippet => EditorCompletionKind.snippet,
    CompletionItemKind.file ||
    CompletionItemKind.folder => EditorCompletionKind.file,
    _ => EditorCompletionKind.text,
  };
}

String _hoverContents(Object value) {
  return switch (value) {
    final String text => text,
    {'kind': _, 'value': final String text} => text,
    {'language': final String language, 'value': final String text} =>
      '```$language\n$text\n```',
    final List<Object?> values =>
      values
          .whereType<Object>()
          .map(_hoverContents)
          .where((part) => part.isNotEmpty)
          .join('\n\n'),
    _ => '',
  };
}

final class _DartDocument {
  _DartDocument({required this.path, required this.text})
    : uri = Uri.file(path).toString();

  final String path;
  final String uri;
  String text;
  int version = 1;
  int lastSentVersion = 0;
  bool opened = false;
  Timer? changeTimer;
  Future<void>? opening;
}
