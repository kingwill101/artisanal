library;

import 'package:artisanal/runtime.dart'
    show
        Cmd,
        Msg,
        KeyMsg,
        MouseMsg,
        MouseAction,
        MouseButton,
        HitTestMouseMsg,
        PasteMsg,
        TextChangedMsg,
        TuiTrace;
import 'package:artisanal/style.dart' show Layout;
import 'package:artisanal/terminal.dart' show KeyType;

import '../animation/animated_builder.dart' show ListenableBuilder;
import '../focus/focus.dart' show FocusController, FocusScope;
import '../core/framework.dart'
    show BuildContext, State, StatefulWidget, StatelessWidget;
import '../layout/_layout_core.dart' show Text, TextAlign, TextOverflow;
import '../rendering/render_object.dart'
    show LeafRenderObjectWidget, RenderBox, RenderObject;
import '../layout/geometry.dart' show BoxConstraints, Size;
import '../selection/selection.dart' show SelectableView, SelectionController;
import '../theme/theme.dart' show Theme;
import '../theme/theme_scope.dart' show ThemeScope;
import '../core/widget.dart';

import 'package:artisanal/text_editing.dart'
    show
        EchoMode,
        TextInputKeyMap,
        TextInputModel,
        TextInputStyles,
        CursorModel,
        CursorMode;

import 'text_editing_controllers.dart';
import 'text_editing_models.dart';

/// A read-only selectable view of a [TextEditingController].
///
/// This bridges controller-backed editor content into [SelectionArea] without
/// participating in the live editing selection model.
class SelectableTextFieldView extends StatelessWidget {
  SelectableTextFieldView({
    required this.controller,
    this.selectionController,
    this.textAlign = TextAlign.left,
    this.softWrap = true,
    this.overflow = TextOverflow.clip,
    this.maxWidth,
    super.key,
  });

  final TextEditingController controller;
  final SelectionController? selectionController;
  final TextAlign textAlign;
  final bool softWrap;
  final TextOverflow overflow;
  final int? maxWidth;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? child) {
        return SelectableView(
          modelViewString(controller.model.view()),
          controller: selectionController,
          textAlign: textAlign,
          softWrap: softWrap,
          overflow: overflow,
          maxWidth: maxWidth,
        );
      },
    );
  }
}

/// A text input widget supporting single-line and multi-line editing.
///
/// This wraps [TextInputModel] and integrates with [FocusController] so
/// keyboard input is handled only when focused. Mouse presses are handled
/// inside the input zone for cursor positioning and selection.
///
/// For multi-line editing, set [multiline] to `true` and provide a [width]
/// for soft-wrapping. Optionally set [maxLines] to limit the visible height
/// and enable vertical scrolling.
class TextField extends StatefulWidget {
  TextField({
    this.model,
    this.controller,
    this.prompt,
    this.placeholder,
    this.width,
    this.echoMode,
    this.echoCharacter,
    this.charLimit,
    this.showSuggestions,
    this.suggestions,
    this.collapseLargePaste,
    this.collapsedPasteMinChars,
    this.collapsedPasteMinLines,
    this.useVirtualCursor,
    this.styles,
    this.keyMap,
    this.cursor,
    this.onChanged,
    this.focusController,
    this.focusId,
    this.autofocus = false,
    this.enabled = true,
    this.multiline = false,
    this.maxLines = 0,
    this.mouseXOffset = 0,
    this.zoneId,
    super.key,
  });

  /// Optional model to use for input behavior.
  final TextInputModel? model;

  /// Optional controller to hold input state.
  final TextEditingController? controller;

  /// Prompt displayed before input.
  final String? prompt;

  /// Placeholder text when empty.
  final String? placeholder;

  /// Display width for horizontal scrolling (0 = unlimited).
  final int? width;

  /// Echo mode for displaying text.
  final EchoMode? echoMode;

  /// Character to show in password mode.
  final String? echoCharacter;

  /// Maximum characters allowed (0 = unlimited).
  final int? charLimit;

  /// Whether to show suggestions. Defaults to true when [suggestions]
  /// are provided; pass false to keep them hidden.
  final bool? showSuggestions;

  /// Suggestions for autocomplete.
  final List<String>? suggestions;

  /// Whether to collapse large pasted content into a compact reference token.
  final bool? collapseLargePaste;

  /// Minimum paste size in characters to collapse.
  final int? collapsedPasteMinChars;

  /// Minimum paste size in lines to collapse.
  final int? collapsedPasteMinLines;

  /// Whether to render a virtual cursor.
  final bool? useVirtualCursor;

  /// Styles used for focused/blurred input.
  final TextInputStyles? styles;

  /// Optional key bindings.
  final TextInputKeyMap? keyMap;

  /// Optional cursor model. Defaults to a static cursor.
  final CursorModel? cursor;

  /// Called when the value changes.
  final TextChangedCallback? onChanged;

  /// Optional focus controller for focus coordination.
  final FocusController? focusController;

  /// Optional focus identifier.
  final String? focusId;

  /// Whether to request focus on first build.
  final bool autofocus;

  /// Whether input is enabled.
  final bool enabled;

  /// Whether to enable multi-line editing.
  ///
  /// When `true`, Enter/Shift+Enter inserts newlines, text soft-wraps at
  /// [width], and Up/Down arrows navigate between lines.
  final bool multiline;

  /// Maximum visible height in rows (0 = unlimited growth).
  ///
  /// Only used when [multiline] is `true`. When the number of wrapped lines
  /// exceeds this value, vertical scrolling is enabled.
  final int maxLines;

  /// Optional horizontal offset correction (in cells) applied to mouse hit
  /// coordinates before they are forwarded to [TextInputModel].
  ///
  /// Useful when embedding the field in composite panes that add visual left
  /// chrome around the editable content.
  final int mouseXOffset;

  /// Optional zone id for mouse interactions.
  final String? zoneId;

  @override
  State createState() => TextFieldState();
}

class TextFieldState extends State<TextField> {
  /// The underlying text input model.
  ///
  /// Exposed for `blurFocusedTextInput` in `text_editing_models.dart`,
  /// which is a separate library.
  TextInputModel get model => _model;
  TextEditingController? _internalController;
  TextEditingController get _controller =>
      widget.controller ??
      (_internalController ??= TextEditingController(model: widget.model));

  TextInputModel get _model => _controller.model;

  String _lastValue = '';
  int _pendingProposalEchoes = 0;
  FocusController? focusController;
  FocusController? _localController;
  // Widget configurations get new IDs on rebuild; focus belongs to this state.
  late final String _fallbackFocusId = widget.id;
  bool focused = false;
  bool _mouseSelectionActive = false;
  MouseMsg? _lastHitMouseEvent;
  bool _autofocusSent = false;
  Theme? _themeFromContext;
  bool _themeResolved = false;

  @override
  void initState() {
    super.initState();
    _lastValue = _model.value;
    _controller.addListener(_handleControllerChanged);
    _applyConfig();
    if (TuiTrace.enabled) {
      TuiTrace.log('tf.initState id=$_focusId autofocus=${widget.autofocus}');
    }
    _resolveFocusController();
  }

  @override
  Cmd? didUpdateWidget(covariant TextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      (oldWidget.controller ?? _internalController)?.removeListener(
        _handleControllerChanged,
      );
      _controller.addListener(_handleControllerChanged);
    }

    if (oldWidget.model != widget.model && widget.model != null) {
      _controller.model = widget.model!;
    }

    _applyConfig();

    if (oldWidget.enabled != widget.enabled) {
      // Disabled fields leave traversal (ancestry kept) and release
      // focus so Tab cannot strand on them.
      // Register non-focusable before clearing focus so a synchronous
      // blur listener cannot re-select this field.
      focusController?.register(
        _focusId,
        parentId: FocusScope.nearestScopeId(context),
        focusable: widget.enabled,
      );
      if (!widget.enabled && focusController?.focusedId == _focusId) {
        focusController?.clearFocus();
      }
      syncFocusFromController();
    }

    if (oldWidget.focusController != widget.focusController ||
        oldWidget.focusId != widget.focusId) {
      // state.widget already points at the new widget here, so the
      // previous effective id must be passed explicitly; resolving
      // with _focusId would unregister the NEW id and leak the old
      // registration as a ghost Tab stop.
      _resolveFocusController(
        previousFocusId: oldWidget.focusId ?? _fallbackFocusId,
      );
    }
    return null;
  }

  @override
  void dispose() {
    if (TuiTrace.enabled) {
      TuiTrace.log('tf.dispose id=$_focusId');
    }
    focusController?.removeListener(_handleFocusChange);
    focusController?.unregister(_focusId);
    (widget.controller ?? _internalController)?.removeListener(
      _handleControllerChanged,
    );
    _internalController?.dispose();
    super.dispose();
  }

  void _handleControllerChanged() {
    if (!mounted) return;
    setState(() {});
    if (_lastValue != _controller.text) {
      _lastValue = _controller.text;
      widget.onChanged?.call(_controller.text);
    }
  }

  void _resolveFocusController({String? previousFocusId}) {
    focusController?.removeListener(_handleFocusChange);
    focusController?.unregister(previousFocusId ?? _focusId);
    final fromScope = FocusScope.of(context);
    if (TuiTrace.enabled) {
      TuiTrace.log(
        'tf.resolve id=$_focusId fromScope=${fromScope != null} hasExplicit=${widget.focusController != null}',
      );
    }
    focusController =
        widget.focusController ??
        fromScope ??
        (_localController ??= FocusController());
    focusController?.addListener(_handleFocusChange);

    final parentScopeId = FocusScope.nearestScopeId(context);
    if (TuiTrace.enabled) {
      TuiTrace.log('tf.resolve parentScopeId=$parentScopeId');
    }
    focusController?.register(
      _focusId,
      parentId: parentScopeId,
      focusable: widget.enabled,
    );

    syncFocusFromController();
  }

  void _maybeAttachScope() {
    if (widget.focusController != null) return;
    final scope = FocusScope.of(context);
    if (scope == null || identical(scope, focusController)) return;

    if (TuiTrace.enabled) {
      TuiTrace.log('tf.attachScope id=$_focusId SWITCHING');
    }
    focusController?.removeListener(_handleFocusChange);
    focusController?.unregister(_focusId);
    focusController = scope;
    focusController?.addListener(_handleFocusChange);

    final parentScopeId = FocusScope.nearestScopeId(context);
    focusController?.register(
      _focusId,
      parentId: parentScopeId,
      focusable: widget.enabled,
    );

    _autofocusSent = false;

    syncFocusFromController();
  }

  String get _focusId => widget.focusId ?? _fallbackFocusId;

  bool get _isFocused {
    final controller = focusController;
    if (controller == null) return _model.focused;
    return controller.isFocused(_focusId);
  }

  void syncFocusFromController() {
    if (focusController == null) return;
    final next = focusController!.isFocused(_focusId);
    if (TuiTrace.enabled) {
      TuiTrace.log(
        'tf.syncFocus id=$_focusId next=$next current=$focused modelFocused=${_model.focused}',
      );
    }
    if (next == focused) return;
    focused = next;
    if (focused) {
      _model.focus();
    } else {
      _model.blur();
    }
    setState(() {});
  }

  void _handleFocusChange() {
    if (!mounted) return;
    syncFocusFromController();
  }

  void _ensureStaticCursor() {
    if (widget.cursor != null) return;
    if (_model.cursor.mode == CursorMode.static) return;
    final (next, _) = _model.cursor.setMode(CursorMode.static);
    _model.cursor = next;
  }

  void _applyConfig() {
    final model = _model;
    if (widget.prompt != null) model.prompt = widget.prompt!;
    if (widget.placeholder != null) model.placeholder = widget.placeholder!;
    if (widget.width != null) model.width = widget.width!;
    if (widget.echoMode != null) model.echoMode = widget.echoMode!;
    if (widget.echoCharacter != null) {
      model.echoCharacter = widget.echoCharacter!;
    }
    if (widget.charLimit != null) model.charLimit = widget.charLimit!;
    // Effective flag first: the suggestions setter runs matching
    // immediately, so it must see the final visibility (prefilled
    // values complete without needing a keystroke first). Passing
    // suggestions implies showing them unless explicitly opted out;
    // hiding clears cached matches so stale completions neither render
    // nor accept via Tab. When neither widget property is supplied,
    // model-supplied suggestion settings are preserved untouched.
    final effectiveShowSuggestions = widget.showSuggestions ?? true;
    if (widget.showSuggestions != null || widget.suggestions != null) {
      model.showSuggestions = effectiveShowSuggestions;
      if (!effectiveShowSuggestions) {
        model.suggestions = const [];
      }
    }
    if (widget.collapseLargePaste != null) {
      model.collapseLargePaste = widget.collapseLargePaste!;
    }
    if (widget.collapsedPasteMinChars != null) {
      model.collapsedPasteMinChars = widget.collapsedPasteMinChars!;
    }
    if (widget.collapsedPasteMinLines != null) {
      model.collapsedPasteMinLines = widget.collapsedPasteMinLines!;
    }
    if (widget.useVirtualCursor != null) {
      model.useVirtualCursor = widget.useVirtualCursor!;
    }
    if (widget.suggestions != null && effectiveShowSuggestions) {
      model.suggestions = widget.suggestions!;
    }
    if (widget.styles != null) {
      model.styles = widget.styles!;
    }
    if (widget.keyMap != null) {
      model.keyMap = widget.keyMap!;
    }
    if (widget.cursor != null && widget.cursor != model.cursor) {
      model.cursor = widget.cursor!;
    }
    model.multiline = widget.multiline;
    model.maxHeight = widget.maxLines;
    _ensureStaticCursor();
  }

  void _applyThemeFromContext(BuildContext context) {
    if (widget.styles != null) return;
    final theme = ThemeScope.of(context);
    if (_themeResolved && identical(theme, _themeFromContext)) return;
    _themeResolved = true;
    _themeFromContext = theme;
    _model.styles = textInputStylesFromTheme(theme);
    if (_model.focused) {
      _model.focus();
    } else {
      _model.blur();
    }
    _ensureStaticCursor();
  }

  Cmd? _applyUpdate(Msg msg) {
    final beforeValue = _model.value;
    final beforePos = _model.position;
    final beforeFocused = _model.focused;
    final beforeSelStart = _model.selectionStart;
    final beforeSelEnd = _model.selectionEnd;
    final beforeSuggestionIndex = _model.currentSuggestionIndex;
    final cmd = _controller.update(msg);
    if (cmd != null && _model.controlled && _model.onChanged == null) {
      // Controlled edit without a model callback: the model proposes via
      // Cmd.message(TextChangedMsg). Count it so the echo can be applied
      // by originator even if focus moves before the echo is processed.
      _pendingProposalEchoes++;
    }

    _ensureStaticCursor();
    Cmd? focusCmd;
    final shouldBeFocused = _isFocused;
    if (shouldBeFocused && !_model.focused) {
      focusCmd = _model.focus();
    } else if (!shouldBeFocused && _model.focused) {
      _model.blur();
    }
    final changed =
        beforeValue != _model.value ||
        beforePos != _model.position ||
        beforeFocused != _model.focused ||
        beforeSelStart != _model.selectionStart ||
        beforeSelEnd != _model.selectionEnd ||
        beforeSuggestionIndex != _model.currentSuggestionIndex ||
        (focusCmd != null);
    if (changed) {
      setState(() {});
    }
    if (beforeValue != _model.value && _lastValue != _model.value) {
      _lastValue = _model.value;
      widget.onChanged?.call(_model.value);
    }
    if (cmd == null) return focusCmd;
    if (focusCmd == null) return cmd;
    return Cmd.batch([cmd, focusCmd]);
  }

  Cmd? _handleKey(KeyMsg msg) {
    if (!widget.enabled) return null;
    if (!_isFocused) {
      // Input-boundary recovery: in an input-only scope whose focus
      // was cleared (focused field disabled/re-enabled), Tab resumes
      // traversal instead of being dropped (TextFields have no
      // Focusable wrapper to recover at the scope boundary).
      if (msg.key.type == KeyType.tab &&
          (focusController?.recoverTabTraversal(backwards: msg.key.shift) ??
              false)) {
        return Cmd.none();
      }
      return null;
    }
    final beforeValue = _model.value;
    final beforePos = _model.position;
    final beforeSelStart = _model.selectionStart;
    final beforeSelEnd = _model.selectionEnd;
    final beforeFocused = _model.focused;
    final beforeSuggestionIndex = _model.currentSuggestionIndex;

    final cmd = _applyUpdate(msg);
    if (cmd != null) return cmd;

    final handledByModel =
        beforeValue != _model.value ||
        beforePos != _model.position ||
        beforeSelStart != _model.selectionStart ||
        beforeSelEnd != _model.selectionEnd ||
        beforeFocused != _model.focused ||
        beforeSuggestionIndex != _model.currentSuggestionIndex;

    // Key events use one-winner bubbling in Element.dispatch. If the focused
    // text model handled a key but produced no command, return Cmd.none() so
    // the event is still considered consumed and does not traverse the rest
    // of large sibling subtrees (which is expensive while typing).
    if (handledByModel) {
      return Cmd.none();
    }

    // The field registers with the shared controller but builds no
    // Focusable, so give unconsumed Tab the same traversal fallback
    // (Tab acceptance of a completion is handled above and wins).
    if (msg.key.type == KeyType.tab) {
      if (msg.key.shift) {
        focusController?.previous();
      } else {
        focusController?.next();
      }
      return Cmd.none();
    }

    return null;
  }

  Cmd? _handlePaste(Msg msg) {
    // Same enabled+focused gate as _handleKey: previously paste fell
    // through to _applyUpdate ungated, so unfocused/disabled fields
    // could accept pasted text (and every sibling saw every paste).
    if (!widget.enabled || !_isFocused) return null;
    syncFocusFromController();
    // Preserve any model command (chunk schedule, controlled-model
    // proposal); consume with Cmd.none() when there is none.
    return _applyUpdate(msg) ?? Cmd.none();
  }

  Cmd? _handleProposalEcho(TextChangedMsg msg) {
    // Controlled models compute a proposal without mutating and return it
    // as Cmd.message(TextChangedMsg); Program routes it back through
    // WidgetApp dispatch. The originating field applies it (once), so
    // widget onChanged fires exactly once per edit/chunk through the
    // controller listener. Origin is tracked by pending count rather
    // than focus alone, so an echo still lands if focus moved to a
    // sibling while the proposal was in flight.
    if (!widget.enabled || !_model.controlled) return null;
    final isOriginator = _pendingProposalEchoes > 0;
    if (!isOriginator && !_isFocused) return null;
    if (isOriginator) _pendingProposalEchoes--;
    _controller.value = TextEditingValue(
      text: msg.text,
      selection: TextSelection(
        baseOffset: msg.selectionBase ?? msg.cursor,
        extentOffset: msg.selectionExtent ?? msg.cursor,
      ),
    );
    return Cmd.none();
  }

  Cmd? _finalizeMouseSelectionOutsideHit() {
    if (!_mouseSelectionActive) return null;
    _mouseSelectionActive = false;
    final syntheticRelease = const MouseMsg(
      action: MouseAction.release,
      button: MouseButton.left,
      x: 0,
      y: 0,
    );
    if (TuiTrace.enabled) {
      TuiTrace.log('tf.mouseSelection finalizeOutside id=$_focusId');
    }
    return _applyUpdate(syntheticRelease);
  }

  Cmd? _clearFocusOnOutsidePress(MouseMsg msg) {
    if (msg.button != MouseButton.left || msg.action != MouseAction.press) {
      return null;
    }
    if (focusController == null || !focusController!.isFocused(_focusId)) {
      return null;
    }
    final cleared = focusController!.clearFocus();
    if (!cleared) {
      return null;
    }
    syncFocusFromController();
    return Cmd.none();
  }

  @override
  Cmd? handleUpdate(Msg msg) {
    if (msg is HitTestMouseMsg) {
      // Hit-test path (useHitTesting: true, the default).
      // Request focus when left button is clicked.
      if (msg.event.button == MouseButton.left) {
        focusController?.requestFocus(_focusId);
        syncFocusFromController();
        if (msg.event.action == MouseAction.press) {
          _mouseSelectionActive = true;
        } else if (msg.event.action == MouseAction.release) {
          _mouseSelectionActive = false;
        }
      }
      if (!widget.enabled) return null;

      _lastHitMouseEvent = msg.event;
      final localX = msg.localX.floor();
      final localY = msg.localY.floor();

      final adjustedX = localX - widget.mouseXOffset;
      final local = msg.event.copyWith(x: adjustedX, y: localY);
      if (TuiTrace.enabled) {
        TuiTrace.log(
          'tf.hitMouse id=$_focusId event=(${msg.event.x},${msg.event.y}) '
          'hitLocal=(${msg.localX.floor()},${msg.localY.floor()}) '
          'local=(${local.x},${local.y}) xOffset=${widget.mouseXOffset} '
          'action=${msg.event.action} '
          'button=${msg.event.button} pos=${_model.position}',
        );
      }
      return _applyUpdate(local);
    }
    if (msg is KeyMsg) {
      return _handleKey(msg);
    }
    if (msg is PasteMsg) {
      return _handlePaste(msg);
    }
    if (msg is TextChangedMsg) {
      return _handleProposalEcho(msg);
    }
    if (msg is MouseMsg) {
      if (!widget.enabled) return null;
      final sameAsLastHit =
          _lastHitMouseEvent != null && msg == _lastHitMouseEvent;
      if (sameAsLastHit) {
        return null;
      }
      final blurCmd = _clearFocusOnOutsidePress(msg);
      if (blurCmd != null) {
        return blurCmd;
      }
      if (_mouseSelectionActive) {
        return _finalizeMouseSelectionOutsideHit();
      }
      return null;
    }
    return _applyUpdate(msg);
  }

  @override
  Widget build(BuildContext context) {
    _maybeAttachScope();
    _applyThemeFromContext(context);
    if (widget.autofocus && !_autofocusSent) {
      _autofocusSent = true;
      if (TuiTrace.enabled) {
        TuiTrace.log(
          'tf.build.autofocus id=$_focusId trapId=${focusController?.trapId}',
        );
      }
      focusController?.requestFocus(_focusId);
      syncFocusFromController();
    }
    if (widget.multiline) {
      return _TextFieldRender(model: _model);
    }
    final content = Text(
      modelViewString(_model.view()),
      softWrap: false,
      overflow: TextOverflow.clip,
    );
    return content;
  }
}

// ---------------------------------------------------------------------------
// Custom render pipeline for multi-line TextField
// ---------------------------------------------------------------------------

/// A leaf render-object widget that bridges [TextInputModel] to the layout
/// pipeline for multi-line editing.
///
/// During layout, it sets [TextInputModel.width] from the incoming
/// [BoxConstraints.maxWidth] (minus the prompt display width) so that
/// soft-wrapping is driven by the parent's available space. It then calls
/// [TextInputModel.view()] to produce the rendered content and sizes itself
/// from the result.
///
class _TextFieldRender extends LeafRenderObjectWidget {
  _TextFieldRender({required this.model});

  final TextInputModel model;

  @override
  Object view() {
    return modelViewString(model.view());
  }

  @override
  RenderObject createRenderObject() {
    return _RenderTextField(model: model);
  }

  @override
  void updateRenderObject(RenderObject renderObject) {
    final ro = renderObject as _RenderTextField;
    ro.model = model;
  }
}

/// Render object that manages multi-line [TextInputModel] rendering.
///
/// Layout:
///   1. Derives available width from [BoxConstraints.maxWidth] minus the
///      prompt's display width.
///   2. Sets [TextInputModel.width] so wrapped-line computation uses the
///      correct column count.
///   3. Calls [TextInputModel.view()] to get rendered content.
///   4. Measures the content and reports the `size`.
///
/// Paint:
///   Returns the cached content string.
class _RenderTextField extends RenderBox {
  _RenderTextField({required this.model});

  TextInputModel model;

  /// Cached content produced during [layout], returned by [paint].
  String _cachedContent = '';

  int _lineCount(String value) {
    if (value.isEmpty) return 1;
    var lines = 1;
    for (var i = 0; i < value.length; i++) {
      if (value.codeUnitAt(i) == 10) lines++;
    }
    return lines;
  }

  @override
  void layout(BoxConstraints constraints) {
    super.layout(constraints);

    // Derive the text area width from layout constraints.
    // The prompt occupies some columns on the first line; the model's `width`
    // field controls soft-wrapping of the text content (excluding prompt).
    // For multi-line, width = total available columns. The model already
    // accounts for prompt width internally during wrapped-line computation.
    if (constraints.hasBoundedWidth) {
      final availableWidth = constraints.maxWidth.toInt();
      if (availableWidth > 0 && model.width != availableWidth) {
        model.width = availableWidth;
      }
    }

    // Render the model content.
    final viewResult = model.view();
    var content = modelViewString(viewResult);

    _cachedContent = content;

    // Measure the rendered content to determine our size.
    final width = constraints.hasBoundedWidth
        ? constraints.maxWidth
        : Layout.getWidth(content).toDouble();
    final height = _lineCount(content).toDouble();
    size = constraints.constrain(Size(width, height));
  }

  @override
  String paint() => _cachedContent;
}
