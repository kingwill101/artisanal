library;

import 'package:artisanal/runtime.dart' show Cmd, Msg, View;
import 'package:artisanal/style.dart' show Style;
import 'package:listen/listen.dart' show ChangeNotifier, ValueListenable;

import '../theme/theme.dart' show Theme;

import 'package:artisanal/text_editing.dart'
    show
        TextCommandResult,
        TextAreaCursorStyle,
        TextCursorCommandResult,
        TextLineCommandResult,
        TextAreaModel,
        TextAreaStyleState,
        TextAreaStyles,
        TextDocument,
        TextDocumentChange,
        TextInputCursorStyle,
        TextInputModel,
        TextInputStyleState,
        TextInputStyles,
        CursorModel,
        CursorMode,
        TextDecorationRange,
        TextDiagnosticRange,
        TextPositionDiagnosticRange,
        TextLineDecoration,
        TextSelectionSet,
        InlineHint,
        textInlayHintDecorationKey,
        textActiveLineDecorationKey,
        textActiveLineNumberDecorationKey,
        textDefaultDecorationLayerPriority,
        textDefaultLineDecorationLayerPriority,
        textDiagnosticErrorDecorationKey,
        textDiagnosticErrorLineDecorationKey,
        textDiagnosticErrorLineNumberDecorationKey,
        textDiagnosticHintDecorationKey,
        textDiagnosticHintLineDecorationKey,
        textDiagnosticHintLineNumberDecorationKey,
        textDiagnosticInfoDecorationKey,
        textDiagnosticInfoLineDecorationKey,
        textDiagnosticInfoLineNumberDecorationKey,
        textDiagnosticWarningDecorationKey,
        textDiagnosticWarningLineDecorationKey,
        textDiagnosticWarningLineNumberDecorationKey,
        textSearchActiveMatchDecorationKey,
        textSearchMatchDecorationKey;
import 'package:artisanal/uv.dart' show CursorShape;

import 'text_editing_models.dart';

/// Controls the state of a [TextField].
///
/// Whenever the user modifies a text field with an associated
/// [TextEditingController], the text field updates [model] and the controller
/// notifies its listeners.
/// Makes [ChangeNotifier.notifyListeners] a no-op after disposal.
///
/// Retained widget elements can legitimately update (for example
/// `CodeEditor.didUpdateWidget` clearing the old controller's
/// decoration layer) in the same frame their owner disposed the
/// controller — e.g. closing the active buffer disposes it before
/// the pane reconciles to the next buffer. Notifying a disposed
/// notifier asserts in package:listen, so post-dispose notifies
/// are dropped instead of crashing the build.
mixin _DisposeSafeNotifier on ChangeNotifier {
  bool _notifierDisposed = false;

  @override
  void dispose() {
    _notifierDisposed = true;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (_notifierDisposed) return;
    super.notifyListeners();
  }
}

class TextEditingController extends ChangeNotifier
    with _DisposeSafeNotifier
    implements ValueListenable<TextEditingValue> {
  TextEditingController({String? text, TextInputModel? model})
    : _model =
          model ??
          TextInputModel(cursor: CursorModel(mode: CursorMode.static)) {
    if (text != null) {
      _model.value = text;
    }
  }

  TextInputModel _model;

  /// The current [TextInputModel] managed by this controller.
  TextInputModel get model => _model;

  /// Sets the model and notifies listeners.
  set model(TextInputModel next) {
    if (identical(_model, next)) return;
    _model = next;
    notifyListeners();
  }

  /// The current text being edited.
  String get text => _model.value;

  /// Sets the text and notifies listeners.
  set text(String value) {
    if (_model.value == value) return;
    _model.setText(value);
    notifyListeners();
  }

  /// The current selection.
  TextSelection get selection => TextSelection(
    baseOffset: _model.selectionStart ?? _model.position,
    extentOffset: _model.selectionEnd ?? _model.position,
  );

  /// Sets the selection and notifies listeners.
  set selection(TextSelection value) {
    if (selection == value) return;
    if (value.isCollapsed) {
      _model.selectionStart = null;
      _model.selectionEnd = null;
    } else {
      _model.selectionStart = value.baseOffset;
      _model.selectionEnd = value.extentOffset;
    }
    _model.position = value.extentOffset;
    notifyListeners();
  }

  @override
  TextEditingValue get value =>
      TextEditingValue(text: text, selection: selection);

  /// Sets the value and notifies listeners.
  set value(TextEditingValue newValue) {
    if (value == newValue) return;
    _model.setTextState(
      text: newValue.text,
      selectionBase: newValue.selection.baseOffset,
      selectionExtent: newValue.selection.extentOffset,
    );
    notifyListeners();
  }

  /// Updates the model using the provided [msg].
  ///
  /// Returns the [Cmd] produced by the model update.
  Cmd? update(Msg msg) {
    final (next, cmd) = _model.update(msg);
    if (!identical(next, _model)) {
      _model = next;
      notifyListeners();
    }
    return cmd;
  }

  /// Clears the text.
  void clear() {
    value = TextEditingValue.empty;
  }

  /// Selects all text.
  void selectAll() {
    _model.selectAll();
    notifyListeners();
  }

  /// Starts a fresh undo step for the next edit.
  void pushHistoryBoundary() {
    _model.pushHistoryBoundary();
  }

  /// Inserts [text] at the cursor, optionally replacing the selection.
  void insertText(
    String text, {
    bool replaceSelection = true,
    bool coalesce = false,
  }) {
    _model.insertText(
      text,
      replaceSelection: replaceSelection,
      coalesce: coalesce,
    );
    notifyListeners();
  }

  /// Replaces the current selection, or inserts at the cursor if collapsed.
  void replaceSelection(String text) {
    _model.replaceSelection(text);
    notifyListeners();
  }

  /// Deletes the current selection.
  bool deleteSelection() {
    final changed = _model.deleteSelection();
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Deletes backward from the cursor or removes the current selection.
  bool deleteBackward({bool word = false, bool coalesce = false}) {
    final changed = _model.deleteBackward(word: word, coalesce: coalesce);
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Deletes forward from the cursor or removes the current selection.
  bool deleteForward({bool word = false, bool coalesce = false}) {
    final changed = _model.deleteForward(word: word, coalesce: coalesce);
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Whether there is an edit available to undo.
  bool get canUndo => _model.canUndo;

  /// Whether there is an undone edit available to redo.
  bool get canRedo => _model.canRedo;

  /// Restores the previous edit state and notifies listeners.
  bool undo() {
    final changed = _model.undo();
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Reapplies the most recently undone edit state and notifies listeners.
  bool redo() {
    final changed = _model.redo();
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Clears all undo and redo history.
  void clearHistory() {
    _model.clearHistory();
  }
}

String modelViewString(Object view) {
  if (view is String) return view;
  if (view is View) return view.content;
  return view.toString();
}

TextInputStyles textInputStylesFromTheme(Theme theme) {
  final selection = Style()
      .background(theme.resolvedHighlight)
      .foreground(theme.resolvedOnHighlight);
  return TextInputStyles(
    focused: TextInputStyleState(
      prompt: theme.labelLarge.copy().foreground(theme.onBackground),
      text: theme.bodyMedium.copy().foreground(theme.onBackground),
      placeholder: theme.labelSmall.copy().foreground(theme.muted),
      suggestion: theme.labelSmall.copy(),
      selection: selection,
    ),
    blurred: TextInputStyleState(
      prompt: theme.labelSmall.copy().foreground(theme.onBackground),
      text: theme.bodySmall.copy().foreground(theme.onBackground),
      placeholder: theme.labelSmall.copy().foreground(theme.muted),
      suggestion: theme.labelSmall.copy(),
      selection: selection,
    ),
    cursor: TextInputCursorStyle(
      color: theme.primary,
      shape: CursorShape.block,
      blink: false,
    ),
  );
}

TextAreaStyles textAreaStylesFromTheme(Theme theme) {
  final editorTheme = theme.editorTheme;
  final selection = Style()
      .background(theme.resolvedHighlight)
      .foreground(theme.resolvedOnHighlight);
  final focusedPrompt = theme.labelLarge.copy()
    ..foreground(editorTheme?.focusedPromptForeground ?? theme.onSurface)
    ..bold();
  final focusedText = theme.bodyMedium.copy().foreground(
    editorTheme?.focusedTextForeground ?? theme.onSurface,
  );
  final focusedPlaceholder = theme.labelMedium.copy().foreground(
    editorTheme?.focusedPlaceholderForeground ?? theme.resolvedOnSurfaceVariant,
  );
  final focusedLineNumber = theme.labelMedium.copy().foreground(
    editorTheme?.focusedLineNumberForeground ?? theme.resolvedOutline,
  );
  final blurredPrompt = theme.labelMedium.copy().foreground(
    editorTheme?.blurredPromptForeground ?? theme.resolvedOnSurfaceVariant,
  );
  final blurredText = theme.bodyMedium.copy().foreground(
    editorTheme?.blurredTextForeground ?? theme.resolvedOnSurfaceVariant,
  );
  final blurredPlaceholder = theme.labelSmall.copy()
    ..foreground(editorTheme?.blurredPlaceholderForeground ?? theme.muted);
  final blurredLineNumber = theme.labelSmall.copy().foreground(
    editorTheme?.blurredLineNumberForeground ?? theme.resolvedOutline,
  );
  final searchMatch = Style()
      .background(
        editorTheme?.searchMatchBackground ?? theme.resolvedSurfaceVariant,
      )
      .underline()
      .underlineColor(editorTheme?.searchMatchUnderlineColor ?? theme.primary);
  final errorLineNumber = theme.labelSmall.copy().foreground(theme.error);
  final warningLineNumber = theme.labelSmall.copy().foreground(theme.warning);
  final infoLineNumber = theme.labelSmall.copy().foreground(theme.resolvedInfo);
  final hintLineNumber = theme.labelSmall.copy().foreground(theme.muted);
  return TextAreaStyles(
    focused: TextAreaStyleState(
      decorationStyles: <String, Style>{
        textSearchMatchDecorationKey: searchMatch,
        textSearchActiveMatchDecorationKey: Style()
            .background(theme.resolvedHighlight)
            .foreground(theme.resolvedOnHighlight),
        textDiagnosticErrorDecorationKey: Style().underline().underlineColor(
          theme.error,
        ),
        textDiagnosticWarningDecorationKey: Style().underline().underlineColor(
          theme.warning,
        ),
        textDiagnosticInfoDecorationKey: Style().underline().underlineColor(
          theme.resolvedInfo,
        ),
        textDiagnosticHintDecorationKey: Style().underline().underlineColor(
          theme.muted,
        ),
        textInlayHintDecorationKey: theme.labelSmall.copy().foreground(
          theme.muted,
        ),
      },
      lineDecorationStyles: <String, Style>{
        textActiveLineDecorationKey: Style().background(
          theme.resolvedSurfaceVariant,
        ),
        textActiveLineNumberDecorationKey: theme.labelSmall.copy().foreground(
          theme.primary,
        ),
        textDiagnosticErrorLineDecorationKey: Style(),
        textDiagnosticWarningLineDecorationKey: Style(),
        textDiagnosticInfoLineDecorationKey: Style(),
        textDiagnosticHintLineDecorationKey: Style(),
        textDiagnosticErrorLineNumberDecorationKey: errorLineNumber,
        textDiagnosticWarningLineNumberDecorationKey: warningLineNumber,
        textDiagnosticInfoLineNumberDecorationKey: infoLineNumber,
        textDiagnosticHintLineNumberDecorationKey: hintLineNumber,
      },
      prompt: focusedPrompt,
      text: focusedText,
      placeholder: focusedPlaceholder,
      lineNumber: focusedLineNumber,
      cursorLine: Style().background(
        editorTheme?.focusedCursorLineBackground ??
            theme.resolvedSurfaceVariant,
      ),
      cursorLineNumber: theme.labelMedium.copy()
        ..foreground(
          editorTheme?.focusedCursorLineNumberForeground ?? theme.primary,
        )
        ..bold(),
      endOfBuffer: theme.labelSmall.copy().foreground(theme.resolvedOutline),
      selection: selection,
    ),
    blurred: TextAreaStyleState(
      decorationStyles: <String, Style>{
        textSearchMatchDecorationKey: searchMatch,
        textSearchActiveMatchDecorationKey: Style()
            .background(theme.resolvedHighlight)
            .foreground(theme.resolvedOnHighlight),
        textDiagnosticErrorDecorationKey: Style().underline().underlineColor(
          theme.error,
        ),
        textDiagnosticWarningDecorationKey: Style().underline().underlineColor(
          theme.warning,
        ),
        textDiagnosticInfoDecorationKey: Style().underline().underlineColor(
          theme.resolvedInfo,
        ),
        textDiagnosticHintDecorationKey: Style().underline().underlineColor(
          theme.muted,
        ),
        textInlayHintDecorationKey: theme.labelSmall.copy().foreground(
          theme.muted,
        ),
      },
      lineDecorationStyles: <String, Style>{
        textActiveLineDecorationKey: Style().background(
          editorTheme?.blurredCursorLineBackground ??
              theme.resolvedSurfaceVariant,
        ),
        textActiveLineNumberDecorationKey: theme.labelSmall.copy().foreground(
          theme.primary,
        ),
        textDiagnosticErrorLineDecorationKey: Style(),
        textDiagnosticWarningLineDecorationKey: Style(),
        textDiagnosticInfoLineDecorationKey: Style(),
        textDiagnosticHintLineDecorationKey: Style(),
        textDiagnosticErrorLineNumberDecorationKey: errorLineNumber,
        textDiagnosticWarningLineNumberDecorationKey: warningLineNumber,
        textDiagnosticInfoLineNumberDecorationKey: infoLineNumber,
        textDiagnosticHintLineNumberDecorationKey: hintLineNumber,
      },
      prompt: blurredPrompt,
      text: blurredText,
      placeholder: blurredPlaceholder,
      lineNumber: blurredLineNumber,
      cursorLine: Style().background(
        editorTheme?.blurredCursorLineBackground ??
            theme.resolvedSurfaceVariant,
      ),
      cursorLineNumber: blurredLineNumber.copy()
        ..foreground(
          editorTheme?.blurredCursorLineNumberForeground ??
              theme.resolvedOutline,
        ),
      endOfBuffer: theme.labelSmall.copy().foreground(theme.resolvedOutline),
      selection: selection,
    ),
    cursor: TextAreaCursorStyle(
      color: theme.primary,
      shape: CursorShape.block,
      blink: false,
    ),
  );
}

/// Controls the state of a [TextArea].
class TextAreaController extends ChangeNotifier
    with _DisposeSafeNotifier
    implements ValueListenable<String> {
  TextAreaController({String? text, TextAreaModel? model})
    : _model = model ?? TextAreaModel() {
    if (text != null) {
      _model.value = text;
    }
  }

  TextAreaModel _model;

  /// The underlying textarea model.
  TextAreaModel get model => _model;
  set model(TextAreaModel value) {
    if (identical(_model, value)) return;
    _model = value;
    notifyListeners();
  }

  /// Current plain-text value.
  @override
  String get value => text;

  /// Current plain-text value.
  String get text => _model.value;
  set text(String value) {
    if (_model.value == value) return;
    _model.value = value;
    notifyListeners();
  }

  /// Sets virtual lines below [logicalLine] (see
  /// `TextAreaModel.setVirtualLines`) and notifies listeners so the
  /// render object repaints.
  void setVirtualLines(int logicalLine, List<String> lines) {
    _model.setVirtualLines(logicalLine, lines);
    notifyListeners();
  }

  /// Removes virtual lines below [logicalLine] and notifies.
  void clearVirtualLines(int logicalLine) {
    _model.clearVirtualLines(logicalLine);
    notifyListeners();
  }

  /// Removes all virtual lines and notifies.
  void clearAllVirtualLines() {
    _model.clearAllVirtualLines();
    notifyListeners();
  }

  /// Virtual lines currently set below [logicalLine].
  List<String> virtualLinesAt(int logicalLine) =>
      _model.virtualLinesAt(logicalLine);

  /// Current cursor line.
  int get line => _model.line;

  /// Current cursor column.
  int get column => _model.column;

  /// Whether the textarea is focused.
  bool get focused => _model.focused;

  /// Whether there is a non-collapsed selection.
  bool get hasSelection => _model.hasSelection;

  /// Anchor position of the current selection, if any.
  ({int line, int column})? get selectionBase => _model.selectionBase;

  /// Active extent position of the current selection, if any.
  ({int line, int column})? get selectionExtent => _model.selectionExtent;

  /// Current selected text, if any.
  String get selectedText => _model.getSelectedText();

  /// Current non-selection decoration ranges in flat document offsets.
  TextDocument get document => _model.document;
  List<TextDiagnosticRange> get diagnostics => _model.diagnostics;
  TextDiagnosticRange? get activeDiagnostic => _model.activeDiagnostic;
  List<TextDecorationRange> get decorations => _model.decorations;
  List<TextLineDecoration> get lineDecorations => _model.lineDecorations;
  List<TextDecorationRange> decorationsForLayer(String layerKey) {
    return _model.decorationsForLayer(layerKey);
  }

  List<TextLineDecoration> lineDecorationsForLayer(String layerKey) {
    return _model.lineDecorationsForLayer(layerKey);
  }

  /// Returns and clears the most recent document-aware text change, if any.
  TextDocumentChange? consumeLastDocumentChange() {
    return _model.consumeLastDocumentChange();
  }

  /// The most recent document-aware text change without consuming
  /// it (see [consumeLastDocumentChange]).
  TextDocumentChange? get lastDocumentChange => _model.lastDocumentChange;

  /// Replaces a grapheme range as one undoable edit without
  /// materializing the whole text (see
  /// `TextAreaModel.replaceTextRange`) and notifies listeners
  /// when the text changed.
  TextDocumentChange replaceTextRange({
    required int startOffset,
    required int endOffset,
    String replacement = '',
  }) {
    final change = _model.replaceTextRange(
      startOffset: startOffset,
      endOffset: endOffset,
      replacement: replacement,
    );
    if (!change.isNoop) notifyListeners();
    return change;
  }

  /// Applies an offset-based editor-core command result.
  void applyTextCommandResult(
    TextCommandResult result, {
    bool pushHistoryBoundary = true,
  }) {
    final before = TextAreaControllerSnapshot.capture(_model);
    _model.applyTextCommandResult(
      result,
      pushHistoryBoundary: pushHistoryBoundary,
    );
    if (!before.matches(_model)) {
      notifyListeners();
    }
  }

  /// Applies an offset-cursor editor-core command result.
  void applyTextCursorCommandResult(
    TextCursorCommandResult result, {
    bool pushHistoryBoundary = true,
  }) {
    final before = TextAreaControllerSnapshot.capture(_model);
    _model.applyTextCursorCommandResult(
      result,
      pushHistoryBoundary: pushHistoryBoundary,
    );
    if (!before.matches(_model)) {
      notifyListeners();
    }
  }

  /// Applies a line-based editor-core command result.
  void applyTextLineCommandResult(
    TextLineCommandResult result, {
    bool pushHistoryBoundary = true,
  }) {
    final before = TextAreaControllerSnapshot.capture(_model);
    _model.applyTextLineCommandResult(
      result,
      pushHistoryBoundary: pushHistoryBoundary,
    );
    if (!before.matches(_model)) {
      notifyListeners();
    }
  }

  /// Whether there is an edit available to undo.
  bool get canUndo => _model.canUndo;

  /// Whether there is an undone edit available to redo.
  bool get canRedo => _model.canRedo;

  /// Replaces the text content and resets the cursor to the end.
  void clear() {
    _model.reset();
    notifyListeners();
  }

  /// Clears all undo and redo history.
  void clearHistory() {
    _model.clearHistory();
  }

  /// Starts a fresh undo step for the next edit.
  void pushHistoryBoundary() {
    _model.pushHistoryBoundary();
  }

  /// Sets the cursor location.
  void setCursor(int row, int col) {
    final beforeLine = _model.line;
    final beforeColumn = _model.column;
    _model.setCursor(row, col);
    if (beforeLine != _model.line || beforeColumn != _model.column) {
      notifyListeners();
    }
  }

  /// Sets a multi-line selection and places the cursor at the extent.
  void setSelection({
    required int baseLine,
    required int baseColumn,
    required int extentLine,
    required int extentColumn,
  }) {
    final before = TextAreaControllerSnapshot.capture(_model);
    _model.setSelection(
      baseLine: baseLine,
      baseColumn: baseColumn,
      extentLine: extentLine,
      extentColumn: extentColumn,
    );
    if (!before.matches(_model)) {
      notifyListeners();
    }
  }

  /// Replaces all selections (multi-cursor sets included).
  void setSelections(TextSelectionSet selections) {
    final before = TextAreaControllerSnapshot.capture(_model);
    _model.setSelections(selections);
    if (!before.matches(_model)) {
      notifyListeners();
    }
  }

  /// Clears the current selection.
  void clearSelection() {
    final before = TextAreaControllerSnapshot.capture(_model);
    _model.clearSelection();
    if (!before.matches(_model)) {
      notifyListeners();
    }
  }

  /// Selects the entire textarea contents.
  void selectAll() {
    final before = TextAreaControllerSnapshot.capture(_model);
    _model.selectAll();
    if (!before.matches(_model)) {
      notifyListeners();
    }
  }

  /// Selects the current line, or expands the current selection to full lines.
  void selectCurrentLine() {
    final before = TextAreaControllerSnapshot.capture(_model);
    _model.selectCurrentLine();
    if (!before.matches(_model)) {
      notifyListeners();
    }
  }

  /// Inserts text at the current cursor location.
  void insertText(String text) {
    if (text.isEmpty) return;
    final before = TextAreaControllerSnapshot.capture(_model);
    _model.insertString(text);
    if (!before.matches(_model)) {
      notifyListeners();
    }
  }

  /// Applies document decoration ranges used for search or other overlays.
  void setDecorations(Iterable<TextDecorationRange> decorations) {
    final changed = _model.setDecorations(decorations);
    if (changed) {
      notifyListeners();
    }
  }

  /// Applies decoration ranges to a named layer.
  void setDecorationLayer(
    String layerKey,
    Iterable<TextDecorationRange> decorations, {
    int priority = textDefaultDecorationLayerPriority,
  }) {
    final changed = _model.setDecorationLayer(
      layerKey,
      decorations,
      priority: priority,
    );
    if (changed) {
      notifyListeners();
    }
  }

  /// Clears non-selection decoration ranges.
  void clearDecorations() {
    final changed = _model.clearDecorations();
    if (changed) {
      notifyListeners();
    }
  }

  /// Clears one named decoration layer.
  void clearDecorationLayer(String layerKey) {
    final changed = _model.clearDecorationLayer(layerKey);
    if (changed) {
      notifyListeners();
    }
  }

  /// Applies typed diagnostic range and line overlays.
  void setDiagnostics(Iterable<TextDiagnosticRange> diagnostics) {
    final changed = _model.setDiagnostics(diagnostics);
    if (changed) {
      notifyListeners();
    }
  }

  /// Applies typed diagnostic overlays from line/column positions.
  void setDiagnosticsFromPositions(
    Iterable<TextPositionDiagnosticRange> diagnostics,
  ) {
    final changed = _model.setDiagnosticsFromPositions(diagnostics);
    if (changed) {
      notifyListeners();
    }
  }

  /// Clears typed diagnostic overlays.
  void clearDiagnostics() {
    final changed = _model.clearDiagnostics();
    if (changed) {
      notifyListeners();
    }
  }

  /// Selects the next diagnostic range.
  bool selectNextDiagnostic({bool wrap = true}) {
    final before = TextAreaControllerSnapshot.capture(_model);
    final changed = _model.selectNextDiagnostic(wrap: wrap);
    if (changed && !before.matches(_model)) {
      notifyListeners();
    }
    return changed;
  }

  /// Selects the previous diagnostic range.
  bool selectPreviousDiagnostic({bool wrap = true}) {
    final before = TextAreaControllerSnapshot.capture(_model);
    final changed = _model.selectPreviousDiagnostic(wrap: wrap);
    if (changed && !before.matches(_model)) {
      notifyListeners();
    }
    return changed;
  }

  /// Selects the diagnostic that covers [lineIndex], if any.
  bool selectDiagnosticAtLine(int lineIndex) {
    final before = TextAreaControllerSnapshot.capture(_model);
    final changed = _model.selectDiagnosticAtLine(lineIndex);
    if (changed && !before.matches(_model)) {
      notifyListeners();
    }
    return changed;
  }

  /// Applies whole-line decorations to the default line layer.
  void setLineDecorations(Iterable<TextLineDecoration> decorations) {
    final changed = _model.setLineDecorations(decorations);
    if (changed) {
      notifyListeners();
    }
  }

  /// Replaces one inline-hint layer and notifies on change.
  bool setInlineVirtualLayer(String key, Iterable<InlineHint> hints) {
    final changed = _model.setInlineVirtualLayer(key, hints);
    if (changed) notifyListeners();
    return changed;
  }

  /// Applies whole-line decorations to a named layer.
  void setLineDecorationLayer(
    String layerKey,
    Iterable<TextLineDecoration> decorations, {
    int priority = textDefaultLineDecorationLayerPriority,
  }) {
    final changed = _model.setLineDecorationLayer(
      layerKey,
      decorations,
      priority: priority,
    );
    if (changed) {
      notifyListeners();
    }
  }

  /// Clears whole-line decorations across all layers.
  void clearLineDecorations() {
    final changed = _model.clearLineDecorations();
    if (changed) {
      notifyListeners();
    }
  }

  /// Clears one named whole-line decoration layer.
  void clearLineDecorationLayer(String layerKey) {
    final changed = _model.clearLineDecorationLayer(layerKey);
    if (changed) {
      notifyListeners();
    }
  }

  /// Focuses the textarea.
  Cmd? focus() {
    final cmd = _model.focus();
    notifyListeners();
    return cmd;
  }

  /// Blurs the textarea.
  void blur() {
    if (!_model.focused) return;
    _model.blur();
    notifyListeners();
  }

  /// Restores the previous edit state.
  bool undo() {
    final changed = _model.undo();
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Reapplies the most recently undone edit state.
  bool redo() {
    final changed = _model.redo();
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Indents the selected lines, or the current line if there is no selection.
  bool indentLines({int width = 2}) {
    final changed = _model.indentLines(width: width);
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Outdents the selected lines, or the current line if there is no selection.
  bool outdentLines({int width = 2}) {
    final changed = _model.outdentLines(width: width);
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Moves the selected lines, or the current line, one row upward.
  bool moveLinesUp() {
    final changed = _model.moveLinesUp();
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Moves the selected lines, or the current line, one row downward.
  bool moveLinesDown() {
    final changed = _model.moveLinesDown();
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Duplicates the selected lines, or the current line, above the current
  /// block.
  bool duplicateLinesAbove() {
    final changed = _model.duplicateLinesAbove();
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Duplicates the selected lines, or the current line, below the current
  /// block.
  bool duplicateLinesBelow() {
    final changed = _model.duplicateLinesBelow();
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Cleans up trailing horizontal whitespace in the selected block, or the
  /// entire buffer when there is no selection.
  bool cleanupWhitespace({bool trimTrailingBlankLines = true}) {
    final changed = _model.cleanupWhitespace(
      trimTrailingBlankLines: trimTrailingBlankLines,
    );
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Deletes the selected lines, or the current line if there is no selection.
  bool deleteLines() {
    final changed = _model.deleteLines();
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Joins the current line with the next line, or joins the selected block
  /// into a single line.
  bool joinLines() {
    final changed = _model.joinLines();
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Splits the current line at the cursor, or replaces the current
  /// selection with a newline.
  bool splitLine() {
    final changed = _model.splitLine();
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Uppercases the selected range, or the current line when there is no
  /// selection.
  bool uppercaseSelectionOrLine() {
    final changed = _model.uppercaseSelectionOrLine();
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Lowercases the selected range, or the current line when there is no
  /// selection.
  bool lowercaseSelectionOrLine() {
    final changed = _model.lowercaseSelectionOrLine();
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Capitalizes words in the selected range, or the current line when there
  /// is no selection.
  bool capitalizeSelectionOrLine() {
    final changed = _model.capitalizeSelectionOrLine();
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Sorts the selected lines, or the entire buffer when there is no
  /// selection.
  bool sortSelectedLines({
    bool descending = false,
    bool caseSensitive = false,
  }) {
    final changed = _model.sortSelectedLines(
      descending: descending,
      caseSensitive: caseSensitive,
    );
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Toggles [prefix] on the current line or selected block.
  bool toggleLinePrefix(
    String prefix, {
    bool addSpaceWhenNonEmpty = true,
    bool skipBlankLinesWhenChecking = true,
  }) {
    final changed = _model.toggleLinePrefix(
      prefix,
      addSpaceWhenNonEmpty: addSpaceWhenNonEmpty,
      skipBlankLinesWhenChecking: skipBlankLinesWhenChecking,
    );
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Toggles numbered list prefixes on the current line or selected block.
  bool toggleNumberedList({int startAt = 1}) {
    final changed = _model.toggleNumberedList(startAt: startAt);
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Renumbers existing numbered list items in the current line or selected
  /// block.
  bool renumberNumberedList({int startAt = 1}) {
    final changed = _model.renumberNumberedList(startAt: startAt);
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Toggles Markdown heading prefixes on the current line or selected block.
  bool toggleHeadingPrefix({int level = 1}) {
    final changed = _model.toggleHeadingPrefix(level: level);
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Toggles checklist completion state on the current line or selected block.
  bool toggleChecklistState({String checkedMarker = 'x'}) {
    final changed = _model.toggleChecklistState(checkedMarker: checkedMarker);
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Wraps the current selection with [before] and [after].
  ///
  /// If [after] is omitted, [before] is used for both sides.
  bool wrapSelection(String before, {String? after}) {
    final changed = _model.wrapSelection(before, after: after);
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Removes a matching surrounding delimiter pair around the current
  /// selection.
  bool unwrapSelection() {
    final changed = _model.unwrapSelection();
    if (changed) {
      notifyListeners();
    }
    return changed;
  }

  /// Forwards a message to the textarea model.
  Cmd? update(Msg msg) {
    final before = TextAreaControllerSnapshot.capture(_model);
    final (_, cmd) = _model.update(msg);
    if (!before.matches(_model)) {
      notifyListeners();
    }
    return cmd;
  }
}

class TextAreaControllerSnapshot {
  const TextAreaControllerSnapshot({
    required this.storageIdentity,
    required this.revision,
    required this.line,
    required this.column,
    required this.focused,
    required this.hasSelection,
    required this.selectionBase,
    required this.selectionExtent,
    required this.selectedText,
  });

  /// Document storage identity + revision at capture time. Text
  /// equality is tracked through these (persistent storages
  /// change identity/revision exactly when the text does) so
  /// capturing/matching never joins the whole document — on
  /// multi-MB buffers that join cost seconds per keystroke.
  final Object storageIdentity;
  final int revision;
  final int line;
  final int column;
  final bool focused;
  final bool hasSelection;
  final ({int line, int column})? selectionBase;
  final ({int line, int column})? selectionExtent;
  final String selectedText;

  static TextAreaControllerSnapshot capture(TextAreaModel model) {
    final document = model.document;
    return TextAreaControllerSnapshot(
      storageIdentity: document.storageIdentity,
      revision: document.revision,
      line: model.line,
      column: model.column,
      focused: model.focused,
      hasSelection: model.hasSelection,
      selectionBase: model.selectionBase,
      selectionExtent: model.selectionExtent,
      selectedText: model.getSelectedText(),
    );
  }

  bool hasSameText(TextAreaModel model) {
    final document = model.document;
    return identical(storageIdentity, document.storageIdentity) &&
        revision == document.revision;
  }

  bool matches(TextAreaModel model) {
    return hasSameText(model) &&
        line == model.line &&
        column == model.column &&
        focused == model.focused &&
        hasSelection == model.hasSelection &&
        selectionBase == model.selectionBase &&
        selectionExtent == model.selectionExtent &&
        selectedText == model.getSelectedText();
  }
}
