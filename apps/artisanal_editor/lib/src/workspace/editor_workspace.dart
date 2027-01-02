import 'dart:async';
import 'dart:io';

import 'package:artisanal/editor_core.dart'
    show
        FoldKind,
        FoldRange,
        EditorCompletionProvider,
        EditorCompletionRequest,
        EditorCompletionResult,
        EditorCommandDispatchResult,
        TextDecorationRange,
        TextDiagnosticSeverity,
        TextDocument,
        TextDocumentChange,
        computeTextDocumentChangeForDocuments,
        textPatternDiagnosticsForDocument,
        TextPosition,
        TextPatternDiagnosticRule,
        TextPositionDiagnosticRange,
        InlineHint;
import 'package:artisanal/runtime.dart' show Cmd;
import 'package:artisanal_signals/artisanal_signals.dart';
import 'package:artisanal_widgets/editors.dart'
    show TextAreaController, TextPositionDiagnosticsSource;
import 'package:artisanal_widgets/widgets.dart' show ValueNotifier;
import 'package:path/path.dart' as p;

import '../lsp/editor_language_service.dart';
import '../modal/modal_editing.dart';
import '../syntax/editor_syntax_highlighter.dart';
import '../syntax/tree_sitter_highlighter.dart';
import '../syntax/tree_sitter_navigation.dart';
import 'editor_file_repository.dart';

const editorDiagnosticRules = <TextPatternDiagnosticRule>[
  TextPatternDiagnosticRule(
    pattern: 'FIXME',
    severity: TextDiagnosticSeverity.error,
    code: 'FIXME',
    message: 'Resolve this FIXME before shipping.',
    source: 'artisanal-editor',
    wholeWord: true,
  ),
  TextPatternDiagnosticRule(
    pattern: 'TODO',
    severity: TextDiagnosticSeverity.warning,
    code: 'TODO',
    message: 'Tracked TODO item.',
    source: 'artisanal-editor',
    wholeWord: true,
  ),
  TextPatternDiagnosticRule(
    pattern: 'HACK',
    severity: TextDiagnosticSeverity.info,
    code: 'HACK',
    message: 'Review this workaround.',
    source: 'artisanal-editor',
    wholeWord: true,
  ),
];

const _treeSitterDecorationLayer = 'artisanal-editor.tree-sitter';
const _treeSitterDecorationPriority = 110;

/// Text controller that exposes app-level named-command dispatch.
///
/// Artisanal's model already owns command execution. The standalone editor
/// subclasses the widget controller only to publish those model changes to
/// syntax and diagnostic bindings.
final class EditorTextController extends TextAreaController {
  EditorTextController({required super.text}) {
    // Wheel/scrollbar scrolling moves the viewport independently of
    // the cursor (VS Code/Vim behavior); cursor movements still
    // reveal the cursor via the model's sync path.
    model.followCursor = false;
    // The editor draws its own completion popup; suppress the
    // model's built-in list so completions are not shown twice.
    model.showCompletionPopup = false;
    // Indent folds are derived from the initial text; edits
    // refresh them via the workspace change handler. Very large
    // documents skip the O(lines) derivation at open.
    if (model.lineCount <= 100000) {
      model.refreshIndentFolds();
    }
  }

  EditorCommandDispatchResult dispatch(String commandId, {Object? argument}) {
    final result = model.executeCommand(commandId, argument: argument);
    notifyListeners();
    return result;
  }

  /// Publishes a model change that did not pass through [dispatch]
  /// (viewport scrolling), so listeners repaint the editor lines.
  void notifyModelChanged() => notifyListeners();

  /// Requests completions through Artisanal's existing editor session.
  /// With [osc52Clipboard], `$CLIPBOARD` is resolved from the
  /// terminal (OSC 52) before the provider runs.
  Cmd requestCompletions(
    EditorCompletionProvider provider, {
    bool osc52Clipboard = false,
  }) {
    return model.requestCompletions(
      provider,
      osc52Clipboard: osc52Clipboard,
    );
  }

  /// Moves the active completion and publishes the selection change.
  void moveCompletion(int delta) {
    if (model.moveCompletionSelection(delta)) notifyListeners();
  }

  /// Accepts the active completion as one editor transaction.
  bool acceptCompletion() {
    final accepted = model.acceptCompletion();
    if (accepted) notifyListeners();
    return accepted;
  }

  /// Dismisses the current completion session.
  void cancelCompletions() {
    model.cancelCompletions();
    notifyListeners();
  }
}

final class _LanguageCompletionProvider implements EditorCompletionProvider {
  const _LanguageCompletionProvider({
    required this.path,
    required this.service,
  });

  final String path;
  final EditorLanguageService service;

  @override
  Future<EditorCompletionResult> provide(EditorCompletionRequest request) {
    return service.provideCompletions(path: path, request: request);
  }
}

/// Above this size the TODO/FIXME/HACK pattern scan is skipped
/// (like syntax folds/highlighting): even the framework's
/// native-search fast path rescans the whole text per keystroke.
const _patternDiagnosticsMaxChars = 8000000;

/// Settle delay for pattern diagnostics, matching the syntax
/// highlight debounce: a keystroke burst rescans once, not per
/// keystroke.
const _patternDiagnosticsDebounce = Duration(milliseconds: 120);

TextDocumentChange _noopDocumentChange(TextDocument document) {
  final end = document.length;
  final position = document.positionForOffset(end);
  return TextDocumentChange(
    startOffset: end,
    oldEndOffset: end,
    newEndOffset: end,
    startPosition: position,
    oldEndPosition: position,
    newEndPosition: position,
  );
}

final class _EditorDiagnostics {
  _EditorDiagnostics(this._controller) {
    // For very large buffers the pattern source is fed a dummy
    // empty controller instead of the real one: listening to the
    // real controller would materialize (join) the whole text on
    // every keystroke just to re-check its length. Pattern
    // markers stay disabled for such buffers (like folds).
    final disabled =
        _controller.document.length > _patternDiagnosticsMaxChars
        ? TextAreaController()
        : null;
    _disabledText = disabled;
    // Debounce above the source: it only ever sees the settled
    // snapshot, so its per-text-change sync (and whole-text scan)
    // runs once per edit burst instead of per keystroke. The
    // snapshot is seeded with the initial text so opening a file
    // still publishes pattern diagnostics immediately.
    final patternText = disabled == null
        ? ValueNotifier<String>(_controller.text)
        : null;
    _patternText = patternText;
    if (patternText != null) {
      final document = _controller.document;
      _patternIdentity = document.storageIdentity;
      _patternRevision = document.revision;
    }
    _patterns = TextPositionDiagnosticsSource(
      text: disabled ?? patternText!,
      buildDiagnostics: (text) {
        if (disabled != null || text.length > _patternDiagnosticsMaxChars) {
          return const [];
        }
        // The snapshot text is the controller's text at settle
        // time, so its existing document is that same text and
        // scanning it avoids a fresh TextDocument re-split.
        return textPatternDiagnosticsForDocument(
          document: _controller.document,
          rules: editorDiagnosticRules,
        );
      },
    );
    _patterns.addListener(_sync);
    if (patternText != null) {
      _controller.addListener(_schedulePatternSync);
    }
    _sync();
  }

  final EditorTextController _controller;
  late final TextPositionDiagnosticsSource _patterns;
  late final TextAreaController? _disabledText;
  late final ValueNotifier<String>? _patternText;
  List<TextPositionDiagnosticRange> _language = const [];
  Timer? _patternDebounce;
  Object? _patternIdentity;
  int _patternRevision = -1;
  bool _suspended = false;

  /// Stops pattern work while the buffer is not shown: cancels the
  /// pending debounce and drops the source's pinned text. The last
  /// settled snapshot text is kept, but staleness still derives from
  /// document revision, so edits while suspended stay pending.
  void suspend() {
    _suspended = true;
    _patternDebounce?.cancel();
    _patternDebounce = null;
    _patterns.dropCachedText();
  }

  /// Resumes pattern work, rescheduling only when the document moved
  /// past the settled snapshot while suspended.
  void resume() {
    _suspended = false;
    if (_patternStale) _schedulePatternSync();
  }

  /// Whether the document changed since the last settled pattern
  /// snapshot. Cursor/selection notifications do not change the
  /// document, so they neither schedule nor join the text.
  bool get _patternStale {
    final document = _controller.document;
    return !identical(document.storageIdentity, _patternIdentity) ||
        document.revision != _patternRevision;
  }

  void _schedulePatternSync() {
    if (_suspended || !_patternStale) return;
    _patternDebounce?.cancel();
    _patternDebounce = Timer(_patternDiagnosticsDebounce, _runPatternSync);
  }

  void _runPatternSync() {
    _patternDebounce = null;
    if (_suspended) return;
    final patternText = _patternText;
    if (patternText == null) return;
    // Record the snapshot revision first: publishing diagnostics
    // below notifies controller listeners, which must not
    // reschedule for the text just synced.
    final document = _controller.document;
    _patternIdentity = document.storageIdentity;
    _patternRevision = document.revision;
    // Equal text (edit burst netted out) is a no-op in both the
    // notifier and the source's last-text guard.
    patternText.value = _controller.text;
  }

  void setLanguage(Iterable<TextPositionDiagnosticRange> diagnostics) {
    _language = diagnostics.toList(growable: false);
    _sync();
  }

  /// Shifts language diagnostic ranges by [change] so underlines
  /// track the text until the server republishes, instead of
  /// being cleared (and flickering) on every keystroke.
  void shiftLanguage(TextDocumentChange change) {
    if (_language.isEmpty || change.isNoop) return;
    _language = [
      for (final d in _language) _shiftDiagnostic(d, change),
    ];
    _sync();
  }

  TextPositionDiagnosticRange _shiftDiagnostic(
    TextPositionDiagnosticRange d,
    TextDocumentChange change,
  ) {
    final start = _shiftPosition(d.startLine, d.startColumn, change, isStart: true);
    final end = _shiftPosition(d.endLine, d.endColumn, change, isStart: false);
    return TextPositionDiagnosticRange(
      startLine: start.line,
      startColumn: start.column,
      endLine: end.line,
      endColumn: end.column,
      severity: d.severity,
      code: d.code,
      message: d.message,
      source: d.source,
    );
  }

  TextPosition _shiftPosition(int line, int column, TextDocumentChange change, {required bool isStart}) {
    final start = change.startPosition;
    final oldEnd = change.oldEndPosition;
    final newEnd = change.newEndPosition;
    if (line < start.line || (line == start.line && column < start.column)) {
      return TextPosition(line: line, column: column);
    }
    if (line > oldEnd.line ||
        (line == oldEnd.line && column >= oldEnd.column)) {
      final shiftedLine = line + (newEnd.line - oldEnd.line);
      final shiftedColumn = line == oldEnd.line
          ? column + (newEnd.column - oldEnd.column)
          : column;
      return TextPosition(line: shiftedLine, column: shiftedColumn);
    }
    // Inside the replaced region: clamp to the change boundaries.
    return isStart
        ? TextPosition(line: start.line, column: start.column)
        : TextPosition(line: newEnd.line, column: newEnd.column);
  }

  void _sync() {
    final combined = [..._patterns.value, ..._language];
    if (combined.isEmpty) {
      _controller.clearDiagnostics();
    } else {
      _controller.setDiagnosticsFromPositions(combined);
    }
  }

  void dispose() {
    _patternDebounce?.cancel();
    _controller.removeListener(_schedulePatternSync);
    _patterns
      ..removeListener(_sync)
      ..dispose();
    _patternText?.dispose();
    _disabledText?.dispose();
  }
}

/// One open editor buffer and its product-specific mode/tooling state.
final class EditorBuffer {
  EditorBuffer({
    required this.file,
    required this.controller,
    required this.completionProvider,
    required this._onTextChanged,
    this._syntaxHighlighter,
  }) : _diagnostics = _EditorDiagnostics(controller),
       _lastDocument = controller.document.copy() {
    controller.addListener(_handleControllerChanged);
    // Supplying the file contents to TextAreaController is a replacement
    // operation, so discard that bootstrap snapshot before the user edits.
    // Otherwise the first undo restores the controller's empty default.
    controller.clearHistory();
    controller.model.markSaved();
    _refreshSyntax(immediately: true);
  }

  /// Current on-disk identity; updated in place by workspace file
  /// renames so the buffer (cursor, undo, decorations) survives.
  EditorFileEntry file;
  final EditorTextController controller;

  /// Whether automatic language requests can use full-document sync.
  bool get canSyncLanguageDocument => controller.document.length <= 8000000;

  final EditorCompletionProvider? completionProvider;
  final ModalEditingController modal = ModalEditingController();
  final void Function(EditorBuffer buffer) _onTextChanged;
  final EditorSyntaxHighlighter? _syntaxHighlighter;
  final _EditorDiagnostics _diagnostics;
  TextDocument _lastDocument;
  TextDocumentChange? _appliedChange;
  int _syntaxGeneration = 0;
  Timer? _syntaxDebounce;
  int _syntaxRunningGeneration = -1;
  int _syntaxLandedGeneration = -1;
  bool _disposed = false;

  /// Whether this buffer is currently shown (active or in a split
  /// leaf). Driven by the workspace shown-effect; new buffers start
  /// shown because `open` activates them immediately after creation.
  bool _isShown = true;
  bool _syntaxStale = false;
  bool _foldsStale = false;
  bool _inlayStale = false;

  bool get isShown => _isShown;

  /// Suspends or resumes background work for this buffer. Hiding
  /// cancels the syntax debounce (and invalidates in-flight parses)
  /// and suspends pattern diagnostics, but retains the external
  /// syntax layer: decorations are a pure function of the text and
  /// edits while hidden keep their ranges offset-aligned (see
  /// [_shiftSyntaxDecorations]), so a switch back shows colors
  /// immediately instead of flashing plain text through a debounce
  /// plus full reparse. The retained ranges are bounded by the
  /// document size. Showing reschedules highlighting only when
  /// work went stale while hidden. Fold/inlay timers are
  /// workspace-owned and handled by the workspace effect.
  void _setShown(bool shown) {
    if (_disposed || _isShown == shown) return;
    _isShown = shown;
    if (!shown) {
      _syntaxGeneration++;
      // Only outstanding work makes the retained layer stale: a
      // pending debounce cancelled here (its edit never got
      // highlighted), or a parse still in flight (the generation
      // bump drops its completion, whose callback stamps stale).
      // When the last highlight already landed for the current
      // text there is nothing to redo on resume.
      final hasOutstandingWork =
          (_syntaxDebounce?.isActive ?? false) || _syntaxRunningGeneration >= 0;
      _syntaxDebounce?.cancel();
      _syntaxDebounce = null;
      if (hasOutstandingWork) _syntaxStale = true;
      _diagnostics.suspend();
      // Evict only the highlighter cache: its UTF-8 bytes copy is
      // a second whole-text allocation no other owner retains.
      // The navigator's parse cache stays: its text reference
      // duplicates the string this (still open) buffer's controller
      // already retains, the node list is the comparatively small
      // pin, and resume folds/nav can still hit it.
      if (_syntaxHighlighter case TreeSitterSyntaxHighlighter ts) {
        ts.evictCache();
      }
      controller.document.evictDerivedCaches();
    } else {
      _diagnostics.resume();
      if (_syntaxStale) _refreshSyntax();
    }
  }

  bool get isDirty => controller.model.isDirty;

  /// Whether an external syntax highlighter (Tree-sitter) owns
  /// highlighting for this buffer's language. When true, the
  /// CodeEditor's built-in highlighting session must stay off so
  /// the two highlighters don't fight over colors per keystroke.
  bool get hasExternalSyntax {
    final highlighter = _syntaxHighlighter;
    return highlighter != null && highlighter.supports(file.language);
  }

  void markSaved() => controller.model.markSaved();

  void setLanguageDiagnostics(
    Iterable<TextPositionDiagnosticRange> diagnostics,
  ) {
    _diagnostics.setLanguage(diagnostics);
  }

  void _handleControllerChanged() {
    final document = controller.document;
    // Storage identity + revision change exactly when the text
    // does (persistent storages), so this replaces a whole-text
    // join + string compare per notification.
    if (identical(_lastDocument.storageIdentity, document.storageIdentity) &&
        _lastDocument.revision == document.revision) {
      return;
    }
    final peeked = controller.lastDocumentChange;
    final modelChange = identical(peeked, _appliedChange) ? null : peeked;
    final TextDocumentChange change;
    if (modelChange != null) {
      _appliedChange = modelChange;
      change = modelChange;
    } else if (document.lineCount <= 100000) {
      change = computeTextDocumentChangeForDocuments(
        previousDocument: _lastDocument,
        nextDocument: document,
      );
    } else {
      // No exact change recorded and diffing would scan the
      // whole document per keystroke; skip decoration shifting
      // (ranges refresh on their own debounced schedules).
      change = _noopDocumentChange(document);
    }
    _lastDocument = document.copy();
    // Keep existing LSP diagnostics until the server republishes,
    // shifting their ranges by the edit (clearing them on every
    // keystroke made underlines flicker). External syntax ranges
    // are shifted the same way so colors stay aligned until the
    // debounced reparse lands. The change is computed locally so
    // the CodeEditor's own incremental highlighter still receives
    // the model's change record.
    _diagnostics.shiftLanguage(change);
    _shiftSyntaxDecorations(change);
    _refreshSyntax();
    _onTextChanged(this);
  }

  /// Shifts external (Tree-sitter) decoration ranges by [change] so
  /// colors track the text instead of going stale/flapping until
  /// the debounced reparse replaces them.
  void _shiftSyntaxDecorations(TextDocumentChange change) {
    if (!hasExternalSyntax || change.isNoop) return;
    final current = controller.decorationsForLayer(_treeSitterDecorationLayer);
    if (current.isEmpty) return;
    final delta = change.insertedLength - change.deletedLength;
    final start = change.startOffset;
    final oldEnd = change.oldEndOffset;
    final shifted = <TextDecorationRange>[];
    var unchanged = true;
    for (final range in current) {
      final s = range.startOffset;
      final e = range.endOffset;
      final int newStart;
      final int newEnd;
      if (e <= start) {
        newStart = s;
        newEnd = e;
      } else if (s >= oldEnd) {
        newStart = s + delta;
        newEnd = e + delta;
      } else {
        newStart = s < start ? s : start;
        newEnd = e > oldEnd ? e + delta : start + change.insertedLength;
      }
      if (newEnd > newStart) {
        // Ranges are immutable; reuse the instance when the edit
        // does not move it so unchanged prefixes cost no allocation.
        if (newStart == s && newEnd == e) {
          shifted.add(range);
        } else {
          unchanged = false;
          shifted.add(
            TextDecorationRange(
              startOffset: newStart,
              endOffset: newEnd,
              styleKey: range.styleKey,
            ),
          );
        }
      } else {
        unchanged = false;
      }
    }
    if (unchanged) return;
    controller.setDecorationLayer(
      _treeSitterDecorationLayer,
      shifted,
      priority: _treeSitterDecorationPriority,
    );
  }

  void _refreshSyntax({bool immediately = false}) {
    if (!_isShown) {
      _syntaxStale = true;
      return;
    }
    final highlighter = _syntaxHighlighter;
    if (highlighter == null || !highlighter.supports(file.language)) return;
    final generation = ++_syntaxGeneration;
    final document = controller.document.copy();
    _syntaxDebounce?.cancel();
    if (!immediately) {
      _syntaxDebounce = Timer(
        const Duration(milliseconds: 120),
        () => _runSyntaxHighlight(highlighter, document, generation),
      );
      return;
    }
    _runSyntaxHighlight(highlighter, document, generation);
  }

  void _runSyntaxHighlight(
    EditorSyntaxHighlighter highlighter,
    TextDocument document,
    int generation,
  ) {
    if (!_isShown) {
      _syntaxStale = true;
      return;
    }
    _syntaxStale = false;
    _syntaxRunningGeneration = generation;
    unawaited(
      highlighter
          .highlight(languageId: file.language, document: document)
          .then((List<TextDecorationRange> decorations) {
            if (_syntaxRunningGeneration == generation) {
              _syntaxRunningGeneration = -1;
            }
            if (_disposed || generation != _syntaxGeneration || !_isShown) {
              // A newer highlight that already landed supersedes
              // this dropped completion; stamping stale for it
              // would force a redundant reparse on the next show.
              if (!_disposed && generation > _syntaxLandedGeneration) {
                _syntaxStale = true;
              }
              return;
            }
            _syntaxLandedGeneration = generation;
            _syntaxStale = false;
            controller.setDecorationLayer(
              _treeSitterDecorationLayer,
              decorations,
              priority: _treeSitterDecorationPriority,
            );
          })
          .catchError((Object _) {
            if (_syntaxRunningGeneration == generation) {
              _syntaxRunningGeneration = -1;
            }
            if (_disposed || generation != _syntaxGeneration || !_isShown) {
              if (!_disposed && generation > _syntaxLandedGeneration) {
                _syntaxStale = true;
              }
              return;
            }
            controller.clearDecorationLayer(_treeSitterDecorationLayer);
          }),
    );
  }

  void dispose() {
    _disposed = true;
    _syntaxGeneration++;
    _syntaxDebounce?.cancel();
    controller.removeListener(_handleControllerChanged);
    _diagnostics.dispose();
    controller.dispose();
  }
}

/// One literal workspace-search occurrence.
final class EditorSearchMatch {
  const EditorSearchMatch({
    required this.file,
    required this.line,
    required this.column,
    required this.offset,
    required this.lineText,
  });

  /// File containing the match.
  final EditorFileEntry file;

  /// Zero-based line of the match.
  final int line;

  /// Zero-based grapheme column of the match on [line].
  final int column;

  /// Grapheme offset of the match in the file's [TextDocument].
  final int offset;

  /// Full text of the matching line (without the newline).
  final String lineText;
}

/// An application-level workspace update for the widget event loop.
final class EditorWorkspaceEvent {
  const EditorWorkspaceEvent({this.message, this.filesChanged = false});

  final String? message;

  /// The discovered file list changed (create/rename/delete);
  /// listeners should rebuild file-tree projections.
  final bool filesChanged;
}

/// Open buffers, active selection, and filesystem operations for one project.
final class EditorWorkspace {
  EditorWorkspace({
    required this.root,
    required this.files,
    required this._repository,
    this._languageService,
    this._languageServices = const {},
    this._syntaxHighlighter,
    this.includeHidden = false,
  }) {
    for (final service in _allLanguageServices) {
      _languageSubscriptions.add(
        service.events.listen(_handleLanguageEvent),
      );
    }
    _shownEffect = effect(_syncShownBuffers);
  }

  /// Per-language services (preferred over the single fallback
  /// [_languageService] when a language id matches).
  final Map<String, EditorLanguageService> _languageServices;

  Iterable<EditorLanguageService> get _allLanguageServices => {
    ?_languageService,
    ..._languageServices.values,
  };

  EditorLanguageService? _serviceFor(String languageId) =>
      _languageServices[languageId] ?? _languageService;

  final String root;
  List<EditorFileEntry> files;

  /// Whether discovery includes hidden files (kept across refreshes).
  final bool includeHidden;
  final EditorFileRepository _repository;
  final EditorLanguageService? _languageService;
  final EditorSyntaxHighlighter? _syntaxHighlighter;
  final Map<String, EditorBuffer> _buffers = {};
  final Map<String, Future<void>> _saveQueues = {};

  /// Whether inlay hints are currently shown (set by the shell
  /// from user settings; gates refresh work).
  bool inlayHintsEnabled = true;

  final Map<String, Timer> _inlayTimers = {};
  final Map<String, Timer> _foldTimers = {};
  final StreamController<EditorWorkspaceEvent> _events =
      StreamController.broadcast(sync: true);
  final List<String> _output = [];
  final List<StreamSubscription<EditorLanguageEvent>>
  _languageSubscriptions = [];

  /// Path of the active (focused) buffer; all writes go through
  /// [_setActivePath] so the shown-effect below stays the single
  /// suspend/resume driver.
  final Signal<String?> _activePathSignal = Signal<String?>(null);

  /// Paths shown in split leaves, pushed by the editor screen.
  /// Defaults to tracking [_activePathSignal] until the screen
  /// pushes an explicit set (see [setVisiblePaths]).
  final Signal<Set<String>> _visiblePathsSignal =
      Signal<Set<String>>(const <String>{});
  bool _visiblePushed = false;
  late final EffectCleanup _shownEffect;

  final Map<String, EditorBuffer> _buffersByUri = {};
  final Map<String, EditorBuffer> _buffersByCanonicalPath = {};
  bool _disposed = false;
  bool _languageReady = false;

  ReadonlySignal<String?> get activePathSignal => _activePathSignal;

  ReadonlySignal<Set<String>> get visiblePathsSignal => _visiblePathsSignal;

  String? get activePath => _activePathSignal.value;

  /// O(1) exact-path membership (buffers are keyed by file path).
  bool isOpenPath(String path) => _buffers.containsKey(path);

  /// O(1) lookup by canonical path, as produced by
  /// `p.canonicalize(buffer.file.path)` when a buffer is indexed.
  /// Callers canonicalize their path once before calling. The index
  /// is maintained across open, close, rename, and save-as.
  EditorBuffer? bufferForCanonicalPath(String canonicalPath) =>
      _buffersByCanonicalPath[canonicalPath];

  void _setActivePath(String? path) {
    if (_activePathSignal.peek() == path) return;
    batch(() {
      _activePathSignal.value = path;
      if (!_visiblePushed) {
        _visiblePathsSignal.value = path == null
            ? const <String>{}
            : Set<String>.unmodifiable({path});
      }
    });
  }

  /// Records the leaf-visible path set pushed by the screen. The
  /// write is skipped when the set is unchanged so the shown-effect
  /// only fires on real visibility changes.
  void setVisiblePaths(Set<String> paths) {
    _visiblePushed = true;
    final next = Set<String>.unmodifiable(paths);
    final current = _visiblePathsSignal.peek();
    if (current.length == next.length && current.containsAll(next)) return;
    _visiblePathsSignal.value = next;
  }

  void _replaceVisiblePath(String oldPath, String newPath) {
    if (!_visiblePushed || !_visiblePathsSignal.peek().contains(oldPath)) {
      return;
    }
    setVisiblePaths(
      _visiblePathsSignal.peek().toSet()
        ..remove(oldPath)
        ..add(newPath),
    );
  }

  /// The one suspend/resume driver: a buffer is shown when it is
  /// active or in a pushed leaf-visible set. Each buffer's own flag
  /// is the previous-state record, so only buffers whose shown-ness
  /// flipped are touched.
  void _syncShownBuffers() {
    if (_disposed) return;
    final active = _activePathSignal.value;
    final visible = _visiblePathsSignal.value;
    for (final buffer in _buffers.values) {
      final path = buffer.file.path;
      final shown = path == active || visible.contains(path);
      if (buffer._isShown == shown) continue;
      if (shown) {
        buffer._setShown(true);
        if (buffer._foldsStale) {
          buffer._foldsStale = false;
          _scheduleSyntaxFolds(buffer);
        }
        if (buffer._inlayStale) {
          buffer._inlayStale = false;
          _scheduleInlayRefresh(buffer);
        }
      } else {
        _foldTimers.remove(path)?.cancel();
        _inlayTimers.remove(path)?.cancel();
        buffer._foldsStale = true;
        buffer._inlayStale = true;
        buffer._setShown(false);
      }
    }
  }

  void _indexBuffer(EditorBuffer buffer) {
    _buffersByUri[Uri.file(buffer.file.path).toString()] = buffer;
    _buffersByCanonicalPath[p.canonicalize(buffer.file.path)] = buffer;
  }

  void _unindexBuffer(EditorBuffer buffer) {
    _buffersByUri.remove(Uri.file(buffer.file.path).toString());
    _buffersByCanonicalPath.remove(p.canonicalize(buffer.file.path));
  }

  void _movePathTimers(String oldPath, String newPath) {
    final foldTimer = _foldTimers.remove(oldPath);
    if (foldTimer != null) _foldTimers[newPath] = foldTimer;
    final inlayTimer = _inlayTimers.remove(oldPath);
    if (inlayTimer != null) _inlayTimers[newPath] = inlayTimer;
  }

  List<EditorBuffer> get openBuffers => List.unmodifiable(_buffers.values);

  /// Workspace changes consumed by the Artisanal widget event loop.
  Stream<EditorWorkspaceEvent> get events => _events.stream;

  /// Recent language-service output, oldest first.
  List<String> get outputLines => List.unmodifiable(_output);

  /// Whether the configured language server completed its handshake.
  bool get languageReady => _languageReady;

  EditorBuffer? get activeBuffer {
    final path = _activePathSignal.value;
    return path == null ? null : _buffers[path];
  }

  /// Opens the file at [path] (absolute or workspace-relative),
  /// reusing its discovered entry when present.
  Future<EditorBuffer> openPath(String path) {
    final canonical = p.canonicalize(
      p.isAbsolute(path) ? path : p.join(root, path),
    );
    for (final file in files) {
      if (p.canonicalize(file.path) == canonical) return open(file);
    }
    return open(_repository.entryForPath(canonical, root: root));
  }

  Future<EditorBuffer> open(EditorFileEntry file) async {
    final existing = _buffers[file.path];
    if (existing != null) {
      _setActivePath(file.path);
      return existing;
    }

    final text = await _repository.read(file);
    final controller = EditorTextController(text: text);
    final languageService = _serviceFor(file.language);
    final buffer = EditorBuffer(
      file: file,
      controller: controller,
      completionProvider:
          languageService != null && languageService.supports(file.language)
          ? _LanguageCompletionProvider(
              path: file.path,
              service: languageService,
            )
          : null,
      syntaxHighlighter: _syntaxHighlighter,
      onTextChanged: _handleBufferTextChanged,
    );
    _buffers[file.path] = buffer;
    _indexBuffer(buffer);
    _setActivePath(file.path);
    _scheduleInlayRefresh(buffer);
    _scheduleSyntaxFolds(buffer);
    // Full-text LSP sync is skipped above the large-document
    // limit, including the initial didOpen (sending 594 MB to
    // the server at open previously stalled startup).
    if (buffer.canSyncLanguageDocument) {
      _serviceFor(file.language)?.openDocument(
        path: file.path,
        languageId: file.language,
        text: text,
      );
    }
    return buffer;
  }

  void _handleBufferTextChanged(EditorBuffer buffer) {
    // Keep fold ranges in step with edits (collapse state is
    // retained for headers that still start a fold). On very
    // large documents the O(lines) fold recomputation per
    // keystroke would freeze typing, so folds stay as they were
    // (computed once at open) above the threshold.
    if (buffer.controller.model.lineCount <= 100000) {
      buffer.controller.model.refreshIndentFolds();
    }
    _scheduleSyntaxFolds(buffer);
    // Full-text LSP sync per keystroke is untenable (and the
    // join expensive) on very large buffers; server features
    // degrade there just like folds/highlighting do.
    if (buffer.canSyncLanguageDocument) {
      _serviceFor(buffer.file.language)?.changeDocument(
        path: buffer.file.path,
        text: buffer.controller.text,
      );
    }
    _scheduleInlayRefresh(buffer);
    _emit();
  }

  /// Debounces Tree-sitter fold computation after edits; syntax
  /// folds merge over the indent folds refreshed synchronously.
  void _scheduleSyntaxFolds(EditorBuffer buffer) {
    final path = buffer.file.path;
    if (!buffer._isShown) {
      buffer._foldsStale = true;
      _foldTimers.remove(path)?.cancel();
      return;
    }
    _foldTimers[path]?.cancel();
    _foldTimers[path] = Timer(
      const Duration(milliseconds: 300),
      () => unawaited(_applySyntaxFolds(buffer)),
    );
  }

  Future<void> _applySyntaxFolds(EditorBuffer buffer) async {
    if (_disposed) return;
    if (!buffer._isShown) {
      buffer._foldsStale = true;
      return;
    }
    // Tree-sitter parses the whole document; skip syntax folds on
    // very large files rather than stalling edits for seconds.
    // (Check grapheme length before materializing the text.)
    if (!buffer.canSyncLanguageDocument) return;
    final text = buffer.controller.text;
    final List<FoldRange> syntaxFolds;
    try {
      final navigator = await TreeSitterNavigator.initialize();
      syntaxFolds = await navigator.computeFolds(
        languageId: buffer.file.language,
        document: TextDocument(text: text),
      );
    } catch (_) {
      return; // Decorative: keep indent folds when parsing fails.
    }
    if (_disposed || syntaxFolds.isEmpty || buffer.controller.text != text) {
      return;
    }
    if (!buffer._isShown) {
      buffer._foldsStale = true;
      return;
    }
    final model = buffer.controller.model;
    final byRange = <(int, int), FoldRange>{};
    for (final range in model.folds.ranges) {
      if (range.kind != FoldKind.syntax) {
        byRange[(range.startLine, range.endLine)] = range;
      }
    }
    for (final range in syntaxFolds) {
      byRange[(range.startLine, range.endLine)] = range;
    }
    final merged = byRange.values.toList()
      ..sort((a, b) {
        final byStart = a.startLine.compareTo(b.startLine);
        return byStart != 0 ? byStart : b.endLine.compareTo(a.endLine);
      });
    model.folds = model.folds.retain(merged);
    buffer.controller.notifyModelChanged();
  }

  void _scheduleInlayRefresh(EditorBuffer buffer) {
    final service = _serviceFor(buffer.file.language);
    if (!inlayHintsEnabled || service is! EditorInlayHintProvider) return;
    if (!buffer.canSyncLanguageDocument) return;
    final path = buffer.file.path;
    if (!buffer._isShown) {
      buffer._inlayStale = true;
      _inlayTimers.remove(path)?.cancel();
      return;
    }
    _inlayTimers[path]?.cancel();
    _inlayTimers[path] = Timer(
      const Duration(milliseconds: 400),
      () => unawaited(refreshInlayHints(buffer)),
    );
  }

  /// Fetches inlay hints for [buffer] and applies them as an
  /// inline virtual layer. Failures clear hints silently (they
  /// are decorative).
  Future<void> refreshInlayHints(EditorBuffer buffer) async {
    if (!buffer._isShown) {
      buffer._inlayStale = true;
      return;
    }
    final service = _serviceFor(buffer.file.language);
    if (service == null ||
        service is! EditorInlayHintProvider ||
        !service.supports(buffer.file.language)) {
      return;
    }
    if (!inlayHintsEnabled) {
      buffer.controller.setInlineVirtualLayer('inlay', const []);
      return;
    }
    final provider = service as EditorInlayHintProvider;
    try {
      final document = buffer.controller.document;
      final lastLine = document.lineCount - 1;
      final hints = await provider.provideInlayHints(
        path: buffer.file.path,
        documentText: buffer.controller.text,
        start: const EditorLanguagePosition(line: 0, character: 0),
        end: EditorLanguagePosition(
          line: lastLine < 0 ? 0 : lastLine,
          character: lastLine < 0 ? 0 : document.lineLength(lastLine),
        ),
      );
      if (!identical(_buffers[buffer.file.path], buffer)) return;
      buffer.controller.setInlineVirtualLayer('inlay', [
        for (final hint in hints)
          _inlineHintFor(document, hint),
      ]);
    } catch (_) {
      // Decorative only.
    }
  }

  InlineHint _inlineHintFor(TextDocument document, EditorInlayHint hint) {
    final offset = editorOffsetForLanguagePosition(
      document,
      hint.line,
      hint.character,
    );
    final position = document.positionForOffset(offset);
    return InlineHint(
      lineIndex: position.line,
      column: position.column,
      text: hint.text,
    );
  }

  void _handleLanguageEvent(EditorLanguageEvent event) {
    if (_disposed) return;
    switch (event) {
      case EditorLanguageDiagnostics(:final uri, :final diagnostics):
        final buffer = _bufferForUri(uri);
        if (buffer == null) return;
        buffer.setLanguageDiagnostics(
          toEditorDiagnostics(buffer.controller.document, diagnostics),
        );
        // Diagnostics are stored either way, but only a shown buffer
        // should trigger a whole-screen rebuild.
        if (buffer._isShown) _emit();
      case EditorLanguageInlayHintRefresh():
        for (final buffer in openBuffers) {
          if (buffer._isShown) {
            unawaited(refreshInlayHints(buffer));
          } else {
            buffer._inlayStale = true;
          }
        }
      case EditorLanguageStatus(:final message, :final ready):
        if (ready != null) _languageReady = ready;
        _output.add(message);
        if (_output.length > 100) {
          _output.removeRange(0, _output.length - 100);
        }
        _emit(message);
    }
  }

  EditorBuffer? _bufferForUri(String uri) => _buffersByUri[uri];

  void _emit([String? message]) {
    if (!_disposed) {
      _events.add(EditorWorkspaceEvent(message: message));
    }
  }

  void activate(EditorBuffer buffer) {
    if (_buffers.containsKey(buffer.file.path)) {
      _setActivePath(buffer.file.path);
    }
  }

  void activateNext({bool backwards = false}) {
    final buffers = openBuffers;
    if (buffers.length < 2) return;
    final current = buffers.indexOf(activeBuffer!);
    final delta = backwards ? -1 : 1;
    final next = (current + delta) % buffers.length;
    _setActivePath(buffers[next].file.path);
  }

  /// Requests hover documentation for [buffer]'s current cursor.
  Future<EditorLanguageHover?> requestHover(EditorBuffer buffer) =>
      requestHoverAt(buffer, buffer.controller.model.cursorOffset);

  /// Hover info at an arbitrary grapheme [offset] (e.g. from a
  /// mouse-hover position rather than the cursor).
  Future<EditorLanguageHover?> requestHoverAt(
    EditorBuffer buffer,
    int offset,
  ) {
    final languageService = _serviceFor(buffer.file.language);
    if (languageService == null ||
        !languageService.supports(buffer.file.language)) {
      return Future.value();
    }
    return languageService.provideHover(
      path: buffer.file.path,
      documentText: buffer.controller.text,
      cursorOffset: offset,
    );
  }

  /// Requests the definition of the symbol at [buffer]'s cursor.
  Future<EditorLanguageLocation?> requestDefinition(EditorBuffer buffer) {
    final languageService = _serviceFor(buffer.file.language);
    if (languageService == null ||
        !languageService.supports(buffer.file.language)) {
      return Future.value();
    }
    return languageService.provideDefinition(
      path: buffer.file.path,
      documentText: buffer.controller.text,
      cursorOffset: buffer.controller.model.cursorOffset,
    );
  }

  /// Shared routing for single-target goto requests.
  Future<EditorLanguageLocation?> _requestGotoLocation(
    EditorBuffer buffer,
    Future<EditorLanguageLocation?> Function(EditorLanguageService service)
    request,
  ) {
    final languageService = _serviceFor(buffer.file.language);
    if (languageService == null ||
        !languageService.supports(buffer.file.language)) {
      return Future.value();
    }
    return request(languageService);
  }

  /// Requests the declaration of the symbol at [buffer]'s cursor.
  Future<EditorLanguageLocation?> requestDeclaration(EditorBuffer buffer) =>
      _requestGotoLocation(
        buffer,
        (service) => service.provideDeclaration(
          path: buffer.file.path,
          documentText: buffer.controller.text,
          cursorOffset: buffer.controller.model.cursorOffset,
        ),
      );

  /// Requests the type definition of [buffer]'s cursor symbol.
  Future<EditorLanguageLocation?> requestTypeDefinition(
    EditorBuffer buffer,
  ) => _requestGotoLocation(
    buffer,
    (service) => service.provideTypeDefinition(
      path: buffer.file.path,
      documentText: buffer.controller.text,
      cursorOffset: buffer.controller.model.cursorOffset,
    ),
  );

  /// Requests an implementation of [buffer]'s cursor symbol.
  Future<EditorLanguageLocation?> requestImplementation(
    EditorBuffer buffer,
  ) => _requestGotoLocation(
    buffer,
    (service) => service.provideImplementation(
      path: buffer.file.path,
      documentText: buffer.controller.text,
      cursorOffset: buffer.controller.model.cursorOffset,
    ),
  );

  /// Requests the call hierarchy at [buffer]'s cursor in
  /// [direction], flattened to search matches (depth-indented
  /// labels) for display in the results panel.
  Future<List<EditorSearchMatch>> requestCallHierarchyMatches(
    EditorBuffer buffer,
    EditorCallHierarchyDirection direction,
  ) async {
    final languageService = _serviceFor(buffer.file.language);
    if (languageService == null ||
        !languageService.supports(buffer.file.language)) {
      return const [];
    }
    final tree = await languageService.provideCallHierarchy(
      path: buffer.file.path,
      documentText: buffer.controller.text,
      cursorOffset: buffer.controller.model.cursorOffset,
      direction: direction,
    );
    final matches = <EditorSearchMatch>[];

    Future<void> walk(EditorCallHierarchyItem item, int depth) async {
      if (matches.length >= 100) return;
      final location = item.location;
      final open = _bufferForPath(location.path);
      final file =
          open?.file ??
          files
                  .where(
                    (f) => p.canonicalize(f.path) == p.canonicalize(location.path),
                  )
                  .firstOrNull ??
          _repository.entryForPath(location.path, root: root);
      final String text;
      try {
        text =
            open?.controller.text ?? await _repository.read(file);
      } on FileSystemException {
        return;
      }
      final document = TextDocument(text: text);
      final offset = editorOffsetForLanguagePosition(
        document,
        location.line,
        location.character,
      );
      final position = document.positionForOffset(offset);
      matches.add(
        EditorSearchMatch(
          file: file,
          line: position.line,
          column: position.column,
          offset: offset,
          lineText:
              '${'  ' * depth}${item.name} — '
              '${document.lineAt(position.line).trim()}',
        ),
      );
      for (final child in item.children) {
        await walk(child, depth + 1);
      }
    }

    for (final rootItem in tree) {
      await walk(rootItem, 0);
    }
    return List.unmodifiable(matches);
  }

  /// Requests code actions at [buffer]'s cursor (or selection),
  /// including diagnostics overlapping the requested range.
  Future<List<EditorLanguageCodeAction>> requestCodeActions(
    EditorBuffer buffer,
  ) {
    final languageService = _serviceFor(buffer.file.language);
    if (languageService == null ||
        !languageService.supports(buffer.file.language)) {
      return Future.value(const []);
    }
    final document = buffer.controller.document;
    final model = buffer.controller.model;
    final int startOffset;
    final int endOffset;
    final selection = model.selectionBase;
    final extent = model.selectionExtent;
    if (selection != null && extent != null && model.hasSelection) {
      startOffset = document.offsetForPosition(
        TextPosition(line: selection.line, column: selection.column),
      );
      endOffset = document.offsetForPosition(
        TextPosition(line: extent.line, column: extent.column),
      );
    } else {
      startOffset = model.cursorOffset;
      endOffset = model.cursorOffset;
    }
    final diagnostics = <EditorLanguageDiagnostic>[];
    for (final diagnostic in buffer.controller.diagnostics) {
      final start = diagnostic.startOffset;
      final end = diagnostic.endOffset;
      if (end < startOffset || start > endOffset) continue;
      final lspStart = toEditorLanguagePosition(document, start);
      final lspEnd = toEditorLanguagePosition(document, end);
      diagnostics.add(
        EditorLanguageDiagnostic(
          startLine: lspStart.line,
          startCharacter: lspStart.character,
          endLine: lspEnd.line,
          endCharacter: lspEnd.character,
          severity: diagnostic.severity,
          message: diagnostic.message ?? diagnostic.code ?? '',
          code: diagnostic.code,
          source: diagnostic.source,
        ),
      );
    }
    return languageService.provideCodeActions(
      path: buffer.file.path,
      documentText: buffer.controller.text,
      request: EditorCodeActionRequest(
        start: toEditorLanguagePosition(document, startOffset),
        end: toEditorLanguagePosition(document, endOffset),
        diagnostics: diagnostics,
      ),
    );
  }

  /// Executes a server [command] through the language service.
  Future<void> executeCodeActionCommand(EditorLanguageCommand command) {
    // Commands carry no language; execute on the fallback service.
    final languageService = _languageService;
    if (languageService == null) return Future.value();
    return languageService.executeCommand(
      name: command.name,
      arguments: command.arguments,
    );
  }

  /// Requests references to the symbol at [buffer]'s cursor,
  /// enriched with per-file line text for display (capped at 100).
  /// Raw reference locations at the cursor (for highlight
  /// decorations). Empty when no language service supports the file.
  Future<List<EditorLanguageLocation>> requestReferenceLocations(
    EditorBuffer buffer,
  ) async {
    final languageService = _serviceFor(buffer.file.language);
    if (languageService == null ||
        !languageService.supports(buffer.file.language)) {
      return const [];
    }
    return languageService.provideReferences(
      path: buffer.file.path,
      documentText: buffer.controller.text,
      cursorOffset: buffer.controller.model.cursorOffset,
    );
  }

  Future<List<EditorSearchMatch>> requestReferences(EditorBuffer buffer) async {
    final locations = await requestReferenceLocations(buffer);
    final matches = <EditorSearchMatch>[];
    for (final location in locations.take(100)) {
      final open = _bufferForPath(location.path);
      final file =
          open?.file ??
          files.where((f) => p.canonicalize(f.path) == p.canonicalize(location.path)).firstOrNull ??
          _repository.entryForPath(location.path, root: root);
      final String text;
      try {
        text = open?.controller.text ?? await _repository.read(file);
      } on FileSystemException {
        continue;
      }
      final document = TextDocument(text: text);
      final offset = editorOffsetForLanguagePosition(
        document,
        location.line,
        location.character,
      );
      final position = document.positionForOffset(offset);
      matches.add(
        EditorSearchMatch(
          file: file,
          line: position.line,
          column: position.column,
          offset: offset,
          lineText: document.lineAt(position.line),
        ),
      );
    }
    return List.unmodifiable(matches);
  }

  /// Formats [buffer] through the language service, applying the
  /// returned edits. Returns the number of edits applied.
  Future<int> formatDocument(EditorBuffer buffer) async {
    final languageService = _serviceFor(buffer.file.language);
    if (languageService == null ||
        !languageService.supports(buffer.file.language)) {
      return 0;
    }
    final edits = await languageService.provideFormatting(
      path: buffer.file.path,
      documentText: buffer.controller.text,
    );
    if (edits.isEmpty) return 0;
    final result = await applyWorkspaceEdit(
      EditorLanguageWorkspaceEdit(
        editsByPath: {buffer.file.path: edits},
      ),
    );
    return result.applied;
  }

  /// Renames the symbol at [buffer]'s cursor to [newName] through
  /// the language service, returning the workspace edit (not yet
  /// applied) or null when unsupported/unrenameable.
  Future<EditorLanguageWorkspaceEdit?> renameSymbol(
    EditorBuffer buffer,
    String newName,
  ) {
    final languageService = _serviceFor(buffer.file.language);
    if (languageService == null ||
        !languageService.supports(buffer.file.language)) {
      return Future.value();
    }
    return languageService.renameSymbol(
      path: buffer.file.path,
      documentText: buffer.controller.text,
      cursorOffset: buffer.controller.model.cursorOffset,
      newName: newName,
    );
  }

  /// Requests [buffer]'s document outline as display matches
  /// (indented by symbol depth, name as the trailing text).
  Future<List<EditorSearchMatch>> documentSymbols(EditorBuffer buffer) async {
    final languageService = _serviceFor(buffer.file.language);
    if (languageService == null ||
        !languageService.supports(buffer.file.language)) {
      return const [];
    }
    final symbols = await languageService.documentSymbols(
      path: buffer.file.path,
      documentText: buffer.controller.text,
    );
    final document = buffer.controller.document;
    final matches = <EditorSearchMatch>[];
    for (final symbol in symbols) {
      final offset = editorOffsetForLanguagePosition(
        document,
        symbol.location.line,
        symbol.location.character,
      );
      final position = document.positionForOffset(offset);
      matches.add(
        EditorSearchMatch(
          file: buffer.file,
          line: position.line,
          column: position.column,
          offset: offset,
          lineText: '${'  ' * symbol.depth}${symbol.name}',
        ),
      );
    }
    return matches;
  }

  /// Requests signature help at [buffer]'s cursor.
  Future<EditorLanguageSignatureHelp?> requestSignatureHelp(
    EditorBuffer buffer,
  ) {
    final languageService = _serviceFor(buffer.file.language);
    if (languageService == null ||
        !languageService.supports(buffer.file.language)) {
      return Future.value();
    }
    return languageService.provideSignatureHelp(
      path: buffer.file.path,
      documentText: buffer.controller.text,
      cursorOffset: buffer.controller.model.cursorOffset,
    );
  }

  /// Applies LSP edits to a large open buffer as descending
  /// local range edits (UTF-16 positions converted per line), so
  /// rename/code-action round-trips on multi-MB buffers do not
  /// join and rebuild the whole text.
  void _applyTextEditsToDocument(
    EditorBuffer buffer,
    List<EditorLanguageTextEdit> edits,
  ) {
    final sorted = [...edits]..sort((a, b) {
      final byLine = b.startLine.compareTo(a.startLine);
      return byLine != 0
          ? byLine
          : b.startCharacter.compareTo(a.startCharacter);
    });
    buffer.controller.model.editTransaction((model) {
      int offsetFor(int line, int utf16Character) {
        final document = model.document;
        final clampedLine = line.clamp(0, document.lineCount - 1);
        final column = lspUtf16ToGraphemeColumn(
          document,
          clampedLine,
          utf16Character,
          roundUp: false,
        );
        return document.lineStartOffset(clampedLine) + column;
      }

      for (final edit in sorted) {
        model.replaceTextRange(
          startOffset: offsetFor(edit.startLine, edit.startCharacter),
          endOffset: offsetFor(edit.endLine, edit.endCharacter),
          replacement: edit.newText,
        );
      }
    });
    buffer.controller.notifyModelChanged();
  }

  /// Applies [edit]'s text edits, returning how many were applied
  /// and how many file operations were skipped (unsupported).
  Future<({int applied, int skippedFileOps})> applyWorkspaceEdit(
    EditorLanguageWorkspaceEdit edit,
  ) async {
    var applied = 0;
    for (final entry in edit.editsByPath.entries) {
      final edits = entry.value;
      if (edits.isEmpty) continue;
      final buffer = _bufferForPath(entry.key);
      if (buffer != null) {
        if (buffer.canSyncLanguageDocument) {
          buffer.controller.text = _applyTextEdits(
            buffer.controller.text,
            edits,
          );
        } else {
          _applyTextEditsToDocument(buffer, edits);
        }
      } else {
        final file = _repository.entryForPath(entry.key, root: root);
        final text = await _repository.read(file);
        await _repository.write(file, _applyTextEdits(text, edits));
      }
      applied += edits.length;
    }
    return (applied: applied, skippedFileOps: edit.fileOperationCount);
  }

  /// Applies LSP [edits] (UTF-16 ranges) to [text] in descending
  /// order so earlier offsets stay valid.
  String _applyTextEdits(String text, List<EditorLanguageTextEdit> edits) {
    final sorted = [...edits]..sort((a, b) {
      final byLine = b.startLine.compareTo(a.startLine);
      return byLine != 0
          ? byLine
          : b.startCharacter.compareTo(a.startCharacter);
    });
    var result = text;
    for (final edit in sorted) {
      final document = TextDocument(text: result);
      final startColumn = lspUtf16ToGraphemeColumn(
        document,
        edit.startLine,
        edit.startCharacter,
        roundUp: false,
      );
      final endColumn = lspUtf16ToGraphemeColumn(
        document,
        edit.endLine,
        edit.endCharacter,
        roundUp: false,
      );
      final lines = result.split('\n');
      final prefix = document.lineGraphemesAt(edit.startLine).take(startColumn).join();
      final suffix =
          document.lineGraphemesAt(edit.endLine).skip(endColumn).join();
      final replacement = prefix + edit.newText + suffix;
      lines.replaceRange(
        edit.startLine,
        (edit.endLine + 1).clamp(edit.startLine + 1, lines.length),
        replacement.split('\n'),
      );
      result = lines.join('\n');
    }
    return result;
  }

  /// Opens [location]'s document (activating it) and returns the
  /// buffer with the grapheme offset for its LSP position.
  Future<(EditorBuffer buffer, int offset)> openLocation(
    EditorLanguageLocation location,
  ) async {
    final existing = _bufferForPath(location.path);
    final buffer =
        existing ??
        await open(_repository.entryForPath(location.path, root: root));
    final offset = editorOffsetForLanguagePosition(
      buffer.controller.document,
      location.line,
      location.character,
    );
    return (buffer, offset);
  }

  /// Searches every file in the workspace for literal [query]
  /// occurrences (case-sensitive), using live buffer text for open
  /// files. Results are capped at [limit]; unreadable files are
  /// skipped.
  Future<List<EditorSearchMatch>> search(String query, {int limit = 200}) async {
    if (query.isEmpty || limit <= 0) return const [];
    final results = <EditorSearchMatch>[];
    for (final file in files) {
      final buffer = _bufferForPath(file.path);
      final String text;
      try {
        text = buffer?.controller.text ?? await _repository.read(file);
      } on FileSystemException {
        continue;
      }
      if (!text.contains(query)) continue;
      final document = TextDocument(text: text);
      for (var line = 0; line < document.lineCount; line++) {
        final lineText = document.lineAt(line);
        var start = 0;
        while (start <= lineText.length) {
          final index = lineText.indexOf(query, start);
          if (index < 0) break;
          final offset = editorOffsetForLanguagePosition(document, line, index);
          final position = document.positionForOffset(offset);
          results.add(
            EditorSearchMatch(
              file: file,
              line: position.line,
              column: position.column,
              offset: offset,
              lineText: lineText,
            ),
          );
          if (results.length >= limit) return List.unmodifiable(results);
          start = index + 1;
        }
      }
    }
    return List.unmodifiable(results);
  }

  /// Opens [match]'s file (activating it) and returns the buffer
  /// with the match offset clamped to its document.
  Future<(EditorBuffer buffer, int offset)> openMatch(
    EditorSearchMatch match,
  ) async {
    final buffer =
        _bufferForPath(match.file.path) ?? await open(match.file);
    final length = buffer.controller.document.length;
    return (buffer, match.offset.clamp(0, length));
  }

  EditorBuffer? _bufferForPath(String path) =>
      bufferForCanonicalPath(p.canonicalize(path));

  Future<void> saveActive() async {
    final buffer = activeBuffer;
    if (buffer == null) return;
    await save(buffer);
  }

  /// Persists [buffer] without changing the active buffer.
  Future<void> save(EditorBuffer buffer) {
    final path = buffer.file.path;
    if (!_buffers.containsKey(path)) return Future.value();
    final previous = _saveQueues[path] ?? Future.value();
    late final Future<void> queued;
    queued = _runQueuedSave(buffer, previous).whenComplete(() {
      if (identical(_saveQueues[path], queued)) {
        _saveQueues.remove(path);
      }
    });
    _saveQueues[path] = queued;
    return queued;
  }

  Future<void> _runQueuedSave(
    EditorBuffer buffer,
    Future<void> previous,
  ) async {
    try {
      await previous;
    } on Object {
      // A failed save must not permanently block later save attempts.
    }
    if (!_buffers.containsKey(buffer.file.path)) return;
    // Stream the snapshot to disk (no whole-text join/copy);
    // markSaved only if nothing changed while writing.
    final snapshot = buffer.controller.document.copy();
    await _repository.writeDocument(buffer.file, snapshot);
    final current = buffer.controller.document;
    if (identical(current.storageIdentity, snapshot.storageIdentity) &&
        current.revision == snapshot.revision) {
      buffer.markSaved();
    }
    if (buffer.canSyncLanguageDocument) {
      _serviceFor(buffer.file.language)?.saveDocument(
        path: buffer.file.path,
        text: snapshot.text,
      );
    }
  }

  void close(EditorBuffer buffer) {
    _inlayTimers.remove(buffer.file.path)?.cancel();
    _foldTimers.remove(buffer.file.path)?.cancel();
    final index = openBuffers.indexOf(buffer);
    final removed = _buffers.remove(buffer.file.path);
    if (removed == null) return;
    _unindexBuffer(buffer);
    if (_visiblePushed &&
        _visiblePathsSignal.peek().contains(buffer.file.path)) {
      setVisiblePaths(
        _visiblePathsSignal.peek().toSet()..remove(buffer.file.path),
      );
    }
    _serviceFor(buffer.file.language)?.closeDocument(buffer.file.path);
    // Release the Tree-sitter single-entry caches: with this
    // buffer gone they may pin its text/bytes/nodes globally
    // until another buffer overwrites them. Unconditional (each
    // cache holds one entry); other buffers just re-parse once.
    if (_syntaxHighlighter case TreeSitterSyntaxHighlighter ts) {
      ts.evictCache();
    }
    TreeSitterNavigator.evictSharedCaches();
    removed.dispose();
    if (_activePathSignal.peek() == buffer.file.path) {
      final remaining = openBuffers;
      _setActivePath(
        remaining.isEmpty
            ? null
            : remaining[index.clamp(0, remaining.length - 1)].file.path,
      );
    }
  }

  /// Re-discovers workspace files and notifies listeners.
  Future<void> refreshFiles() async {
    final discovered = await _repository.discover(
      root,
      includeHidden: includeHidden,
    );
    final discoveredPaths = {for (final f in discovered) f.path};
    files = [
      ...discovered,
      // Keep entries for open buffers discovery no longer returns
      // (e.g. externally opened unsupported files).
      for (final buffer in _buffers.values)
        if (!discoveredPaths.contains(buffer.file.path)) buffer.file,
    ];
    if (!_disposed) {
      _events.add(const EditorWorkspaceEvent(filesChanged: true));
    }
  }

  String _resolveWithinRoot(String relativePath) {
    final canonicalRoot = p.canonicalize(root);
    final target = p.canonicalize(p.join(canonicalRoot, relativePath));
    if (!p.isWithin(canonicalRoot, target)) {
      throw ArgumentError('Path escapes the workspace: $relativePath');
    }
    return target;
  }

  /// Creates an empty file at [relativePath] (creating parent
  /// directories), refreshes discovery, and returns its entry.
  Future<EditorFileEntry> createFile(String relativePath) async {
    final target = _resolveWithinRoot(relativePath);
    final file = File(target);
    if (await file.exists()) {
      throw StateError('File already exists: $relativePath');
    }
    await file.parent.create(recursive: true);
    await file.writeAsString('');
    await refreshFiles();
    return _repository.entryForPath(target, root: root);
  }

  /// Renames [buffer]'s file to [newRelativePath] on disk, updates
  /// the buffer identity in place, and refreshes discovery.
  Future<EditorFileEntry> renameFile(
    EditorBuffer buffer,
    String newRelativePath,
  ) async {
    final target = _resolveWithinRoot(newRelativePath);
    final oldPath = buffer.file.path;
    final oldLanguage = buffer.file.language;
    if (target == oldPath) {
      throw StateError('New path is the same as the current path.');
    }
    if (await File(target).exists()) {
      throw StateError('File already exists: $newRelativePath');
    }
    await File(target).parent.create(recursive: true);
    await File(oldPath).rename(target);
    final entry = _repository.entryForPath(target, root: root);
    _buffers.remove(oldPath);
    _unindexBuffer(buffer);
    buffer.file = entry;
    _buffers[entry.path] = buffer;
    _indexBuffer(buffer);
    _movePathTimers(oldPath, entry.path);
    _replaceVisiblePath(oldPath, entry.path);
    if (_activePathSignal.peek() == oldPath) _setActivePath(entry.path);
    _serviceFor(oldLanguage)?.closeDocument(oldPath);
    if (buffer.canSyncLanguageDocument) {
      _serviceFor(entry.language)?.openDocument(
        path: entry.path,
        languageId: entry.language,
        text: buffer.controller.text,
      );
    }
    await refreshFiles();
    return entry;
  }

  /// Saves [buffer] under a new [relativePath] inside the
  /// workspace (creating parent directories), repointing the
  /// buffer at the new file. The previous file is left untouched.
  Future<EditorFileEntry> saveAs(
    EditorBuffer buffer,
    String relativePath,
  ) async {
    final target = _resolveWithinRoot(relativePath);
    final oldPath = buffer.file.path;
    final oldLanguage = buffer.file.language;
    if (target == oldPath) {
      await save(buffer);
      return buffer.file;
    }
    if (_buffers.containsKey(target)) {
      throw StateError('File already open: $relativePath');
    }
    await File(target).parent.create(recursive: true);
    final entry = _repository.entryForPath(target, root: root);
    await _repository.writeDocument(
      entry,
      buffer.controller.document.copy(),
    );
    _buffers.remove(oldPath);
    _unindexBuffer(buffer);
    buffer.file = entry;
    _buffers[entry.path] = buffer;
    _indexBuffer(buffer);
    _movePathTimers(oldPath, entry.path);
    _replaceVisiblePath(oldPath, entry.path);
    if (_activePathSignal.peek() == oldPath) _setActivePath(entry.path);
    buffer.markSaved();
    _serviceFor(oldLanguage)?.closeDocument(oldPath);
    if (buffer.canSyncLanguageDocument) {
      _serviceFor(entry.language)?.openDocument(
        path: entry.path,
        languageId: entry.language,
        text: buffer.controller.text,
      );
    }
    await refreshFiles();
    return entry;
  }

  /// Saves every open buffer.
  Future<void> saveAll() async {
    for (final buffer in openBuffers) {
      await save(buffer);
    }
  }

  /// Deletes [file] from disk, closing its buffer if open.
  Future<void> deleteFile(EditorFileEntry file) async {
    await File(file.path).delete();
    final buffer = _buffers[file.path];
    if (buffer != null) {
      close(buffer);
    }
    await refreshFiles();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _shownEffect();
    _activePathSignal.dispose();
    _visiblePathsSignal.dispose();
    _buffersByUri.clear();
    _buffersByCanonicalPath.clear();
    for (final timer in _inlayTimers.values) {
      timer.cancel();
    }
    _inlayTimers.clear();
    for (final timer in _foldTimers.values) {
      timer.cancel();
    }
    _foldTimers.clear();
    for (final buffer in _buffers.values) {
      buffer.dispose();
    }
    _buffers.clear();
    for (final subscription in _languageSubscriptions) {
      unawaited(subscription.cancel());
    }
    _languageSubscriptions.clear();
    for (final service in _allLanguageServices) {
      unawaited(service.dispose());
    }
    unawaited(_events.close());
  }
}
