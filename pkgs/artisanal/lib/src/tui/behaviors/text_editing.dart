/// Headless text-editing mechanics as a reusable behavior.
///
/// {@category TUI}
library;

import 'package:ultraviolet/unicode.dart' as uni;

import '../editor_core/text_edit_ops.dart' as edit_ops;
import '../editor_core/text_navigation.dart' as nav;
import '../key.dart';
import '../msg.dart';
import 'behavior.dart';

/// Proposal emitted when [TextEditingBehavior] changes the edited text.
///
/// Carries the complete proposed editing state (text plus grapheme-indexed
/// cursor and selection) so a host can commit the value and selection
/// together. Cursor or selection-only moves do not emit this message: they
/// are transient mechanics, observable through the behavior getters after a
/// [Handled] dispatch, while the host decides whether to commit them.
///
/// {@category TUI}
final class TextChangedMsg extends Msg {
  /// Creates a text change proposal.
  const TextChangedMsg({
    required this.text,
    required this.cursor,
    this.selectionBase,
    this.selectionExtent,
  });

  /// Full proposed text.
  final String text;

  /// Cursor position as a grapheme index.
  final int cursor;

  /// Selection anchor as a grapheme index, or `null` when collapsed.
  final int? selectionBase;

  /// Selection focus/extent as a grapheme index, or `null` when collapsed.
  final int? selectionExtent;

  @override
  String toString() =>
      'TextChangedMsg(text: $text, cursor: $cursor, '
      'selectionBase: $selectionBase, selectionExtent: $selectionExtent)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TextChangedMsg &&
          text == other.text &&
          cursor == other.cursor &&
          selectionBase == other.selectionBase &&
          selectionExtent == other.selectionExtent;

  @override
  int get hashCode => Object.hash(text, cursor, selectionBase, selectionExtent);
}

/// Proposal emitted when Enter submits in single-line mode.
///
/// The host owns submit behavior (validation, clearing, navigation); the
/// behavior only reports that Enter was pressed while the editing buffer
/// should not receive a newline.
///
/// {@category TUI}
final class TextSubmittedMsg extends Msg {
  /// Creates a submit proposal for [text].
  const TextSubmittedMsg({required this.text});

  /// Text at submission time.
  final String text;

  @override
  String toString() => 'TextSubmittedMsg(text: $text)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is TextSubmittedMsg && text == other.text;

  @override
  int get hashCode => text.hashCode;
}

/// Headless single/multi-line editing mechanics.
///
/// The behavior owns the transient editing buffer, grapheme-indexed cursor,
/// selection range, and preferred column for logical-line moves. The host owns
/// the committed value and submit policy side effects: text edits are proposed
/// through `Emit(TextChangedMsg)`, and single-line Enter proposes
/// `Emit(TextSubmittedMsg)`.
///
/// State ownership boundary: the behavior keeps its own grapheme list and
/// indices instead of a `TextDocument`. Hosts that use the editor core
/// (`TextInputModel`, scroll views, editor commands) own document storage,
/// undo history, wrapping, and rendering; they convert at the boundary with
/// [setGraphemes] / [setSelection] and read [graphemes] back. The pure grapheme
/// helpers from `editor_core` are reused here without pulling document
/// ownership into the behavior.
///
/// Key bindings mirror `TextInputKeyMap` conventions:
/// - printable input inserts grapheme clusters;
/// - `backspace`/`Delete` (and `ctrl+h`/`ctrl+d`) delete graphemes, replacing
///   an active selection;
/// - arrows and `ctrl+f`/`ctrl+b` move by grapheme; `Home`/`End` (and
///   `ctrl+e`) move to logical line boundaries; `ctrl+Home`/`ctrl+End` move to
///   document boundaries;
/// - `alt+left`/`ctrl+left`/`alt+b` and `alt+right`/`ctrl+right`/`alt+f` move
///   by word; `alt+backspace`/`ctrl+w` and `alt+delete`/`alt+d` delete words;
/// - `ctrl+k`/`ctrl+u` kill to logical line end/start;
/// - `shift` extends selection by grapheme, word, line, or document; `ctrl+a`
///   selects all;
/// - `Enter`/`shift+Enter` insert `\n` when [multiline] is true; otherwise
///   `Enter` emits [TextSubmittedMsg].
///
/// Up/down move by logical line with a sticky preferred column when
/// [multiline] is true; in single-line mode they bubble. Soft-wrapped visual
/// line movement, horizontal scroll, and suggestions remain host/editor
/// concerns (for example `TextInputModel` keeps its `TextView` visual-line
/// commands for wrapped input).
///
/// Word boundaries default to whitespace-delimited words to match
/// `TextInputModel`; pass [isWord] to adapt an editor-style word predicate.
///
/// {@category TUI}
final class TextEditingBehavior implements KeyHandling, DisposableBehavior {
  /// Creates a text-editing behavior.
  ///
  /// [text] is segmented into grapheme clusters and the cursor starts at the
  /// end. [multiline] selects newline insertion instead of submit on Enter and
  /// enables logical up/down movement. [isWord] classifies a grapheme as a
  /// word character; it defaults to [defaultIsWord].
  TextEditingBehavior({
    String text = '',
    bool multiline = false,
    bool Function(String grapheme)? isWord,
  }) {
    _multiline = multiline;
    _isWord = isWord ?? defaultIsWord;
    if (text.isNotEmpty) setText(text);
  }

  /// Default word predicate: any non-whitespace grapheme is a word character.
  ///
  /// This matches `TextInputModel`'s whitespace-delimited word motion and
  /// deletion (for example `foo.bar` is one word).
  static bool defaultIsWord(String grapheme) {
    if (grapheme.isEmpty) return false;
    final rune = grapheme.runes.first;
    return rune != 0x20 && rune != 0x09 && rune != 0x0A && rune != 0x0D;
  }

  List<String> _graphemes = <String>[];
  int _cursor = 0;
  int? _selectionBase;
  int? _selectionExtent;
  int? _preferredColumn;
  late bool _multiline;
  late bool Function(String grapheme) _isWord;
  bool _disposed = false;

  /// Current text.
  String get text => _graphemes.join();

  /// Current text as grapheme clusters (unmodifiable snapshot).
  List<String> get graphemes => List<String>.unmodifiable(_graphemes);

  /// Number of grapheme clusters in the buffer.
  int get length => _graphemes.length;

  /// Cursor position as a grapheme index.
  int get cursor => _cursor;

  /// Selection anchor as a grapheme index, or `null` when collapsed.
  int? get selectionBase => _selectionBase;

  /// Selection focus/extent as a grapheme index, or `null` when collapsed.
  int? get selectionExtent => _selectionExtent;

  /// Whether a non-empty selection exists.
  bool get hasSelection =>
      _selectionBase != null &&
      _selectionExtent != null &&
      _selectionBase != _selectionExtent;

  /// Normalized selection range, or `null` when collapsed.
  ({int start, int end})? get selectionRange {
    if (!hasSelection) return null;
    final base = _selectionBase!;
    final extent = _selectionExtent!;
    return base <= extent
        ? (start: base, end: extent)
        : (start: extent, end: base);
  }

  /// Selected text, or an empty string when collapsed.
  String get selectedText {
    final range = selectionRange;
    if (range == null) return '';
    return _graphemes.sublist(range.start, range.end).join();
  }

  /// Whether Enter inserts newlines and up/down move by logical line.
  bool get multiline => _multiline;

  /// Current word-grapheme predicate.
  bool Function(String grapheme) get isWord => _isWord;

  /// Whether this behavior has been disposed.
  bool get isDisposed => _disposed;

  /// Replaces host-synchronized text state without emitting proposals.
  ///
  /// [cursor] defaults to the end of [text], or to [selectionExtent] when a
  /// selection is supplied. Selection offsets are grapheme indices.
  void setText(
    String text, {
    int? cursor,
    int? selectionBase,
    int? selectionExtent,
  }) {
    if (_disposed) return;
    final graphemes = uni.graphemes(text).toList(growable: false);
    setGraphemes(
      graphemes,
      cursor:
          cursor ??
          (selectionExtent != null
              ? selectionExtent.clamp(0, graphemes.length)
              : graphemes.length),
      selectionBase: selectionBase,
      selectionExtent: selectionExtent,
    );
  }

  /// Replaces host-synchronized grapheme state without emitting proposals.
  ///
  /// Hosts that already maintain grapheme clusters (such as
  /// `TextInputModel`) pass them directly to avoid re-segmenting the full
  /// text. [selectionBase] and [selectionExtent] must both be supplied or both
  /// omitted; a collapsed selection is normalized to `null`.
  void setGraphemes(
    Iterable<String> graphemes, {
    required int cursor,
    int? selectionBase,
    int? selectionExtent,
  }) {
    if (_disposed) return;
    if ((selectionBase == null) != (selectionExtent == null)) {
      throw ArgumentError(
        'selectionBase and selectionExtent must both be provided or both null',
      );
    }
    final next = List<String>.of(graphemes, growable: true);
    final length = next.length;
    final nextCursor = cursor.clamp(0, length);
    int? nextBase;
    int? nextExtent;
    if (selectionBase != null) {
      final base = selectionBase.clamp(0, length);
      final extent = selectionExtent!.clamp(0, length);
      if (base != extent) {
        nextBase = base;
        nextExtent = extent;
      }
    }
    _graphemes = next;
    _cursor = nextCursor;
    _selectionBase = nextBase;
    _selectionExtent = nextExtent;
    _preferredColumn = null;
  }

  /// Updates cursor/selection from host state without changing text.
  ///
  /// [cursor] may differ from [selectionExtent] when a host preserves a
  /// distinct cursor while a selection remains active; selection offsets must
  /// both be supplied or both omitted.
  void setSelection({
    required int cursor,
    int? selectionBase,
    int? selectionExtent,
  }) {
    if (_disposed) return;
    if ((selectionBase == null) != (selectionExtent == null)) {
      throw ArgumentError(
        'selectionBase and selectionExtent must both be provided or both null',
      );
    }
    final length = _graphemes.length;
    final nextCursor = cursor.clamp(0, length);
    int? nextBase;
    int? nextExtent;
    if (selectionBase != null) {
      final base = selectionBase.clamp(0, length);
      final extent = selectionExtent!.clamp(0, length);
      if (base != extent) {
        nextBase = base;
        nextExtent = extent;
      }
    }
    if (nextCursor == _cursor &&
        nextBase == _selectionBase &&
        nextExtent == _selectionExtent) {
      return;
    }
    _cursor = nextCursor;
    _selectionBase = nextBase;
    _selectionExtent = nextExtent;
    _preferredColumn = null;
  }

  /// Clears the selection while keeping the cursor in place.
  void clearSelection() {
    if (_disposed) return;
    if (_selectionBase == null && _selectionExtent == null) return;
    _selectionBase = null;
    _selectionExtent = null;
    _preferredColumn = null;
  }

  /// Reconfigures options after construction.
  void updateOptions({
    bool? multiline,
    bool Function(String grapheme)? isWord,
  }) {
    if (_disposed) return;
    if (multiline != null) _multiline = multiline;
    if (isWord != null) _isWord = isWord;
  }

  @override
  DispatchResult onKey(KeyMsg msg, BehaviorContext context) {
    // This chord mapping is the headless default keymap, not a second host
    // keymap: behaviors sit below Bubbles components (TextInputModel imports
    // this file through runtime.dart), so importing TextInputKeyMap here would
    // invert layering and create an import cycle. TextInputModel keeps its
    // configurable TextInputKeyMap and calls these mechanics methods directly;
    // this switch only serves hosts that dispatch KeyMsg to the behavior.
    if (_disposed || !context.isFocused) return const Bubble();
    final key = msg.key;
    if (key.isRelease) return const Bubble();

    if (key.type == KeyType.enter) {
      if (key.ctrl || key.alt || key.meta || key.hyper || key.superKey) {
        return const Bubble();
      }
      if (_multiline) return insertText('\n', context);
      return _submit();
    }

    switch (key.type) {
      case KeyType.left:
        if (!_noPlatformModifiers(key)) return const Bubble();
        if (key.ctrl && key.alt) return const Bubble();
        if (key.ctrl || key.alt) {
          return moveWordLeft(
            context,
            extend: key.shift,
            clearSelection: !key.shift,
          );
        }
        return moveLeft(context, extend: key.shift, clearSelection: !key.shift);
      case KeyType.right:
        if (!_noPlatformModifiers(key)) return const Bubble();
        if (key.ctrl && key.alt) return const Bubble();
        if (key.ctrl || key.alt) {
          return moveWordRight(
            context,
            extend: key.shift,
            clearSelection: !key.shift,
          );
        }
        return moveRight(
          context,
          extend: key.shift,
          clearSelection: !key.shift,
        );
      case KeyType.up:
        if (!_noPlatformModifiers(key) || key.ctrl || key.alt) {
          return const Bubble();
        }
        return moveLineUp(
          context,
          extend: key.shift,
          clearSelection: !key.shift,
        );
      case KeyType.down:
        if (!_noPlatformModifiers(key) || key.ctrl || key.alt) {
          return const Bubble();
        }
        return moveLineDown(
          context,
          extend: key.shift,
          clearSelection: !key.shift,
        );
      case KeyType.home:
        if (!_noPlatformModifiers(key) || key.alt) return const Bubble();
        if (key.ctrl) {
          return moveDocumentStart(
            context,
            extend: key.shift,
            clearSelection: !key.shift,
          );
        }
        return moveLineStart(
          context,
          extend: key.shift,
          clearSelection: !key.shift,
        );
      case KeyType.end:
        if (!_noPlatformModifiers(key) || key.alt) return const Bubble();
        if (key.ctrl) {
          return moveDocumentEnd(
            context,
            extend: key.shift,
            clearSelection: !key.shift,
          );
        }
        return moveLineEnd(
          context,
          extend: key.shift,
          clearSelection: !key.shift,
        );
      case KeyType.backspace:
        if (!_noPlatformModifiers(key)) return const Bubble();
        if (key.alt && !key.ctrl && !key.shift) {
          return deleteWordBackward(context);
        }
        if (!key.alt && !key.ctrl && !key.shift) {
          return deleteBackward(context);
        }
        return const Bubble();
      case KeyType.delete:
        if (!_noPlatformModifiers(key)) return const Bubble();
        if (key.alt && !key.ctrl && !key.shift) {
          return deleteWordForward(context);
        }
        if (!key.alt && !key.ctrl && !key.shift) {
          return deleteForward(context);
        }
        return const Bubble();
      case KeyType.space:
        break;
      case KeyType.runes:
        break;
      default:
        return const Bubble();
    }

    if (_runeIs(key, 0x61, ctrl: true, alt: false)) {
      return selectAll(context);
    }
    if (_runeIs(key, 0x66, ctrl: true, alt: false)) {
      return moveRight(context, clearSelection: true);
    }
    if (_runeIs(key, 0x62, ctrl: true, alt: false)) {
      return moveLeft(context, clearSelection: true);
    }
    if (_runeIs(key, 0x65, ctrl: true, alt: false)) {
      return moveLineEnd(context, clearSelection: true);
    }
    if (_runeIs(key, 0x68, ctrl: true, alt: false)) {
      return deleteBackward(context);
    }
    if (_runeIs(key, 0x64, ctrl: true, alt: false)) {
      return deleteForward(context);
    }
    if (_runeIs(key, 0x77, ctrl: true, alt: false)) {
      return deleteWordBackward(context);
    }
    if (_runeIs(key, 0x6b, ctrl: true, alt: false)) {
      return deleteToLineEnd(context);
    }
    if (_runeIs(key, 0x75, ctrl: true, alt: false)) {
      return deleteToLineStart(context);
    }
    if (_runeIs(key, 0x62, ctrl: false, alt: true)) {
      return moveWordLeft(context, clearSelection: true);
    }
    if (_runeIs(key, 0x66, ctrl: false, alt: true)) {
      return moveWordRight(context, clearSelection: true);
    }
    if (_runeIs(key, 0x64, ctrl: false, alt: true)) {
      return deleteWordForward(context);
    }

    final printable = _printableText(key);
    if (printable != null) return insertText(printable, context);
    return const Bubble();
  }

  /// Inserts [text] at the cursor, replacing an active selection.
  DispatchResult insertText(String text, BehaviorContext context) {
    if (_disposed || !context.isFocused) return const Bubble();
    if (text.isEmpty) return const Handled();
    final graphemes = uni.graphemes(text).toList(growable: false);
    return insertGraphemes(graphemes, context);
  }

  /// Inserts grapheme clusters at the cursor, replacing an active selection.
  DispatchResult insertGraphemes(
    List<String> graphemes,
    BehaviorContext context,
  ) {
    if (_disposed || !context.isFocused) return const Bubble();
    if (graphemes.isEmpty) return const Handled();
    final range = selectionRange;
    final start = range?.start ?? _cursor;
    final end = range?.end ?? _cursor;
    final result = edit_ops.replaceRange(
      _graphemes,
      start: start,
      end: end,
      replacement: graphemes,
    );
    _graphemes = List<String>.of(result.graphemes, growable: true);
    _cursor = result.cursorOffset.clamp(0, _graphemes.length);
    _selectionBase = null;
    _selectionExtent = null;
    _preferredColumn = null;
    context.requestRebuild();
    return Handled(effects: <BehaviorEffect>[Emit(_changedMessage())]);
  }

  /// Deletes the active selection, if any.
  DispatchResult deleteSelection(BehaviorContext context) {
    if (_disposed || !context.isFocused) return const Bubble();
    if (!hasSelection) return const Handled();
    _deleteSelectionInternal();
    context.requestRebuild();
    return Handled(effects: <BehaviorEffect>[Emit(_changedMessage())]);
  }

  /// Deletes one grapheme backward, replacing an active selection.
  ///
  /// When [deleteSelection] is false, an active selection is collapsed instead
  /// of deleted and the grapheme before the cursor is deleted.
  DispatchResult deleteBackward(
    BehaviorContext context, {
    bool deleteSelection = true,
  }) {
    if (_disposed || !context.isFocused) return const Bubble();
    if (hasSelection) {
      if (deleteSelection) {
        _deleteSelectionInternal();
        context.requestRebuild();
        return Handled(effects: <BehaviorEffect>[Emit(_changedMessage())]);
      }
      _selectionBase = null;
      _selectionExtent = null;
      _preferredColumn = null;
      if (_cursor > 0) {
        _removeRangeInternal(_cursor - 1, _cursor);
        context.requestRebuild();
        return Handled(effects: <BehaviorEffect>[Emit(_changedMessage())]);
      }
      context.requestRebuild();
      return const Handled();
    }
    if (_cursor <= 0) return const Handled();
    _removeRangeInternal(_cursor - 1, _cursor);
    context.requestRebuild();
    return Handled(effects: <BehaviorEffect>[Emit(_changedMessage())]);
  }

  /// Deletes one grapheme forward, replacing an active selection.
  DispatchResult deleteForward(
    BehaviorContext context, {
    bool deleteSelection = true,
  }) {
    if (_disposed || !context.isFocused) return const Bubble();
    if (hasSelection) {
      if (deleteSelection) {
        _deleteSelectionInternal();
        context.requestRebuild();
        return Handled(effects: <BehaviorEffect>[Emit(_changedMessage())]);
      }
      _selectionBase = null;
      _selectionExtent = null;
      _preferredColumn = null;
      if (_cursor < _graphemes.length) {
        _removeRangeInternal(_cursor, _cursor + 1);
        context.requestRebuild();
        return Handled(effects: <BehaviorEffect>[Emit(_changedMessage())]);
      }
      context.requestRebuild();
      return const Handled();
    }
    if (_cursor >= _graphemes.length) return const Handled();
    _removeRangeInternal(_cursor, _cursor + 1);
    context.requestRebuild();
    return Handled(effects: <BehaviorEffect>[Emit(_changedMessage())]);
  }

  /// Deletes the word before the cursor, or the active selection.
  DispatchResult deleteWordBackward(BehaviorContext context) {
    if (_disposed || !context.isFocused) return const Bubble();
    if (hasSelection) {
      _deleteSelectionInternal();
      context.requestRebuild();
      return Handled(effects: <BehaviorEffect>[Emit(_changedMessage())]);
    }
    if (_cursor <= 0) return const Handled();
    final range = nav.deleteWordBackwardRange(
      _graphemes,
      _cursor,
      isWord: _isWord,
    );
    if (range.start >= range.end) return const Handled();
    _removeRangeInternal(range.start, range.end, cursorOffset: range.start);
    context.requestRebuild();
    return Handled(effects: <BehaviorEffect>[Emit(_changedMessage())]);
  }

  /// Deletes the word after the cursor, or the active selection.
  DispatchResult deleteWordForward(BehaviorContext context) {
    if (_disposed || !context.isFocused) return const Bubble();
    if (hasSelection) {
      _deleteSelectionInternal();
      context.requestRebuild();
      return Handled(effects: <BehaviorEffect>[Emit(_changedMessage())]);
    }
    if (_cursor >= _graphemes.length) return const Handled();
    final range = nav.deleteWordForwardRange(
      _graphemes,
      _cursor,
      isWord: _isWord,
    );
    if (range.start >= range.end) return const Handled();
    _removeRangeInternal(range.start, range.end, cursorOffset: _cursor);
    context.requestRebuild();
    return Handled(effects: <BehaviorEffect>[Emit(_changedMessage())]);
  }

  /// Kills from the cursor to the start of the logical line.
  ///
  /// An active selection is collapsed rather than deleted, matching the
  /// editor-core line-kill commands and `TextInputModel`'s historical Ctrl+U
  /// selection clearing.
  DispatchResult deleteToLineStart(BehaviorContext context) {
    if (_disposed || !context.isFocused) return const Bubble();
    final hadSelection = _selectionBase != null || _selectionExtent != null;
    final lineStart = _lineStartAt(_cursor).clamp(0, _graphemes.length);
    final start = lineStart;
    final end = _cursor;
    var textChanged = false;
    if (start < end) {
      textChanged = _removeRangeInternal(start, end, cursorOffset: start);
    } else {
      _selectionBase = null;
      _selectionExtent = null;
      _preferredColumn = null;
    }
    if (textChanged) context.requestRebuild();
    if (textChanged) {
      return Handled(effects: <BehaviorEffect>[Emit(_changedMessage())]);
    }
    if (hadSelection) {
      context.requestRebuild();
      return const Handled();
    }
    return const Handled();
  }

  /// Kills from the cursor to the end of the logical line.
  DispatchResult deleteToLineEnd(BehaviorContext context) {
    if (_disposed || !context.isFocused) return const Bubble();
    final hadSelection = _selectionBase != null || _selectionExtent != null;
    final start = _cursor;
    final end = _lineEndAt(_cursor).clamp(0, _graphemes.length);
    var textChanged = false;
    if (start < end) {
      textChanged = _removeRangeInternal(start, end, cursorOffset: start);
    } else {
      _selectionBase = null;
      _selectionExtent = null;
      _preferredColumn = null;
    }
    if (textChanged) context.requestRebuild();
    if (textChanged) {
      return Handled(effects: <BehaviorEffect>[Emit(_changedMessage())]);
    }
    if (hadSelection) {
      context.requestRebuild();
      return const Handled();
    }
    return const Handled();
  }

  /// Moves the cursor one grapheme left.
  DispatchResult moveLeft(
    BehaviorContext context, {
    bool extend = false,
    bool clearSelection = true,
  }) {
    return _moveBy(
      context,
      _cursor - 1,
      extend: extend,
      clearSelection: clearSelection,
    );
  }

  /// Moves the cursor one grapheme right.
  DispatchResult moveRight(
    BehaviorContext context, {
    bool extend = false,
    bool clearSelection = true,
  }) {
    return _moveBy(
      context,
      _cursor + 1,
      extend: extend,
      clearSelection: clearSelection,
    );
  }

  /// Moves the cursor one word left.
  DispatchResult moveWordLeft(
    BehaviorContext context, {
    bool extend = false,
    bool clearSelection = true,
  }) {
    final target = nav.moveWordBackward(_graphemes, _cursor, isWord: _isWord);
    return _moveBy(
      context,
      target,
      extend: extend,
      clearSelection: clearSelection,
    );
  }

  /// Moves the cursor one word right.
  DispatchResult moveWordRight(
    BehaviorContext context, {
    bool extend = false,
    bool clearSelection = true,
  }) {
    final target = nav.moveWordForward(_graphemes, _cursor, isWord: _isWord);
    return _moveBy(
      context,
      target,
      extend: extend,
      clearSelection: clearSelection,
    );
  }

  /// Moves the cursor to the start of the logical line.
  DispatchResult moveLineStart(
    BehaviorContext context, {
    bool extend = false,
    bool clearSelection = true,
  }) {
    return _moveBy(
      context,
      _lineStartAt(_cursor),
      extend: extend,
      clearSelection: clearSelection,
    );
  }

  /// Moves the cursor to the end of the logical line.
  DispatchResult moveLineEnd(
    BehaviorContext context, {
    bool extend = false,
    bool clearSelection = true,
  }) {
    return _moveBy(
      context,
      _lineEndAt(_cursor),
      extend: extend,
      clearSelection: clearSelection,
    );
  }

  /// Moves the cursor to the document start.
  DispatchResult moveDocumentStart(
    BehaviorContext context, {
    bool extend = false,
    bool clearSelection = true,
  }) {
    return _moveBy(context, 0, extend: extend, clearSelection: clearSelection);
  }

  /// Moves the cursor to the document end.
  DispatchResult moveDocumentEnd(
    BehaviorContext context, {
    bool extend = false,
    bool clearSelection = true,
  }) {
    return _moveBy(
      context,
      _graphemes.length,
      extend: extend,
      clearSelection: clearSelection,
    );
  }

  /// Moves the cursor up one logical line, preserving preferred column.
  ///
  /// Bubbles in single-line mode so hosts can use up/down for suggestions or
  /// history. Visual wrapping stays the host/editor concern.
  DispatchResult moveLineUp(
    BehaviorContext context, {
    bool extend = false,
    bool clearSelection = true,
  }) {
    if (!_multiline) return const Bubble();
    return _moveVertical(
      context,
      -1,
      extend: extend,
      clearSelection: clearSelection,
    );
  }

  /// Moves the cursor down one logical line, preserving preferred column.
  ///
  /// Bubbles in single-line mode so hosts can use up/down for suggestions or
  /// history. Visual wrapping stays the host/editor concern.
  DispatchResult moveLineDown(
    BehaviorContext context, {
    bool extend = false,
    bool clearSelection = true,
  }) {
    if (!_multiline) return const Bubble();
    return _moveVertical(
      context,
      1,
      extend: extend,
      clearSelection: clearSelection,
    );
  }

  /// Selects the entire buffer.
  DispatchResult selectAll(BehaviorContext context) {
    if (_disposed || !context.isFocused) return const Bubble();
    final length = _graphemes.length;
    final int? nextBase = length == 0 ? null : 0;
    final int? nextExtent = length == 0 ? null : length;
    final changed =
        _cursor != length ||
        _selectionBase != nextBase ||
        _selectionExtent != nextExtent;
    _cursor = length;
    _selectionBase = nextBase;
    _selectionExtent = nextExtent;
    _preferredColumn = null;
    if (changed) context.requestRebuild();
    return const Handled();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _selectionBase = null;
    _selectionExtent = null;
    _preferredColumn = null;
  }

  DispatchResult _submit() {
    return Handled(
      effects: <BehaviorEffect>[Emit(TextSubmittedMsg(text: text))],
    );
  }

  DispatchResult _moveBy(
    BehaviorContext context,
    int target, {
    required bool extend,
    required bool clearSelection,
  }) {
    if (_disposed || !context.isFocused) return const Bubble();
    _preferredColumn = null;
    final changed = _moveToOffset(
      target,
      extendSelection: extend,
      clearSelection: clearSelection,
    );
    if (changed) context.requestRebuild();
    return const Handled();
  }

  DispatchResult _moveVertical(
    BehaviorContext context,
    int direction, {
    required bool extend,
    required bool clearSelection,
  }) {
    if (_disposed || !context.isFocused) return const Bubble();
    final length = _graphemes.length;
    final lineStart = _lineStartAt(_cursor);
    final lineEnd = _lineEndAt(lineStart);
    final preferred =
        _preferredColumn ?? (_cursor - lineStart).clamp(0, lineEnd - lineStart);
    int target;
    if (direction < 0) {
      if (lineStart == 0) return const Handled();
      final previousEnd = lineStart - 1;
      final previousStart = _lineStartAt(previousEnd);
      final column = preferred.clamp(0, previousEnd - previousStart);
      target = previousStart + column;
    } else {
      if (lineEnd >= length) return const Handled();
      final nextStart = lineEnd + 1;
      final nextEnd = _lineEndAt(nextStart);
      final column = preferred.clamp(0, nextEnd - nextStart);
      target = nextStart + column;
    }
    _preferredColumn = preferred;
    final changed = _moveToOffset(
      target,
      extendSelection: extend,
      clearSelection: clearSelection,
    );
    if (changed) context.requestRebuild();
    return const Handled();
  }

  bool _moveToOffset(
    int target, {
    required bool extendSelection,
    required bool clearSelection,
  }) {
    final length = _graphemes.length;
    final clampedTarget = target.clamp(0, length);
    if (!extendSelection) {
      final int? nextBase = clearSelection ? null : _selectionBase;
      final int? nextExtent = clearSelection ? null : _selectionExtent;
      final changed =
          clampedTarget != _cursor ||
          nextBase != _selectionBase ||
          nextExtent != _selectionExtent;
      _cursor = clampedTarget;
      _selectionBase = nextBase;
      _selectionExtent = nextExtent;
      _normalizeSelection();
      return changed;
    }
    final anchor = _selectionBase ?? _cursor;
    if (anchor == clampedTarget) {
      final changed =
          _cursor != clampedTarget ||
          _selectionBase != null ||
          _selectionExtent != null;
      _cursor = clampedTarget;
      _selectionBase = null;
      _selectionExtent = null;
      return changed;
    }
    final changed =
        _cursor != clampedTarget ||
        _selectionBase != anchor ||
        _selectionExtent != clampedTarget;
    _cursor = clampedTarget;
    _selectionBase = anchor;
    _selectionExtent = clampedTarget;
    return changed;
  }

  void _normalizeSelection() {
    if (_selectionBase == null || _selectionExtent == null) {
      _selectionBase = null;
      _selectionExtent = null;
      return;
    }
    if (_selectionBase == _selectionExtent) {
      _selectionBase = null;
      _selectionExtent = null;
    }
  }

  bool _deleteSelectionInternal() {
    final range = selectionRange;
    if (range == null) return false;
    final removed = _removeRangeInternal(
      range.start,
      range.end,
      cursorOffset: range.start,
    );
    return removed;
  }

  bool _removeRangeInternal(int start, int end, {int? cursorOffset}) {
    final length = _graphemes.length;
    final normalizedStart = start.clamp(0, length);
    final normalizedEnd = end.clamp(normalizedStart, length);
    if (normalizedStart == normalizedEnd) {
      _selectionBase = null;
      _selectionExtent = null;
      _preferredColumn = null;
      return false;
    }
    final result = edit_ops.removeRange(
      _graphemes,
      start: normalizedStart,
      end: normalizedEnd,
      cursorOffset: cursorOffset ?? normalizedStart,
    );
    _graphemes = List<String>.of(result.graphemes, growable: true);
    _cursor = result.cursorOffset.clamp(0, _graphemes.length);
    _selectionBase = null;
    _selectionExtent = null;
    _preferredColumn = null;
    return true;
  }

  TextChangedMsg _changedMessage() {
    return TextChangedMsg(
      text: text,
      cursor: _cursor,
      selectionBase: hasSelection ? _selectionBase : null,
      selectionExtent: hasSelection ? _selectionExtent : null,
    );
  }

  int _lineStartAt(int offset) {
    var index = offset.clamp(0, _graphemes.length);
    while (index > 0 && _graphemes[index - 1] != '\n') {
      index--;
    }
    return index;
  }

  int _lineEndAt(int offset) {
    var index = offset.clamp(0, _graphemes.length);
    while (index < _graphemes.length && _graphemes[index] != '\n') {
      index++;
    }
    return index;
  }

  bool _noPlatformModifiers(Key key) =>
      !key.meta && !key.hyper && !key.superKey;

  bool _runeIs(
    Key key,
    int lowerRune, {
    required bool ctrl,
    required bool alt,
  }) {
    if (!_noPlatformModifiers(key)) return false;
    if (key.type != KeyType.runes || key.runes.length != 1) return false;
    if (key.ctrl != ctrl || key.alt != alt || key.shift) return false;
    var rune = key.runes.first;
    if (rune >= 0x41 && rune <= 0x5A) rune += 0x20;
    return rune == lowerRune;
  }

  String? _printableText(Key key) {
    if (key.ctrl || key.alt || key.meta || key.hyper || key.superKey) {
      return null;
    }
    if (key.type == KeyType.space) return ' ';
    if (key.type != KeyType.runes || key.runes.isEmpty) return null;
    final printable = <int>[];
    for (final rune in key.runes) {
      if (rune >= 0x20 && rune != 0x7f) printable.add(rune);
    }
    if (printable.isEmpty) return null;
    return String.fromCharCodes(printable);
  }
}
