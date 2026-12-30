library;

import 'dart:async';

import 'text_selection_set.dart';
import 'text_snippets.dart';
import 'workspace_edits.dart';

/// Broad category used to decorate and rank a completion.
enum EditorCompletionKind {
  text,
  method,
  function,
  constructor,
  field,
  variable,
  type,
  module,
  property,
  keyword,
  snippet,
  file,
}

/// Source of the system clipboard text for snippet `$CLIPBOARD`
/// expansion. Hosts supply a platform implementation (e.g. via
/// `pbpaste`/`wl-paste`/`xclip`); editor-core stays platform-neutral
/// beyond this interface. Returns null when no clipboard text is
/// available.
abstract interface class EditorClipboardProvider {
  FutureOr<String?> readText();
}

/// An [EditorClipboardProvider] returning a fixed value, for hosts
/// that resolve the clipboard themselves and for tests.
final class FixedEditorClipboardProvider implements EditorClipboardProvider {
  const FixedEditorClipboardProvider(this.text);

  final String? text;

  @override
  String? readText() => text;
}

/// Immutable completion request in grapheme/document coordinates.
final class EditorCompletionRequest {
  const EditorCompletionRequest({
    required this.documentText,
    required this.cursorOffset,
    required this.documentVersion,
    this.trigger,
    this.selectionStartOffset,
    this.selectionEndOffset,
    this.selectionRanges = const [],
    this.clipboardText,
  });

  final String documentText;
  final int cursorOffset;

  /// Host-controlled revision used to reject stale asynchronous results.
  final int documentVersion;

  /// Trigger character, or null for an explicitly requested completion.
  final String? trigger;

  /// Grapheme offsets of the (primary) selection at request time, for
  /// snippet `$SELECTION` expansion. Null when no selection.
  final int? selectionStartOffset;
  final int? selectionEndOffset;

  /// All selection ranges at request time (multi-selection), in
  /// document order, for snippet `$SELECTION` expansion. When
  /// non-empty these take precedence over the legacy start/end pair.
  final List<TextSelectionRange> selectionRanges;

  /// Clipboard text resolved at request time (e.g. by the text-area
  /// model with an [EditorClipboardProvider]), for snippet
  /// `$CLIPBOARD` expansion. Null when unresolved.
  final String? clipboardText;

  EditorCompletionRequest copyWith({
    String? documentText,
    int? cursorOffset,
    int? documentVersion,
    String? trigger,
    int? selectionStartOffset,
    int? selectionEndOffset,
    List<TextSelectionRange>? selectionRanges,
    String? clipboardText,
  }) => EditorCompletionRequest(
    documentText: documentText ?? this.documentText,
    cursorOffset: cursorOffset ?? this.cursorOffset,
    documentVersion: documentVersion ?? this.documentVersion,
    trigger: trigger ?? this.trigger,
    selectionStartOffset: selectionStartOffset ?? this.selectionStartOffset,
    selectionEndOffset: selectionEndOffset ?? this.selectionEndOffset,
    selectionRanges: selectionRanges ?? this.selectionRanges,
    clipboardText: clipboardText ?? this.clipboardText,
  );
}

/// One completion candidate and the edits needed to accept it.
final class EditorCompletionItem {
  const EditorCompletionItem({
    required this.label,
    required this.insertText,
    this.kind = EditorCompletionKind.text,
    this.detail = '',
    this.documentation = '',
    this.filterText,
    this.sortText,
    this.replacementStart,
    this.replacementEnd,
    this.additionalEdits = const WorkspaceEdit(),
    this.snippetTabstops = const [],
  });

  final String label;
  final String insertText;
  final EditorCompletionKind kind;
  final String detail;
  final String documentation;
  final String? filterText;
  final String? sortText;

  /// Optional replacement range. Null means insert at the request cursor.
  final int? replacementStart;
  final int? replacementEnd;

  /// Import or cross-file edits applied with the primary insertion.
  final WorkspaceEdit additionalEdits;

  /// Tabstops of a snippet-formatted [insertText], in plain-text
  /// grapheme offsets relative to the insertion start. Empty for
  /// plain-text completions.
  final List<SnippetTabstop> snippetTabstops;
}

/// Result returned by an [EditorCompletionProvider].
final class EditorCompletionResult {
  const EditorCompletionResult({
    this.items = const <EditorCompletionItem>[],
    this.isIncomplete = false,
  });

  final List<EditorCompletionItem> items;
  final bool isIncomplete;
}

/// Backend-neutral source of editor completions.
abstract interface class EditorCompletionProvider {
  FutureOr<EditorCompletionResult> provide(EditorCompletionRequest request);
}

/// Coordinates asynchronous completion requests and rejects stale responses.
///
/// Starting another request or calling [cancel] invalidates every earlier
/// response, even when its provider cannot cancel the underlying operation.
final class EditorCompletionSession {
  int _generation = 0;
  EditorCompletionRequest? _activeRequest;

  EditorCompletionRequest? get activeRequest => _activeRequest;
  bool get isActive => _activeRequest != null;

  Future<EditorCompletionResult?> request(
    EditorCompletionProvider provider,
    EditorCompletionRequest request,
  ) async {
    final generation = ++_generation;
    _activeRequest = request;
    final result = await provider.provide(request);
    if (generation != _generation ||
        _activeRequest?.documentVersion != request.documentVersion) {
      return null;
    }
    return result;
  }

  void cancel() {
    _generation++;
    _activeRequest = null;
  }
}

/// Deterministically filters and sorts [items] for a command palette or popup.
List<EditorCompletionItem> filterEditorCompletions(
  Iterable<EditorCompletionItem> items,
  String query,
) {
  final needle = query.toLowerCase();
  final scored = <({EditorCompletionItem item, int score})>[];
  for (final item in items) {
    final candidate = (item.filterText ?? item.label).toLowerCase();
    final score = _subsequenceScore(candidate, needle);
    if (score != null) scored.add((item: item, score: score));
  }
  scored.sort((a, b) {
    final byScore = a.score.compareTo(b.score);
    if (byScore != 0) return byScore;
    final bySortText = (a.item.sortText ?? a.item.label).compareTo(
      b.item.sortText ?? b.item.label,
    );
    return bySortText != 0 ? bySortText : a.item.label.compareTo(b.item.label);
  });
  return List<EditorCompletionItem>.unmodifiable(
    scored.map((entry) => entry.item),
  );
}

int? _subsequenceScore(String candidate, String query) {
  if (query.isEmpty) return 0;
  var from = 0;
  var score = 0;
  for (final unit in query.codeUnits) {
    final index = candidate.indexOf(String.fromCharCode(unit), from);
    if (index < 0) return null;
    score += index - from;
    from = index + 1;
  }
  return score + candidate.length - query.length;
}
