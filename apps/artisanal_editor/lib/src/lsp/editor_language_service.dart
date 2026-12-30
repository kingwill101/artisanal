import 'package:artisanal/editor_core.dart'
    show
        EditorCompletionRequest,
        EditorCompletionResult,
        TextDiagnosticSeverity,
        TextDocument,
        TextPosition,
        TextPositionDiagnosticRange;

/// An LSP position expressed as a zero-based line and UTF-16 character.
final class EditorLanguagePosition {
  const EditorLanguagePosition({required this.line, required this.character});

  final int line;
  final int character;
}

/// A definition target returned by a language service.
///
/// [line] and [character] are LSP-native (zero-based, UTF-16 code
/// units) because the target document may not be open yet; callers
/// convert with [editorOffsetForLanguagePosition] once it is.
final class EditorLanguageLocation {
  const EditorLanguageLocation({
    required this.path,
    required this.line,
    required this.character,
  });

  /// Filesystem path of the target document.
  final String path;

  /// Zero-based line in the target document.
  final int line;

  /// UTF-16 code-unit column on [line].
  final int character;
}

/// Which direction a call-hierarchy query expands: who calls the
/// root symbol ([incoming]) or whom the root symbol calls
/// ([outgoing]).
enum EditorCallHierarchyDirection { incoming, outgoing }

/// One node of a call-hierarchy tree returned by
/// [EditorLanguageService.provideCallHierarchy].
final class EditorCallHierarchyItem {
  const EditorCallHierarchyItem({
    required this.name,
    required this.location,
    this.detail = '',
    this.children = const [],
  });

  /// Symbol name (e.g. function or method name).
  final String name;

  /// Declaration location of the symbol.
  final EditorLanguageLocation location;

  /// Optional human-readable detail (e.g. signature).
  final String detail;

  /// Nested calls in the queried direction, up to the requested
  /// depth. Empty at maximum depth or when the symbol has no
  /// callers/callees.
  final List<EditorCallHierarchyItem> children;
}

/// Hover documentation returned by a language service.
final class EditorLanguageHover {
  const EditorLanguageHover({
    required this.contents,
    this.startOffset,
    this.endOffset,
  });

  /// Markdown-formatted hover contents.
  final String contents;

  /// Optional grapheme range associated with the hovered symbol.
  final int? startOffset;
  final int? endOffset;
}

/// Request parameters for a code-action lookup.
final class EditorCodeActionRequest {
  const EditorCodeActionRequest({
    required this.start,
    required this.end,
    this.diagnostics = const [],
  });

  /// Range start (LSP UTF-16 position).
  final EditorLanguagePosition start;

  /// Range end (LSP UTF-16 position).
  final EditorLanguagePosition end;

  /// Diagnostics overlapping the range, in LSP form.
  final List<EditorLanguageDiagnostic> diagnostics;
}

/// One text replacement in a workspace edit (LSP UTF-16 ranges).
final class EditorLanguageTextEdit {
  const EditorLanguageTextEdit({
    required this.startLine,
    required this.startCharacter,
    required this.endLine,
    required this.endCharacter,
    required this.newText,
  });

  final int startLine;
  final int startCharacter;
  final int endLine;
  final int endCharacter;
  final String newText;
}

/// A workspace edit reduced to per-file text edits.
///
/// File operations (create/rename/delete) are counted in
/// [fileOperationCount] but not applied; callers should surface
/// them instead of silently dropping edits.
final class EditorLanguageWorkspaceEdit {
  const EditorLanguageWorkspaceEdit({
    this.editsByPath = const {},
    this.fileOperationCount = 0,
  });

  /// Text edits keyed by filesystem path.
  final Map<String, List<EditorLanguageTextEdit>> editsByPath;

  /// Number of create/rename/delete file operations present
  /// (unsupported by the current applier).
  final int fileOperationCount;
}

/// A server command carried by a code action.
final class EditorLanguageCommand {
  const EditorLanguageCommand({
    required this.title,
    required this.name,
    this.arguments = const [],
  });

  /// Human-readable title.
  final String title;

  /// Server command identifier (`workspace/executeCommand`).
  final String name;

  /// JSON arguments for the command.
  final List<Object?> arguments;
}

/// A code action offered by a language server.
final class EditorLanguageCodeAction {
  const EditorLanguageCodeAction({
    required this.title,
    this.kind,
    this.isPreferred = false,
    this.edit,
    this.command,
  });

  /// Human-readable title.
  final String title;

  /// LSP code-action kind (e.g. `quickfix`, `refactor.extract`).
  final String? kind;

  /// Whether the server marks this as the preferred action.
  final bool isPreferred;

  /// Workspace edit to apply first, when present.
  final EditorLanguageWorkspaceEdit? edit;

  /// Command to execute after the edit, when present.
  final EditorLanguageCommand? command;
}

/// One symbol in a document outline (flattened, depth-first).
final class EditorDocumentSymbol {
  const EditorDocumentSymbol({
    required this.name,
    required this.kind,
    required this.location,
    this.depth = 0,
  });

  /// Symbol name.
  final String name;

  /// LSP symbol kind name (e.g. `function`, `class`); `symbol` when
  /// the server kind is not mapped.
  final String kind;

  /// Definition location (selection range start).
  final EditorLanguageLocation location;

  /// Nesting depth (0 = top level).
  final int depth;
}

/// One parameter of a signature.
final class EditorLanguageParameter {
  const EditorLanguageParameter({required this.label, this.documentation});

  /// Parameter label text (resolved from string or offset forms).
  final String label;

  /// Optional parameter documentation (plain text).
  final String? documentation;
}

/// One callable signature offered by a language server.
final class EditorLanguageSignature {
  const EditorLanguageSignature({
    required this.label,
    this.documentation,
    this.parameters = const [],
    this.activeParameter = 0,
  });

  /// Full signature label as displayed.
  final String label;

  /// Optional signature documentation (plain text).
  final String? documentation;

  /// Declared parameters, in order.
  final List<EditorLanguageParameter> parameters;

  /// Index of the currently active parameter.
  final int activeParameter;
}

/// Signature help for the call at the cursor.
final class EditorLanguageSignatureHelp {
  const EditorLanguageSignatureHelp({
    required this.signatures,
    this.activeSignature = 0,
  });

  /// Candidate signatures.
  final List<EditorLanguageSignature> signatures;

  /// Index of the active signature.
  final int activeSignature;

  /// The active signature, when there is at least one.
  EditorLanguageSignature? get active =>
      signatures.isEmpty
      ? null
      : signatures[activeSignature.clamp(0, signatures.length - 1)];
}

/// A diagnostic reported by a language server.
///
/// LSP character offsets are UTF-16 code units. They are kept at this
/// application boundary until [toEditorDiagnostics] converts them to the
/// grapheme columns used by Artisanal's editor.
final class EditorLanguageDiagnostic {
  const EditorLanguageDiagnostic({
    required this.startLine,
    required this.startCharacter,
    required this.endLine,
    required this.endCharacter,
    required this.severity,
    required this.message,
    this.code,
    this.source,
  });

  final int startLine;
  final int startCharacter;
  final int endLine;
  final int endCharacter;
  final TextDiagnosticSeverity severity;
  final String message;
  final String? code;
  final String? source;
}

/// An event emitted by an editor language service.
sealed class EditorLanguageEvent {
  const EditorLanguageEvent();
}

/// A new complete diagnostic set for one document.
final class EditorLanguageDiagnostics extends EditorLanguageEvent {
  const EditorLanguageDiagnostics({
    required this.uri,
    required this.diagnostics,
    this.version,
  });

  final String uri;
  final List<EditorLanguageDiagnostic> diagnostics;
  final int? version;
}

/// The server asked clients to refresh inlay hints
/// (`workspace/inlayHint/refresh`).
final class EditorLanguageInlayHintRefresh extends EditorLanguageEvent {
  const EditorLanguageInlayHintRefresh();
}

/// A lifecycle or log message suitable for the editor Output panel.
final class EditorLanguageStatus extends EditorLanguageEvent {
  const EditorLanguageStatus(this.message, {this.ready});

  final String message;
  final bool? ready;
}

/// Product-owned bridge between editor buffers and language servers.
/// One inlay hint at an LSP position, with its label text
/// (padding already applied by the provider).
final class EditorInlayHint {
  const EditorInlayHint({
    required this.line,
    required this.character,
    required this.text,
  });

  final int line;
  final int character;
  final String text;
}

/// Optional capability for language services that can supply
/// inlay hints (type/parameter hints rendered inline).
abstract interface class EditorInlayHintProvider {
  /// Hints in the document at [path] within [start]..[end]
  /// (LSP positions).
  Future<List<EditorInlayHint>> provideInlayHints({
    required String path,
    required String documentText,
    required EditorLanguagePosition start,
    required EditorLanguagePosition end,
  });
}

abstract interface class EditorLanguageService {
  /// Language service lifecycle, diagnostics, and log events.
  Stream<EditorLanguageEvent> get events;

  /// Whether this service owns documents with [languageId].
  bool supports(String languageId);

  /// Starts synchronizing an open document.
  void openDocument({
    required String path,
    required String languageId,
    required String text,
  });

  /// Publishes the latest full document text.
  void changeDocument({required String path, required String text});

  /// Stops synchronizing a document.
  void closeDocument(String path);

  /// Notifies the server that a document was saved.
  void saveDocument({required String path, required String text});

  /// Requests completions for an open document.
  Future<EditorCompletionResult> provideCompletions({
    required String path,
    required EditorCompletionRequest request,
  });

  /// Requests hover documentation at an Artisanal grapheme offset.
  Future<EditorLanguageHover?> provideHover({
    required String path,
    required String documentText,
    required int cursorOffset,
  });

  /// Requests the definition of the symbol at an Artisanal grapheme
  /// offset, or null when no definition is known.
  Future<EditorLanguageLocation?> provideDefinition({
    required String path,
    required String documentText,
    required int cursorOffset,
  });

  /// Requests the declaration of the symbol at an Artisanal
  /// grapheme offset, or null when the server has no declaration
  /// result (or does not support the request).
  Future<EditorLanguageLocation?> provideDeclaration({
    required String path,
    required String documentText,
    required int cursorOffset,
  });

  /// Requests the type definition of the symbol at an Artisanal
  /// grapheme offset, or null when unsupported/unknown.
  Future<EditorLanguageLocation?> provideTypeDefinition({
    required String path,
    required String documentText,
    required int cursorOffset,
  });

  /// Requests an implementation of the symbol (e.g. an interface
  /// or abstract method) at an Artisanal grapheme offset, or null
  /// when unsupported/unknown.
  Future<EditorLanguageLocation?> provideImplementation({
    required String path,
    required String documentText,
    required int cursorOffset,
  });

  /// Requests the call-hierarchy tree rooted at the symbol under
  /// the cursor, expanded in [direction] up to [maxDepth] levels.
  /// Empty when the server has no call hierarchy for the symbol
  /// (or does not support the request).
  Future<List<EditorCallHierarchyItem>> provideCallHierarchy({
    required String path,
    required String documentText,
    required int cursorOffset,
    required EditorCallHierarchyDirection direction,
    int maxDepth = 3,
  });

  /// Requests code actions for [request] in the document at [path].
  Future<List<EditorLanguageCodeAction>> provideCodeActions({
    required String path,
    required String documentText,
    required EditorCodeActionRequest request,
  });

  /// Executes a server command by name with JSON [arguments].
  Future<void> executeCommand({
    required String name,
    List<Object?> arguments = const [],
  });

  /// Requests all references to the symbol at an Artisanal grapheme
  /// offset, optionally including the declaration itself.
  Future<List<EditorLanguageLocation>> provideReferences({
    required String path,
    required String documentText,
    required int cursorOffset,
    bool includeDeclaration = true,
  });

  /// Requests formatting edits for the whole document at [path].
  Future<List<EditorLanguageTextEdit>> provideFormatting({
    required String path,
    required String documentText,
    int tabSize = 2,
    bool insertSpaces = true,
  });

  /// Renames the symbol at an Artisanal grapheme offset to
  /// [newName], returning the workspace edit or null when the
  /// symbol cannot be renamed.
  Future<EditorLanguageWorkspaceEdit?> renameSymbol({
    required String path,
    required String documentText,
    required int cursorOffset,
    required String newName,
  });

  /// Requests the flattened document outline for [path].
  Future<List<EditorDocumentSymbol>> documentSymbols({
    required String path,
    required String documentText,
  });

  /// Requests signature help at an Artisanal grapheme offset.
  Future<EditorLanguageSignatureHelp?> provideSignatureHelp({
    required String path,
    required String documentText,
    required int cursorOffset,
  });

  /// Stops all language-server resources.
  Future<void> dispose();
}

/// Converts LSP UTF-16 diagnostic ranges to Artisanal grapheme ranges.
List<TextPositionDiagnosticRange> toEditorDiagnostics(
  TextDocument document,
  Iterable<EditorLanguageDiagnostic> diagnostics,
) {
  return [
    for (final diagnostic in diagnostics)
      TextPositionDiagnosticRange(
        startLine: diagnostic.startLine,
        startColumn: lspUtf16ToGraphemeColumn(
          document,
          diagnostic.startLine,
          diagnostic.startCharacter,
          roundUp: false,
        ),
        endLine: diagnostic.endLine,
        endColumn: lspUtf16ToGraphemeColumn(
          document,
          diagnostic.endLine,
          diagnostic.endCharacter,
          roundUp: true,
        ),
        severity: diagnostic.severity,
        code: diagnostic.code,
        message: diagnostic.message,
        source: diagnostic.source,
      ),
  ];
}

/// Converts an Artisanal grapheme offset into an LSP UTF-16 position.
EditorLanguagePosition toEditorLanguagePosition(
  TextDocument document,
  int offset,
) {
  final position = document.positionForOffset(offset);
  final graphemes = document.lineGraphemesAt(position.line);
  var character = 0;
  for (var column = 0; column < position.column; column++) {
    character += graphemes[column].length;
  }
  return EditorLanguagePosition(line: position.line, character: character);
}

/// Converts an LSP UTF-16 position into an Artisanal grapheme offset.
int editorOffsetForLanguagePosition(
  TextDocument document,
  int line,
  int character, {
  bool roundUp = false,
}) {
  final lineIndex = line.clamp(0, document.lineCount - 1);
  return document.offsetForPosition(
    TextPosition(
      line: lineIndex,
      column: lspUtf16ToGraphemeColumn(
        document,
        lineIndex,
        character,
        roundUp: roundUp,
      ),
    ),
  );
}

/// Converts a UTF-16 character offset to a grapheme column on [line].
int lspUtf16ToGraphemeColumn(
  TextDocument document,
  int line,
  int character, {
  required bool roundUp,
}) {
  final lineIndex = line.clamp(0, document.lineCount - 1);
  final target = character.clamp(0, document.lineAt(lineIndex).length);
  var utf16Offset = 0;
  final graphemes = document.lineGraphemesAt(lineIndex);
  for (var column = 0; column < graphemes.length; column++) {
    final nextOffset = utf16Offset + graphemes[column].length;
    if (target < nextOffset) {
      return roundUp ? column + 1 : column;
    }
    if (target == nextOffset) {
      return column + 1;
    }
    utf16Offset = nextOffset;
  }
  return graphemes.length;
}
