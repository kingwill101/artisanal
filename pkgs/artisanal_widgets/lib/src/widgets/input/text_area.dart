library;

// Initializing formals cannot be used for _RenderTextArea's
// getter/setter-backed fields (see its constructor).
// ignore_for_file: prefer_initializing_formals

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
        TextChangedMsg;
import 'package:artisanal/style.dart' show Layout;
import 'package:artisanal/terminal.dart' show KeyType;

import '../animation/animated_builder.dart' show ListenableBuilder;
import '../focus/focus.dart' show FocusController, FocusScope;
import '../core/framework.dart'
    show BuildContext, State, StatefulWidget, StatelessWidget;
import '../layout/_layout_core.dart' show TextAlign, TextOverflow;
import '../rendering/render_object.dart'
    show LeafRenderObjectWidget, RenderBox, RenderObject;
import '../layout/geometry.dart' show BoxConstraints, Size;
import '../selection/selection.dart' show SelectableView, SelectionController;
import '../theme/theme.dart' show Theme;
import '../theme/theme_scope.dart' show ThemeScope;
import '../core/widget.dart';

import 'package:artisanal/text_editing.dart'
    show TextAreaKeyMap, TextAreaModel, TextAreaStyles, CursorModel, CursorMode;

import 'text_editing_controllers.dart';
import 'text_editing_models.dart';

/// A read-only selectable view of a [TextAreaController].
///
/// This exposes textarea-backed content to [SelectionArea] as a shared
/// selectable fragment while keeping editing selection and focus separate.
class SelectableTextAreaView extends StatelessWidget {
  SelectableTextAreaView({
    required this.controller,
    this.selectionController,
    this.textAlign = TextAlign.left,
    this.softWrap = true,
    this.overflow = TextOverflow.clip,
    this.maxWidth,
    super.key,
  });

  final TextAreaController controller;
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

/// A multi-line text editor widget powered by the bubbles textarea model.
class TextArea extends StatefulWidget {
  TextArea({
    this.model,
    this.controller,
    this.prompt,
    this.placeholder,
    this.width,
    this.height = 6,
    this.showLineNumbers = true,
    this.charLimit,
    this.softWrap = true,
    this.useVirtualCursor,
    this.styles,
    this.keyMap,
    this.cursor,
    this.onChanged,
    this.onGutterTap,
    this.onHoverPosition,
    this.onContextMenu,
    this.focusController,
    this.focusId,
    this.autofocus = false,
    this.enabled = true,
    this.tabTraversesFocus = true,
    this.mouseXOffset = 0,
    this.zoneId,
    super.key,
  });

  /// Optional model to use for textarea behavior.
  final TextAreaModel? model;

  /// Optional controller to hold textarea state.
  final TextAreaController? controller;

  /// Prompt displayed before each line.
  final String? prompt;

  /// Placeholder text when the textarea is empty.
  final String? placeholder;

  /// Explicit textarea width in cells.
  final int? width;

  /// Visible textarea height in rows.
  final int height;

  /// Whether to show line numbers.
  final bool showLineNumbers;

  /// Maximum characters allowed (0 = unlimited).
  final int? charLimit;

  /// Whether to soft-wrap long lines.
  final bool softWrap;

  /// Whether to render a virtual cursor.
  final bool? useVirtualCursor;

  /// Styles used for focused/blurred textarea rendering.
  final TextAreaStyles? styles;

  /// Optional key bindings.
  final TextAreaKeyMap? keyMap;

  /// Optional cursor model. Defaults to a static cursor.
  final CursorModel? cursor;

  /// Called when the text changes.
  final TextChangedCallback? onChanged;

  /// Gutter-press callback (see [GutterTapCallback]).
  final GutterTapCallback? onGutterTap;

  /// Mouse-hover callback receiving document (line, column).
  final HoverPositionCallback? onHoverPosition;

  /// Right-click context callback receiving document (line, column).
  final ContextMenuCallback? onContextMenu;

  /// Optional focus controller for focus coordination.
  final FocusController? focusController;

  /// Optional focus identifier.
  final String? focusId;

  /// Whether to request focus on first build.
  final bool autofocus;

  /// Whether input is enabled.
  final bool enabled;

  /// Whether Tab/Shift+Tab move focus to the next/previous focusable
  /// widget instead of indenting (mirrors TextField's Tab traversal
  /// fallback). Defaults to true so a standalone [TextArea] does not
  /// trap Tab; composite editors that handle Tab themselves (such as
  /// TextEditor's indent shortcut) pass false. Tabs that would accept
  /// a completion or advance a snippet in the model still go to the
  /// model first.
  final bool tabTraversesFocus;

  /// Optional horizontal offset correction for mouse hit coordinates.
  final int mouseXOffset;

  /// Optional zone id for mouse interactions.
  final String? zoneId;

  @override
  State createState() => TextAreaState();
}

class TextAreaState extends State<TextArea> {
  /// The underlying text area model.
  ///
  /// Exposed for `blurFocusedTextInput` in `text_editing_models.dart`,
  /// which is a separate library.
  TextAreaModel get model => _model;
  TextAreaController? _internalController;
  TextAreaController get _controller =>
      widget.controller ??
      (_internalController ??= TextAreaController(model: widget.model));

  TextAreaModel get _model => _controller.model;

  Object? _lastStorageIdentity;
  int _lastRevision = -1;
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
  int _pendingProposalEchoes = 0;

  void _captureTextIdentity() {
    final document = _controller.document;
    _lastStorageIdentity = document.storageIdentity;
    _lastRevision = document.revision;
  }

  bool get _textUnchangedSinceCapture {
    final document = _controller.document;
    return identical(_lastStorageIdentity, document.storageIdentity) &&
        _lastRevision == document.revision;
  }

  @override
  void initState() {
    super.initState();
    _captureTextIdentity();
    _controller.addListener(_handleControllerChanged);
    _applyConfig();
    _resolveFocusController();
  }

  @override
  Cmd? didUpdateWidget(covariant TextArea oldWidget) {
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
    if (!_textUnchangedSinceCapture) {
      _captureTextIdentity();
      // Only materialize the text when a callback will consume
      // it; reading it here joins the whole document.
      widget.onChanged?.call(_controller.text);
    }
  }

  void _resolveFocusController({String? previousFocusId}) {
    focusController?.removeListener(_handleFocusChange);
    focusController?.unregister(previousFocusId ?? _focusId);
    final fromScope = FocusScope.of(context);
    focusController =
        widget.focusController ??
        fromScope ??
        (_localController ??= FocusController());
    focusController?.addListener(_handleFocusChange);
    final parentScopeId = FocusScope.nearestScopeId(context);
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
    model.onGutterTap = widget.onGutterTap;
    model.onHoverPosition = widget.onHoverPosition;
    model.onContextMenu = widget.onContextMenu;
    if (widget.prompt != null) model.prompt = widget.prompt!;
    if (widget.placeholder != null) model.placeholder = widget.placeholder!;
    if (widget.width != null) model.setWidth(widget.width!);
    model.setHeight(widget.height);
    model.showLineNumbers = widget.showLineNumbers;
    model.softWrap = widget.softWrap;
    if (widget.charLimit != null) model.setCharLimit(widget.charLimit!);
    if (widget.useVirtualCursor != null) {
      model.useVirtualCursor = widget.useVirtualCursor!;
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
    _ensureStaticCursor();
  }

  void _applyThemeFromContext(BuildContext context) {
    if (widget.styles != null) return;
    final theme = ThemeScope.of(context);
    if (_themeResolved && identical(theme, _themeFromContext)) return;
    _themeResolved = true;
    _themeFromContext = theme;
    _model.styles = textAreaStylesFromTheme(theme);
    if (_model.focused) {
      _model.focus();
    } else {
      _model.blur();
    }
    _ensureStaticCursor();
  }

  TextAreaControllerSnapshot _snapshot() {
    return TextAreaControllerSnapshot.capture(_model);
  }

  Cmd? _applyUpdate(Msg msg) {
    final before = _snapshot();
    final cmd = _controller.update(msg);
    if (cmd != null && _model.controlled && _model.onChanged == null) {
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
    final changed = !before.matches(_model) || focusCmd != null;
    if (changed) {
      setState(() {});
    }
    if (!before.hasSameText(_model) && !_textUnchangedSinceCapture) {
      _captureTextIdentity();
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
    // Tab traversal must pre-empt the model, whose Tab indents lines.
    // Completion acceptance and snippet stops keep Tab for the model.
    if (widget.tabTraversesFocus &&
        msg.key.type == KeyType.tab &&
        !_model.completionVisible &&
        !_model.hasActiveSnippet) {
      if (msg.key.shift) {
        focusController?.previous();
      } else {
        focusController?.next();
      }
      return Cmd.none();
    }
    final before = _snapshot();
    final cmd = _applyUpdate(msg);
    if (cmd != null) return cmd;
    if (!before.matches(_model)) {
      return Cmd.none();
    }
    return null;
  }

  Cmd? _handlePaste(Msg msg) {
    // Same enabled+focused gate as _handleKey: previously paste fell
    // through to _applyUpdate ungated, and TextAreaModel accepts
    // paste regardless of focus, so unfocused/disabled areas (and
    // every sibling) mutated on every paste.
    if (!widget.enabled || !_isFocused) return null;
    syncFocusFromController();
    // Preserve any model command (chunk schedule, controlled-model
    // proposal); consume with Cmd.none() when there is none.
    return _applyUpdate(msg) ?? Cmd.none();
  }

  Cmd? _handleProposalEcho(TextChangedMsg msg) {
    // Controlled models compute a proposal without mutating and return it
    // as Cmd.message(TextChangedMsg); Program routes it back through
    // WidgetApp dispatch. The originating area applies it (once), so
    // widget onChanged fires exactly once per edit/chunk through the
    // controller listener. Origin is tracked by pending count rather
    // than focus alone, so an echo still lands if focus moved first.
    if (!widget.enabled || !_model.controlled) return null;
    final isOriginator = _pendingProposalEchoes > 0;
    if (!isOriginator && !_isFocused) return null;
    if (isOriginator) _pendingProposalEchoes--;
    _controller.text = msg.text;
    final document = _model.document;
    int clamped(int offset) => offset.clamp(0, _model.length);
    final base = msg.selectionBase;
    final extent = msg.selectionExtent;
    if (base != null && extent != null && base != extent) {
      final b = document.positionForOffset(clamped(base));
      final e = document.positionForOffset(clamped(extent));
      _model.setSelection(
        baseLine: b.line,
        baseColumn: b.column,
        extentLine: e.line,
        extentColumn: e.column,
      );
    } else {
      final p = document.positionForOffset(clamped(msg.cursor));
      _model.setCursor(p.line, p.column);
    }
    setState(() {});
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
      final localX = msg.localX.floor() - widget.mouseXOffset;
      final localY = msg.localY.floor();
      final local = msg.event.copyWith(x: localX, y: localY);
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
      focusController?.requestFocus(_focusId);
      syncFocusFromController();
    }
    return _TextAreaRender(model: _model, configuredHeight: widget.height);
  }
}

class _TextAreaRender extends LeafRenderObjectWidget {
  _TextAreaRender({required this.model, required this.configuredHeight});

  final TextAreaModel model;
  final int configuredHeight;

  @override
  Object view() {
    return modelViewString(model.view());
  }

  @override
  RenderObject createRenderObject() {
    return _RenderTextArea(model: model, configuredHeight: configuredHeight);
  }

  @override
  void updateRenderObject(RenderObject renderObject) {
    final ro = renderObject as _RenderTextArea;
    ro.model = model;
    ro.configuredHeight = configuredHeight;
  }
}

class _RenderTextArea extends RenderBox {
  _RenderTextArea({required TextAreaModel model, required int configuredHeight})
    : _model = model,
      _configuredHeight = configuredHeight;

  TextAreaModel _model;
  int _configuredHeight;

  /// Assigning a new model/config invalidates the cached view:
  /// element rebuilds (every controller notification) funnel
  /// through here, which backs up the fingerprint below for
  /// state the fingerprint cannot see (decorations, styles
  /// mutated in place, completion session internals).
  set model(TextAreaModel value) {
    _model = value;
    _fingerprintValid = false;
  }

  TextAreaModel get model => _model;

  set configuredHeight(int value) {
    _configuredHeight = value;
    _fingerprintValid = false;
  }

  int get configuredHeight => _configuredHeight;

  String _cachedContent = '';
  int _cachedVirtualVersion = -1;
  int _cachedInlineVersion = -1;

  // Fingerprint of the model state _cachedContent was built
  // from. layout() runs on every frame pass over the tree, and
  // model.view() is the expensive part (viewport slice + string
  // assembly); when nothing view-relevant changed, reuse the
  // cached content instead of rebuilding it.
  bool _fingerprintValid = false;
  Object? _fpDocumentIdentity;
  int _fpDocumentRevision = -1;
  int _fpCursorOffset = -1;
  ({int line, int column})? _fpSelectionBase;
  ({int line, int column})? _fpSelectionExtent;
  int _fpFoldsRevision = -1;
  int _fpViewportStartRow = -1;
  int _fpWidth = -1;
  int _fpHeight = -1;
  bool _fpSoftWrap = false;
  bool _fpShowLineNumbers = false;
  String _fpPrompt = '';
  String _fpPlaceholder = '';
  bool _fpCompletionVisible = false;
  Object? _fpCompletionItems;
  Object? _fpStyles;

  bool _fingerprintMatches(TextAreaModel model) {
    if (!_fingerprintValid) return false;
    final document = model.document;
    return identical(_fpDocumentIdentity, document.storageIdentity) &&
        _cachedVirtualVersion == model.virtualLinesVersion &&
        _cachedInlineVersion == model.inlineHintsVersion &&
        _fpDocumentRevision == document.revision &&
        _fpCursorOffset == model.cursorOffset &&
        _fpSelectionBase == model.selectionBase &&
        _fpSelectionExtent == model.selectionExtent &&
        _fpFoldsRevision == model.folds.revision &&
        _fpViewportStartRow == model.viewportStartRow &&
        _fpWidth == model.width &&
        _fpHeight == model.height &&
        _fpSoftWrap == model.softWrap &&
        _fpShowLineNumbers == model.showLineNumbers &&
        _fpPrompt == model.prompt &&
        _fpPlaceholder == model.placeholder &&
        _fpCompletionVisible == model.completionVisible &&
        identical(_fpCompletionItems, model.completionItems) &&
        identical(_fpStyles, model.styles);
  }

  void _captureFingerprint(TextAreaModel model) {
    final document = model.document;
    _fpDocumentIdentity = document.storageIdentity;
    _fpDocumentRevision = document.revision;
    _fpCursorOffset = model.cursorOffset;
    _fpSelectionBase = model.selectionBase;
    _fpSelectionExtent = model.selectionExtent;
    _fpFoldsRevision = model.folds.revision;
    _fpViewportStartRow = model.viewportStartRow;
    _fpWidth = model.width;
    _fpHeight = model.height;
    _fpSoftWrap = model.softWrap;
    _fpShowLineNumbers = model.showLineNumbers;
    _fpPrompt = model.prompt;
    _fpPlaceholder = model.placeholder;
    _fpCompletionVisible = model.completionVisible;
    _fpCompletionItems = model.completionItems;
    _fpStyles = model.styles;
    _fingerprintValid = true;
  }

  @override
  void layout(BoxConstraints constraints) {
    super.layout(constraints);

    if (constraints.hasBoundedWidth && constraints.maxWidth.isFinite) {
      final availableWidth = constraints.maxWidth.toInt();
      if (availableWidth > 0 && model.width != availableWidth) {
        model.setWidth(availableWidth);
      }
    }

    final boundedHeight = constraints.maxHeight.isFinite
        ? constraints.maxHeight.toInt()
        : configuredHeight;
    final effectiveHeight =
        constraints.hasBoundedHeight && constraints.maxHeight.isFinite
        ? (boundedHeight < 1 ? 1 : boundedHeight)
        : configuredHeight;
    if (model.height != effectiveHeight) {
      model.setHeight(effectiveHeight);
    }

    if (!_fingerprintMatches(model)) {
      final viewResult = model.view();
      _cachedContent = modelViewString(viewResult);
      _captureFingerprint(model);
    }
    _cachedVirtualVersion = model.virtualLinesVersion;
    _cachedInlineVersion = model.inlineHintsVersion;

    final width = constraints.hasBoundedWidth
        ? constraints.maxWidth
        : Layout.getWidth(_cachedContent).toDouble();
    final height = effectiveHeight.toDouble();
    size = constraints.constrain(Size(width, height));
  }

  @override
  String paint() {
    // Virtual-line changes don't necessarily relayout; repaint from
    // a fresh view when they changed since the cache was built.
    if (model.virtualLinesVersion != _cachedVirtualVersion ||
        model.inlineHintsVersion != _cachedInlineVersion) {
      _cachedVirtualVersion = model.virtualLinesVersion;
      _cachedInlineVersion = model.inlineHintsVersion;
      _cachedContent = modelViewString(model.view());
    }
    return _cachedContent;
  }
}
